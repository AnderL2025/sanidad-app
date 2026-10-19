import '../models/condicion_ambiental.dart';
import '../models/lote.dart';
import '../utils/orden.dart';
import '../utils/seguimiento.dart';
import '../models/planta.dart';
import '../models/enfermedad.dart';
import '../models/afectacion_enfermedad.dart';
import '../models/registro_pendiente.dart';
import 'almacenamiento_local.dart';
import 'api_client.dart';
import 'auth_service.dart';

/// Resultado de intentar registrar una afectación.
enum ResultadoRegistro { enviado, guardadoLocal }

/// Resumen de una sincronización de pendientes.
class ResumenSync {
  const ResumenSync({this.enviados = 0, this.rechazados = 0, this.pendientes = 0, this.sinConexion = false});
  final int enviados; // llegaron al servidor
  final int rechazados; // el servidor los rechazó (quedan en la lista con su motivo)
  final int pendientes; // siguen en el dispositivo (incluye rechazados)
  final bool sinConexion; // se detuvo por falta de red
}

class SanidadService {
  final ApiClient _client = ApiClient();

  /// Trae todas las páginas (el servidor entrega máx. 100 por página).
  Future<List<dynamic>> _todas(String ruta) async {
    final out = <dynamic>[];
    var pagina = 1;
    while (true) {
      final r = await _client.get('$ruta?page=$pagina&limit=100');
      final lista = (r['data'] as List<dynamic>);
      out.addAll(lista);
      final total = (r['total'] as num?)?.toInt() ?? out.length;
      if (out.length >= total || lista.isEmpty || pagina >= 30) break;
      pagina++;
    }
    return out;
  }

  Future<List<Lote>> obtenerLotes() async {
    final l = (await _todas('/lotes')).map((e) => Lote.fromJson(e)).toList();
    l.sort((a, b) => compararNatural(a.codigoLote, b.codigoLote));
    return l;
  }

  Future<List<Planta>> obtenerPlantasPorLote(int loteId) async {
    final l = (await _todas('/lotes/$loteId/plantas')).map((e) => Planta.fromJson(e)).toList();
    l.sort((a, b) => compararNatural(a.codigoPlanta, b.codigoPlanta));
    return l;
  }

