import 'dart:math';
import '../models/lote.dart';
import '../utils/fecha.dart';
import '../utils/orden.dart';
import '../models/planta.dart';
import '../models/enfermedad.dart';
import '../models/afectacion_enfermedad.dart';
import '../models/registro_pendiente.dart';
import '../models/severidad.dart';
import '../models/tipo_afectacion.dart';
import 'almacenamiento_local.dart';
import '../config/api_config.dart';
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

/// Acceso a los datos de Sanidad. Lotes y plantas son del ERP (solo lectura); la bitácora
/// fitosanitaria (detecciones, tratamientos, seguimientos) es del backend de Sanidad.
class SanidadService {
  final ApiClient _client = ApiClient(); // backend de Sanidad (3007)
  // ERP agronómico (3006); con ApiConfig.lotesDeSanidad (temporal) lotes y plantas salen del backend de Sanidad.
  late final ApiClient _erp = ApiConfig.lotesDeSanidad ? _client : ApiClient.erp();
  String get _rutaLotes => ApiConfig.lotesDeSanidad ? '/modo-prueba/lotes' : '/lotes';

  static bool _sincronizando = false;
  static final _uuid = RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$');

  /// uuid v4 para identificar un registro hecho en el teléfono (evita duplicados al reintentar).
  static String _nuevoUuid() {
    final r = Random.secure();
    final b = List<int>.generate(16, (_) => r.nextInt(256));
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    String h(int i) => b[i].toRadixString(16).padLeft(2, '0');
    return '${h(0)}${h(1)}${h(2)}${h(3)}-${h(4)}${h(5)}-${h(6)}${h(7)}-${h(8)}${h(9)}-${h(10)}${h(11)}${h(12)}${h(13)}${h(14)}${h(15)}';
  }

  /// El ERP puede entregar la lista directa o envuelta en {data: [...]}.
  List<dynamic> _lista(dynamic r) {
    if (r is List) return r;
    if (r is Map && r['data'] is List) return r['data'] as List<dynamic>;
    return const [];
  }

  Future<Map<String, dynamic>> _resumen({int? loteId}) async {
    try {
      final r = await _client.get('/fitosanitario/resumen${loteId != null ? '?lote_id=$loteId' : ''}');
      return (r as Map<String, dynamic>);
    } catch (_) {
      return const {}; // los conteos son un complemento: sin ellos igual se listan los lotes/plantas
    }
  }

  Map<String, dynamic> _conteos(Map<String, dynamic>? f) => {
        'totalRegistros': f?['enfermedades'] ?? 0,
        'totalPlagas': f?['plagas'] ?? 0,
        'afectacionesActivas': f?['activas'] ?? 0,
        'ultimoRegistro': fechaCortaIso(f?['ultima_enfermedad']),
        'ultimaPlaga': fechaCortaIso(f?['ultima_plaga']),
      };

  Future<List<Lote>> obtenerLotes() async {
    final res = await Future.wait([_erp.get(_rutaLotes), _resumen()]);
    final resumen = _porId(res[1]['lotes'], 'lote_id');
    final l = _lista(res[0]).map((e) {
      final m = Map<String, dynamic>.from(e as Map);
      return Lote.fromJson({
        ...m,
        'totalPlantas': m['total_plantas'] ?? m['cantidad_arboles'] ?? 0,
        ..._conteos(resumen[(m['id'] as num).toInt()]),
      });
    }).toList();
    l.sort((a, b) => compararNatural(a.codigoLote, b.codigoLote));
    return l;
  }

  Future<List<Planta>> obtenerPlantasPorLote(int loteId) async {
    final res = await Future.wait([_erp.get('$_rutaLotes/$loteId/plantas'), _resumen(loteId: loteId)]);
    final resumen = _porId(res[1]['plantas'], 'planta_id');
    final l = _lista(res[0]).map((e) {
      final m = Map<String, dynamic>.from(e as Map);
      return Planta.fromJson({...m, ..._conteos(resumen[(m['id'] as num).toInt()])});
    }).toList();
    l.sort((a, b) => compararNatural(a.codigoPlanta, b.codigoPlanta));
    return l;
  }

  Map<int, Map<String, dynamic>> _porId(dynamic filas, String clave) => {
        for (final f in (filas as List<dynamic>? ?? const [])) (f[clave] as num).toInt(): Map<String, dynamic>.from(f as Map),
      };

  Future<List<Enfermedad>> obtenerCatalogoEnfermedades() => obtenerCatalogo(TipoAfectacion.enfermedad);

