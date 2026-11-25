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

/// Rutas del ERP agronómico que usa Sanidad. Las tareas y el stock son del ERP:
/// la app no los crea ni los calcula, solo avisa lo que se hizo.
class ErpService {
  ErpService({ApiClient? cliente}) : _erp = cliente ?? ApiClient.erp();
  final ApiClient _erp;

  /// Sin red se usa la última lista guardada; si no hay ninguna, la pantalla explica el motivo.
  Future<List<TareaSanidad>> misTareas() async => tareasAbiertasDeSanidad(await _erp.get('/mis-tareas'));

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
      if ((e.statusCode != 400 && e.statusCode != 409) || !await _yaFinalizada(tareaId)) rethrow;
    }
  }

  Future<bool> _yaFinalizada(int tareaId) async {
    try {
      final r = await _erp.get('/tareas/$tareaId', usarCache: false);
      final t = r is Map ? (r['tarea'] ?? r['data'] ?? r) : null;
      return t is Map && t[CamposTarea.estado]?.toString().toUpperCase() == 'FINALIZADA';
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
