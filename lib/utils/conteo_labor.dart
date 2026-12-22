import '../models/afectacion_enfermedad.dart';
import '../models/registro_pendiente.dart';
import '../models/tarea.dart';
import 'pendientes.dart' show guardadoEnCola;

/// Lo que falta en una labor: cuántas de sus afectaciones activas quedan por reinspeccionar y cuántas por tratar.
///
/// Segunda vuelta (22/12): el usuario veía 3 reinspecciones en Pendientes y una sola labor en Labores
/// fitosanitarias, sin saber qué había dentro. La tarjeta de la labor y su pantalla cuentan con esta misma regla,
/// así que dicen lo mismo:
///  - Inspección: por reinspeccionar, las tratadas que esta labor aún no reinspeccionó; por tratar, las que no
///    tienen tratamiento (aquí solo se cierran como falsa alarma).
///  - Tratamiento: por tratar, las que esta labor aún no trató. No reinspecciona.
///
/// Lo guardado en el teléfono para esta labor cuenta como hecho; lo que el servidor rechazó, no (DEF-28).
({int porReinspeccionar, int porTratar}) pendientesDeLabor(
  TareaSanidad t,
  List<AfectacionEnfermedad> afectaciones,
  List<RegistroPendiente> cola,
) {
  final deLabor = cola.where((p) => p.tareaId == t.id).toList();
  var reinspeccionar = 0;
  var tratar = 0;
  for (final a in afectacionesDeTarea(t, afectaciones)) {
    if (!a.activa) continue;
    if (t.esTratamiento) {
      final tratada = a.eventoDeTarea(t.id, tipo: 'TRATAMIENTO') != null || guardadoEnCola(deLabor, a, OperacionCola.tratamiento);
      if (a.porTratar && !tratada) tratar++;
      continue;
    }
    final revisada = a.eventoDeTarea(t.id, tipo: 'SEGUIMIENTO') != null || guardadoEnCola(deLabor, a, OperacionCola.seguimiento);
    if (revisada) continue;
    if (a.porTratar) {
      tratar++;
    } else {
      reinspeccionar++;
    }
  }
  return (porReinspeccionar: reinspeccionar, porTratar: tratar);
}