  /// Fichas ACTIVAS del catálogo para registrar ([tipo]: enfermedades o plagas).
  Future<List<Enfermedad>> obtenerCatalogo(TipoAfectacion tipo) async {
    // Fuente única: la tabla del catálogo (la misma contra la que el backend valida).
    final data = await _client.get('/catalogo/${tipo.ruta}') as List<dynamic>;
    return data.map((e) {
      final m = e as Map<String, dynamic>;
      return Enfermedad(
        id: m['codigo'].toString(),
        catalogoId: (m['id'] as num).toInt(),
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

  /// Registra una detección. Si hay conexión se envía al servidor; si no la hay
  /// (sin red / tiempo agotado) se guarda en el dispositivo y se reenvía después.
  /// Los errores de validación del servidor (4xx) NO se guardan: se muestran.
  /// [fechaDeteccion] es el instante ISO-8601 (ver `instanteParaServidor`).
  Future<ResultadoRegistro> registrarAfectacion({
    required int loteId,
    required int plantaId,
    required int catalogoId,
    required String enfermedadId,
    required Severidad severidad,
    required String fechaDeteccion,
    required String observacion,
    required String enfermedadNombre,
    required String codigoLote,
    required String codigoPlanta,
    TipoAfectacion tipo = TipoAfectacion.enfermedad,
  }) async {
    final usuario = await AuthService.instance.obtenerUsuarioActual();
    if (usuario == null) {
      throw Exception('No hay una sesión activa. Vuelve a iniciar sesión.');
    }
    final ahora = DateTime.now();
    final registro = RegistroPendiente(
      localId: _nuevoUuid(),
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
      severidad: severidad.clave,
      catalogoId: catalogoId,
      tipo: tipo,
    );

    try {
      await _enviar(registro);
      return ResultadoRegistro.enviado;
    } catch (e) {
      if (!ApiClient.esErrorDeRed(e)) rethrow;
      await AlmacenamientoLocal.instance.agregarPendiente(registro);
      return ResultadoRegistro.guardadoLocal;
    }
  }

  Future<void> _enviar(RegistroPendiente r) async {
    var catalogoId = r.catalogoId;
    if (catalogoId == 0) {
      // Pendiente guardado por una versión anterior de la app: se busca la ficha por su código.
      final fichas = await obtenerCatalogo(r.tipo);
      final f = fichas.where((x) => x.id == r.enfermedadId).firstOrNull;
      if (f == null) throw ApiException('La ficha "${r.enfermedadNombre}" ya no existe en el catálogo.', statusCode: 400);
      catalogoId = f.catalogoId;
    }
    await _client.post('/fitosanitario/afectaciones', {
      'planta_id': r.plantaId,
      'catalogo_id': catalogoId,
      'severidad': r.severidad,
      'fecha': _instante(r.fechaDeteccion),
      if (r.observacion.trim().isNotEmpty) 'observacion': r.observacion.trim(),
      if (_uuid.hasMatch(r.localId)) 'id_cliente': r.localId,
    });
  }

  /// Los pendientes de versiones anteriores guardaban solo el día (YYYY-MM-DD): se envía a mediodía de Ecuador.
  String _instante(String f) => f.contains('T') ? f : DateTime.utc(int.parse(f.substring(0, 4)), int.parse(f.substring(5, 7)), int.parse(f.substring(8, 10)), 17).toIso8601String();

  Future<int> contarPendientes() async {
    final u = await AuthService.instance.obtenerUsuarioActual();
    if (u == null) return 0;
    return AlmacenamientoLocal.instance.contarPendientes(u.id);
  }

  /// Pendientes del usuario; con [tipo] solo los de enfermedades o los de plagas.
  Future<List<RegistroPendiente>> obtenerPendientes({TipoAfectacion? tipo}) async {
    final u = await AuthService.instance.obtenerUsuarioActual();
    if (u == null) return [];
    final todos = await AlmacenamientoLocal.instance.pendientesDe(u.id);
    return tipo == null ? todos : todos.where((r) => r.tipo == tipo).toList();
  }

  Future<void> descartarPendiente(String localId) =>
      AlmacenamientoLocal.instance.eliminarPendiente(localId);

  /// Reenvía los pendientes del usuario. Cada uno lleva su uuid (id_cliente), así que si ya había
  /// llegado el servidor devuelve el mismo registro y no lo duplica: reintentar es seguro.
  /// Se detiene si vuelve a faltar la red.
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
          await _enviar(r);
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

  /// Historial completo de una planta: enfermedades y plagas juntas, del más reciente al más antiguo
  /// (sin las anuladas). Con conexión se descargan y se guardan en SQLite; sin ella se leen de la copia local.
  Future<List<AfectacionEnfermedad>> obtenerHistorialPorPlanta(int plantaId) =>
      _historial(plantaId: plantaId);

  Future<List<AfectacionEnfermedad>> obtenerHistorialPorLote(int loteId) =>
      _historial(loteId: loteId);

  Future<List<AfectacionEnfermedad>> _historial({int? plantaId, int? loteId}) async {
    assert((plantaId == null) != (loteId == null));
    final filtro = plantaId != null ? 'planta_id=$plantaId' : 'lote_id=$loteId';
    try {
      final data = await _client.get('/fitosanitario/afectaciones?$filtro&estado=ABIERTA,EN_SEGUIMIENTO,RESUELTA', usarCache: false) as List<dynamic>;
      final lista = data.map((e) => AfectacionEnfermedad.fromJson(e as Map<String, dynamic>)).toList();
      for (final t in TipoAfectacion.values) {
        final deTipo = lista.where((a) => a.tipo == t).toList();
        await AlmacenamientoLocal.instance.guardarRegistros(deTipo, plantaId: plantaId, loteId: loteId, tipo: t);
        await AlmacenamientoLocal.instance.marcarDescargado(plantaId: plantaId, loteId: loteId, tipo: t);
      }
      return _ordenar(lista);
    } catch (e) {
      if (!ApiClient.esErrorDeRed(e)) rethrow;
      final todo = <AfectacionEnfermedad>[];
      for (final t in TipoAfectacion.values) {
        final local = await AlmacenamientoLocal.instance.leerRegistros(plantaId: plantaId, loteId: loteId, tipo: t);
        if (local == null) rethrow;
        todo.addAll(local);
      }
      return _ordenar(todo);
    }
  }

  List<AfectacionEnfermedad> _ordenar(List<AfectacionEnfermedad> l) {
    l.sort((x, y) {
      final c = (y.fechaDeteccion ?? '').compareTo(x.fechaDeteccion ?? '');
      return c != 0 ? c : y.registroId.compareTo(x.registroId);
    });
    return l;
  }
}