  /// Última lectura de cada sensor del lote (vacío si el lote no tiene sensores).
  Future<List<CondicionAmbiental>> obtenerCondiciones(int loteId) async {
    final data = await _client.get('/sensores/lote/$loteId/condiciones') as List<dynamic>;
    return data.map((e) => CondicionAmbiental.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<List<Enfermedad>> obtenerCatalogoEnfermedades() async {
    // Fuente única: la tabla del catálogo (la misma contra la que el backend valida).
    // Solo trae las ACTIVAS. El "id" que usa el registro es el código de la ficha.
    final data = await _client.get('/catalogo/enfermedades') as List<dynamic>;
    return data.map((e) {
      final m = e as Map<String, dynamic>;
      return Enfermedad(
        id: m['codigo'].toString(),
        nombreComun: m['nombreComun']?.toString() ?? '',
        nombreCientifico: m['nombreCientifico']?.toString() ?? '',
        nivelImportancia: m['nivelImportancia']?.toString() ?? '',
      );
    }).toList()
      // Las más graves primero (Muy alto → Bajo) y, a igual nivel, por nombre.
      ..sort((a, b) {
        final c = rangoNivel(a.nivelImportancia).compareTo(rangoNivel(b.nivelImportancia));
        return c != 0 ? c : a.nombreComun.toLowerCase().compareTo(b.nombreComun.toLowerCase());
      });
  }

  static bool _sincronizando = false;

  /// Días de reinspección definidos por el docente/administrador. Sin red se mantiene el último valor.
  Future<int> cargarReinspeccion() async {
    try {
      final r = await _client.get('/configuracion/reinspeccion') as Map<String, dynamic>;
      final d = (r['dias'] as num?)?.toInt();
      if (d != null && d > 0) diasReinspeccion = d;
    } catch (_) {}
    return diasReinspeccion;
  }

  /// Solo DOCENTE / ADMINISTRADOR (el servidor lo valida).
  Future<int> definirReinspeccion(int dias) async {
    final r = await _client.patch('/configuracion/reinspeccion', {'dias': dias}) as Map<String, dynamic>;
    diasReinspeccion = (r['dias'] as num).toInt();
    return diasReinspeccion;
  }

  /// Fechas (YYYY-MM-DD) en que ya se registró [enfermedadId] en la planta: las del
  /// servidor (si hay conexión) y las pendientes de envío en este teléfono.
  Future<List<String>> fechasRegistradas(int plantaId, String enfermedadId) async {
    final fechas = <String>[];
    try {
      for (final a in await obtenerEnfermedadesPorPlanta(plantaId)) {
        if (a.enfermedadId == enfermedadId && a.fechaDeteccion != null) fechas.add(a.fechaDeteccion!);
      }
    } catch (_) {
      // Sin conexión: el servidor igualmente rechaza el duplicado al sincronizar.
    }
    for (final r in await obtenerPendientes()) {
      if (r.plantaId == plantaId && r.enfermedadId == enfermedadId) fechas.add(r.fechaDeteccion);
    }
    return fechas;
  }

  /// Registra la afectación. Si hay conexión se envía al servidor; si no la hay
  /// (sin red / tiempo agotado) se guarda en el dispositivo y se reenvía después.
  /// Los errores de validación del servidor (4xx) NO se guardan: se muestran.
  Future<ResultadoRegistro> registrarAfectacion({
    required int loteId,
    required int plantaId,
    required String enfermedadId,
    required String fechaDeteccion,
    required String observacion,
    required String enfermedadNombre,
    required String codigoLote,
    required String codigoPlanta,
  }) async {
    final usuario = await AuthService.instance.obtenerUsuarioActual();
    if (usuario == null) {
      throw Exception('No hay una sesión activa. Vuelve a iniciar sesión.');
    }

    try {
      await _enviar(usuario.id, loteId, plantaId, enfermedadId, fechaDeteccion, observacion);
      return ResultadoRegistro.enviado;
    } catch (e) {
      if (!ApiClient.esErrorDeRed(e)) rethrow;
      final ahora = DateTime.now();
      await AlmacenamientoLocal.instance.agregarPendiente(RegistroPendiente(
        localId: '${ahora.microsecondsSinceEpoch}-$plantaId',
        usuarioId: usuario.id,
        loteId: loteId,
        plantaId: plantaId,
        enfermedadId: enfermedadId,
        enfermedadNombre: enfermedadNombre,
        codigoLote: codigoLote,
        codigoPlanta: codigoPlanta,
        fechaDeteccion: fechaDeteccion,
        observacion: observacion,
        creadoEn: ahora.toIso8601String(),
      ));
      return ResultadoRegistro.guardadoLocal;
    }
  }

  Future<void> _enviar(int usuarioId, int loteId, int plantaId, String enfermedadId,
      String fechaDeteccion, String observacion) async {
    await _client.post('/afectaciones/enfermedades', {
      'loteId': loteId,
      'plantaId': plantaId,
      'enfermedadId': enfermedadId,
      'fechaDeteccion': fechaDeteccion,
      'observacion': observacion,
      'usuarioId': usuarioId,
    });
  }

  Future<int> contarPendientes() async {
    final u = await AuthService.instance.obtenerUsuarioActual();
    if (u == null) return 0;
    return AlmacenamientoLocal.instance.contarPendientes(u.id);
  }

  Future<List<RegistroPendiente>> obtenerPendientes() async {
    final u = await AuthService.instance.obtenerUsuarioActual();
    if (u == null) return [];
    return AlmacenamientoLocal.instance.pendientesDe(u.id);
  }

  Future<void> descartarPendiente(String localId) =>
      AlmacenamientoLocal.instance.eliminarPendiente(localId);

  /// Reenvía los pendientes del usuario. El servidor no duplica un registro
  /// que ya recibió (misma planta, enfermedad, fecha y usuario), así que
  /// reintentar es seguro. Se detiene si vuelve a faltar la red.
  Future<ResumenSync> sincronizarPendientes() async {
    if (_sincronizando) return const ResumenSync();
    _sincronizando = true;
    try {
      final lista = await obtenerPendientes();
      var enviados = 0;
      var rechazados = 0;
      var sinConexion = false;
      for (final r in lista) {
        try {
          await _enviar(r.usuarioId, r.loteId, r.plantaId, r.enfermedadId, r.fechaDeteccion, r.observacion);
          await AlmacenamientoLocal.instance.eliminarPendiente(r.localId);
          enviados++;
        } on ApiException catch (e) {
          if (e.statusCode == 401) {
            sinConexion = true; // sesión vencida: se reintenta tras iniciar sesión
            break;
          }
          if (e.statusCode != null && e.statusCode! >= 500) {
            sinConexion = true; // servidor caído: reintentar más tarde
            break;
          }
          await AlmacenamientoLocal.instance.actualizarPendiente(r.conError(e.message));
          rechazados++;
        } catch (e) {
          if (ApiClient.esErrorDeRed(e)) {
            sinConexion = true;
            break;
          }
          await AlmacenamientoLocal.instance.actualizarPendiente(r.conError(e.toString()));
          rechazados++;
        }
      }
      final quedan = await contarPendientes();
      return ResumenSync(enviados: enviados, rechazados: rechazados, pendientes: quedan, sinConexion: sinConexion);
    } finally {
      _sincronizando = false;
    }
  }

  /// Registros de una planta. Con conexión se descargan y se guardan en SQLite; sin ella
  /// se leen de la copia local (null si nunca se descargaron → se propaga el error de red).
  Future<List<AfectacionEnfermedad>> obtenerEnfermedadesPorPlanta(int plantaId) async {
    try {
      final data = await _client.get('/plantas/$plantaId/enfermedades', usarCache: false) as List<dynamic>;
      final lista = data.map((e) => AfectacionEnfermedad.fromJson(e)).toList();
      await AlmacenamientoLocal.instance.guardarRegistros(lista, plantaId: plantaId);
      await AlmacenamientoLocal.instance.marcarDescargado(plantaId: plantaId);
      return lista;
    } catch (e) {
      if (!ApiClient.esErrorDeRed(e)) rethrow;
      final local = await AlmacenamientoLocal.instance.leerRegistros(plantaId: plantaId);
      if (local == null) rethrow;
      return local;
    }
  }

  Future<List<AfectacionEnfermedad>> obtenerEnfermedadesPorLote(int loteId) async {
    try {
      final data = await _client.get('/lotes/$loteId/enfermedades', usarCache: false) as List<dynamic>;
      final lista = data.map((e) => AfectacionEnfermedad.fromJson(e)).toList();
      await AlmacenamientoLocal.instance.guardarRegistros(lista, loteId: loteId);
      await AlmacenamientoLocal.instance.marcarDescargado(loteId: loteId);
      return lista;
    } catch (e) {
      if (!ApiClient.esErrorDeRed(e)) rethrow;
      final local = await AlmacenamientoLocal.instance.leerRegistros(loteId: loteId);
      if (local == null) rethrow;
      return local;
    }
  }
}
