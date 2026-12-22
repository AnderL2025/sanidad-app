import '../models/afectacion_enfermedad.dart';
import 'fecha.dart';

/// Los eventos vigentes (no anulados) de una afectación, del más antiguo al más reciente.
///
/// El servidor no garantiza el orden y la fecha es solo el día: en el teléfono se vio «Revisada: mejoró
/// (7 dic)» antes de «Tratada con … (7 dic)». A igualdad de día el TRATAMIENTO va antes que el SEGUIMIENTO,
/// porque una reinspección evalúa un tratamiento que ya ocurrió. Un evento sin fecha se queda junto al que
/// tenía delante en la lista original; a igualdad de todo, se conserva ese orden.
List<EventoAfectacion> eventosEnOrden(AfectacionEnfermedad a) {
  final vigentes = a.eventos.where((e) => e.estado != 'ANULADO').toList();
  var ultima = parseFecha(a.fechaDeteccion) ?? DateTime(0);
  final conClave = <({DateTime dia, int tipo, int i, EventoAfectacion e})>[];
  for (var i = 0; i < vigentes.length; i++) {
    final e = vigentes[i];
    ultima = parseFecha(e.fecha) ?? ultima;
    conClave.add((dia: ultima, tipo: e.esTratamiento ? 0 : 1, i: i, e: e));
  }
  conClave.sort((x, y) {
    var c = x.dia.compareTo(y.dia);
    if (c == 0) c = x.tipo.compareTo(y.tipo);
    return c != 0 ? c : x.i.compareTo(y.i);
  });
  return [for (final k in conClave) k.e];
}
