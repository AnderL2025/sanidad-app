import '../models/afectacion_enfermedad.dart';
import '../models/severidad.dart';
import 'fecha.dart';

/// Acabado: las tarjetas ponían la fecha de la DETECCIÓN junto a la severidad ACTUAL («7 dic · Severidad moderada»
/// de una afectación que se detectó severa y bajó a moderada en una reinspección), y parecía que se había
/// sobrescrito el registro original.
///
/// Devuelve la severidad que tuvo al detectarse y, si sigue abierta y hoy es otra, la nota
/// «hoy: moderada (reinspección del 26 dic)». Sin la severidad inicial (datos antiguos) no se puede separar: se
/// devuelve la actual y ninguna nota, como antes.
({Severidad? alDetectar, String? notaHoy}) severidadDeRegistro({
  required String? inicial,
  required String? actual,
  required List<EventoAfectacion> eventos,
  String? estado,
}) {
  final vigentes = eventos.where((e) => e.estado != 'ANULADO' && parseFecha(e.fecha) != null).toList()
    ..sort((x, y) => parseFecha(x.fecha)!.compareTo(parseFecha(y.fecha)!));
  final hoy = Severidad.deClave(actual ?? vigentes.reversed.map((e) => e.severidad).whereType<String>().firstOrNull);
  final alDetectar = Severidad.deClave(inicial) ?? hoy;
  final cerrada = estado == 'RESUELTA' || estado == 'ANULADA';
  if (inicial == null || hoy == null || hoy == alDetectar || cerrada) return (alDetectar: alDetectar, notaHoy: null);
  final cambio = vigentes.reversed.where((e) => Severidad.deClave(e.severidad) == hoy).firstOrNull;
  final cuando = cambio == null ? '' : ' (${cambio.esTratamiento ? 'tratamiento' : 'reinspección'} del ${_diaMes(parseFecha(cambio.fecha)!)})';
  return (alDetectar: alDetectar, notaHoy: 'hoy: ${hoy.etiqueta.toLowerCase()}$cuando');
}

/// «26 dic»; con el año si no es el actual («26 dic 2025»).
String _diaMes(DateTime f) {
  final s = fechaCortaDt(f);
  return f.year == DateTime.now().year ? s.substring(0, s.lastIndexOf(' ')) : s;
}
