import 'cambios.dart';
import 'catalogo_service.dart';
import 'erp_service.dart';
import 'sanidad_service.dart';

/// Descarga al teléfono lo necesario para trabajar sin conexión: lotes, plantas, catálogo, plazos de reinspección,
/// afectaciones, insumos y labores. Si no hay red se detiene en la primera consulta.
/// Las labores son del sistema de tareas: si no responde, lo demás se descarga igual.
///
/// LENT-01: antes todo iba en fila (2 consultas por lote, una tras otra) y ocupaba la red justo al abrir la app.
/// Ahora van de a dos lotes a la vez: se termina antes sin saturar un servidor con pocas conexiones (DB_POOL_MAX=2).
Future<void> precargarDatos(SanidadService sanidad, ErpService erp) async {
  if (sanidadSinConexion.value) return;
  final lotes = await sanidad.obtenerLotes();
  if (datosLocalesDesde.value != null) return; // no hay red: vino de lo guardado
  await Future.wait([CatalogoService.instance.conteos(), sanidad.afectacionesActivas(), sanidad.plazosReinspeccion()]);
  for (var i = 0; i < lotes.length; i += 2) {
    await Future.wait([
      for (final l in lotes.skip(i).take(2)) ...[sanidad.obtenerPlantasPorLote(l.id), sanidad.obtenerHistorialPorLote(l.id)],
    ]);
  }
  try {
    await Future.wait([erp.insumos(), erp.misTareas()]);
  } catch (_) {}
  datosLocalesDesde.value = null;
}
