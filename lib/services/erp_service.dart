import 'dart:math' show max;
import '../models/afectacion_enfermedad.dart';
import '../models/insumo.dart';
import '../models/tarea.dart';
import '../models/tarea_campos.dart';
import 'api_client.dart';
import 'fotos_evidencia.dart';
import 'sanidad_service.dart';

/// Mensaje al no poder cargar las labores: un fallo del sistema de tareas no afecta a los registros.
String textoErrorLabores(Object? e) => e is ApiException && (e.statusCode ?? 500) < 500
    ? e.message
    : 'No se pudieron cargar las labores asignadas. Tus registros siguen funcionando.';

/// Mensaje al fallar un envío dentro de una labor.
String textoErrorEnvioLabor(Object? e) => e is ApiException && (e.statusCode ?? 500) < 500
    ? e.message
    : 'No se pudo completar el envío. Lo ya registrado no se pierde: inténtalo de nuevo.';

/// DEF-19: «Falta 1 foto…» / «Faltan N fotos…» (null si no falta ninguna).
String? avisoFotosLabor(int faltan) => faltan <= 0
    ? null
    : faltan == 1
        ? 'Falta 1 foto de evidencia para cerrar esta labor.'
        : 'Faltan $faltan fotos de evidencia para cerrar esta labor.';

/// DEF-19: fotos que de verdad faltan para cerrar la labor: las que pide el ERP (`fotos_faltantes`) menos las que ya
/// esperan en el teléfono para subir. Sin el dato del ERP no se bloquea nada: decide el ERP al finalizar.
int fotosQueFaltanParaCerrar({required int? faltantesErp, required int enCola}) => faltantesErp == null ? 0 : max(0, faltantesErp - enCola);

/// DEF-18: el ERP (cadbc2f) respondió 422 al finalizar, pero las fotos que faltan ya están en la cola del teléfono.
/// No es un error del estudiante: «finalizar» queda en la cola y se reintenta cuando suban.
class FinalizarEsperaFotos extends ApiException {
  FinalizarEsperaFotos(this.fotosEnCola)
      : super(
          fotosEnCola == 1
              ? 'La labor se cerrará cuando termine de enviarse la foto.'
              : 'La labor se cerrará cuando terminen de enviarse las $fotosEnCola fotos.',
          statusCode: 422,
        );
  final int fotosEnCola;
}

/// DEF-18: el ERP respondió 422 y no hay fotos de esa labor en la cola: faltan de verdad. La labor sigue EN_PROCESO.
class FaltanFotosLabor extends ApiException {
  FaltanFotosLabor({this.tiene, this.minimo})
      : super(
          avisoFotosLabor(_faltan(tiene, minimo) ?? 0) ?? 'Faltan fotos de evidencia para cerrar esta labor.',
          statusCode: 422,
        );
  final int? tiene;
  final int? minimo;
  int? get faltan => _faltan(tiene, minimo);
  static int? _faltan(int? tiene, int? minimo) => tiene == null || minimo == null ? null : max(1, minimo - tiene);
}

int? _enteroDe(dynamic v) => v is num ? v.toInt() : int.tryParse(v?.toString() ?? '');

/// Rutas del ERP agronómico que usa Sanidad. Las tareas y el stock son del ERP:
/// la app no los crea ni los calcula, solo avisa lo que se hizo.
class ErpService {
  ErpService({ApiClient? cliente, Future<int> Function(int tareaId)? fotosPorSubirDeLabor})
      : _erp = cliente ?? ApiClient.erp(),
        _fotosPorSubir = fotosPorSubirDeLabor ?? ((id) => FotosEvidencia.instance.porSubirDeLabor(id));
  final ApiClient _erp;
  final Future<int> Function(int tareaId) _fotosPorSubir;

  /// Sin red se usa la última lista guardada; si no hay ninguna, la pantalla explica el motivo.
  /// DEF-21: el tipo de cada labor (inspección o tratamiento) sale de GET /tipos-tarea, no de su nombre; si esa ruta
  /// no responde, las labores se entregan igual y se usa el nombre de respaldo.
  Future<List<TareaSanidad>> misTareas() async {
    final tareas = await _erp.get('/mis-tareas');
    var porTipo = const <int, bool>{};
    try {
      porTipo = consumeInsumosPorTipo(await _erp.get('/tipos-tarea'));
    } catch (_) {}
    return tareasAbiertasDeSanidad(tareas, consumeInsumosPorTipo: porTipo);
  }

  /// Labores por hacer: sin las que ya están finalizadas en la cola del teléfono.
  Future<List<TareaSanidad>> laboresVigentes(SanidadService sanidad) async {
    final enCola = await sanidad.laboresEnCola();
    return (await misTareas()).where((t) => !enCola.contains(t.id)).toList();
  }

  /// Insumos activos con su unidad y stock.
  Future<List<Insumo>> insumos() async {
    final r = await _erp.get('/insumos');
    final lista = r is List ? r : (r is Map ? r['data'] as List<dynamic>? : null) ?? const [];
    return lista.map((e) => Insumo.fromJson(Map<String, dynamic>.from(e as Map))).where((i) => i.activo).toList()
      ..sort((a, b) => a.nombre.toLowerCase().compareTo(b.nombre.toLowerCase()));
  }

