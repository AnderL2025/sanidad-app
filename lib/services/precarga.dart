import 'cambios.dart';
import 'catalogo_service.dart';
import 'erp_service.dart';
import 'sanidad_service.dart';

/// Descarga al teléfono lo necesario para trabajar sin conexión: lotes, plantas, catálogo,
/// afectaciones, insumos y labores. Si no hay red se detiene en la primera consulta.
/// Las labores son del sistema de tareas: si no responde, lo demás se descarga igual.
Future<void> precargarDatos(SanidadService sanidad, ErpService erp) async {
  if (sanidadSinConexion.value) return;
  final lotes = await sanidad.obtenerLotes();
  if (datosLocalesDesde.value != null) return; // no hay red: vino de lo guardado
  await CatalogoService.instance.conteos();
  await sanidad.afectacionesActivas();
  for (final l in lotes) {
    await sanidad.obtenerPlantasPorLote(l.id);
    await sanidad.obtenerHistorialPorLote(l.id);
  }
  try {
    await erp.insumos();
    await erp.misTareas();
  } catch (_) {}
  datosLocalesDesde.value = null;
}