  /// Lo gastado en la tarea, en la unidad del insumo. Es lo único que descuenta el stock
  /// y repetir la llamada corrige la cantidad.
  Future<void> registrarGasto(int tareaId, int insumoId, double cantidadUsada) =>
      _erp.post('/tareas/$tareaId/insumos', {'insumo_id': insumoId, 'cantidad_usada': cantidadUsada});

  /// Finalizar es seguro de reintentar: si se rechaza porque la tarea ya estaba finalizada
  /// (la respuesta anterior se perdió), cuenta como hecho. Se consulta el estado real en vez de
  /// depender del texto del error.
  Future<void> finalizarTarea(int tareaId, {String? fecha}) async {
    try {
      await _erp.patch('/tareas/$tareaId/estado', {
        'estado': 'FINALIZADA',
        'fecha_finalizacion': fecha ?? DateTime.now().toUtc().toIso8601String(),
      });
    } on ApiException catch (e) {
      // DEF-18: 422 = faltan fotos de evidencia de la labor. Antes se relanzaba tal cual y el estudiante veía un error
      // sin explicación. Si las fotos siguen en la cola es temporal; si no, se dice cuántas faltan.
      if (e.statusCode == 422) {
        final enCola = await _fotosPorSubir(tareaId);
        if (enCola > 0) throw FinalizarEsperaFotos(enCola);
        final c = e.cuerpo is Map ? e.cuerpo as Map : const {};
        throw FaltanFotosLabor(tiene: _enteroDe(c['tiene']), minimo: _enteroDe(c['minimo']));
      }
      if ((e.statusCode != 400 && e.statusCode != 409) || !await _yaFinalizada(tareaId)) rethrow;
    }
  }

  /// DEF-19: `fotos_faltantes` actual de la labor (null si el ERP no lo manda o no responde).
  Future<int?> fotosFaltantes(int tareaId) async {
    try {
      final t = await _tarea(tareaId);
      return t == null ? null : _enteroDe(t[CamposTarea.fotosFaltantes]);
    } catch (_) {
      return null;
    }
  }

  /// DEF-19: lo que de verdad falta para cerrar la labor, contando las fotos que esperan en el teléfono. Solo con el
  /// dato recién pedido al ERP: el de la lista guardada puede ser viejo (una foto ya subida) y sin red finalizar va a la
  /// cola, que trata el 422 por su cuenta.
  Future<int> fotosQueFaltan(TareaSanidad tarea) async => fotosQueFaltanParaCerrar(
        faltantesErp: await fotosFaltantes(tarea.id),
        enCola: await _fotosPorSubir(tarea.id),
      );

  Future<Map?> _tarea(int tareaId) async {
    final r = await _erp.get('/tareas/$tareaId', usarCache: false);
    final t = r is Map ? (r['tarea'] ?? r['data'] ?? r) : null;
    return t is Map ? t : null;
  }

  Future<bool> _yaFinalizada(int tareaId) async {
    try {
      final t = await _tarea(tareaId);
      return t != null && t[CamposTarea.estado]?.toString().toUpperCase() == 'FINALIZADA';
    } catch (_) {
      return false;
    }
  }
}

/// Pasos de un tratamiento dentro de su tarea: TRATAMIENTO en la bitácora, sus fotos de evidencia, gasto en el ERP y
/// FINALIZADA. Si uno falla se reintenta desde ahí: lo que ya quedó hecho no se repite. Una foto que no sube no detiene
/// nada: queda en la cola del teléfono.
class FlujoTratamiento {
  FlujoTratamiento({required this.sanidad, required this.erp, this.tratamientoListo = false});

  final SanidadService sanidad;
  final ErpService erp;
  final String idCliente = SanidadService.nuevoUuid();
  bool tratamientoListo;
  bool gastoListo = false;

  Future<void> ejecutar({
    required int afectacionId,
    required int tareaId,
    required int insumoId,
    required double dosis,
    required String dosisUnidad,
    required double cantidadUsada,
    required String fecha,
    String observacion = '',
  }) async {
    if (!tratamientoListo) {
      final eventoId = await sanidad.registrarTratamiento(
        afectacionId: afectacionId,
        tareaId: tareaId,
        insumoId: insumoId,
        dosis: dosis,
        dosisUnidad: dosisUnidad,
        fecha: fecha,
        observacion: observacion,
        idCliente: idCliente,
      );
      tratamientoListo = true;
      // Contrato: el evento, después sus fotos y al final finalizar. Se espera un rato, nunca indefinidamente.
      await FotosEvidencia.instance.eventoGuardado(idCliente, eventoId, esperar: true);
    }
    if (!gastoListo) {
      await erp.registrarGasto(tareaId, insumoId, cantidadUsada);
      gastoListo = true;
    }
    await erp.finalizarTarea(tareaId);
  }

  /// Sin conexión: deja en la cola los pasos que falten.
  Future<void> encolarRestante({
    required AfectacionEnfermedad afectacion,
    required int tareaId,
    required int insumoId,
    required String nombreInsumo,
    required double dosis,
    required String dosisUnidad,
    required double cantidadUsada,
    required String fecha,
    String observacion = '',
  }) =>
      sanidad.encolarTratamiento(
        afectacion: afectacion,
        tareaId: tareaId,
        insumoId: insumoId,
        nombreInsumo: nombreInsumo,
        dosis: dosis,
        dosisUnidad: dosisUnidad,
        cantidadUsada: cantidadUsada,
        fecha: fecha,
        observacion: observacion,
        idCliente: idCliente,
        incluirTratamiento: !tratamientoListo,
        incluirGasto: !gastoListo,
      );
}
