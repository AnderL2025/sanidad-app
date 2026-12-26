import '../models/afectacion_enfermedad.dart';
import '../models/plazos_reinspeccion.dart';
import '../models/registro_pendiente.dart';
import '../models/tarea.dart';
import 'fecha.dart';
import 'orden_eventos.dart';

enum TipoPendiente { porTratar, reinspeccion }

/// Algo que falta hacer sobre una afectación.
class ItemPendiente {
  const ItemPendiente({required this.tipo, required this.afectacion, this.labor, this.fecha, this.fechaSugerida = false});

  final TipoPendiente tipo;
  final AfectacionEnfermedad afectacion;
  final TareaSanidad? labor; // labor asignada que permite registrarlo
  final DateTime? fecha; // cuándo toca o tocaba la reinspección (null: sin plazo definido)
  final bool fechaSugerida; // calculada por la app, no planificada por el docente
}

/// Severidad actual: la de la vista del servidor; sin ella (copia local antigua), la del último evento que la informó.
String? severidadActual(AfectacionEnfermedad a) =>
    a.severidad ??
    eventosEnOrden(a).reversed.map((e) => e.severidad).whereType<String>().firstOrNull ??
    a.severidadInicial;

const _ordenSeveridad = {'SEVERA': 0, 'MODERADA': 1, 'LEVE': 2};

/// ¿Esta afectación ya tiene guardado en el teléfono un evento de este tipo, a la espera de enviarse?
///
/// DEF-29: sin conexión, una reinspección registrada se queda en la cola y el servidor todavía no la conoce.
/// La pantalla de la labor sí la descontaba (decía «Reinspeccionada»), pero Pendientes no miraba la cola y
/// seguía pidiendo la misma reinspección. Se emparejan igual que en la labor: por el id local de la detección
/// cuando todavía no llegó al servidor, y por el id de la afectación cuando sí.
///
/// DEF-28: una que el servidor rechazó no cuenta como hecha; hay que quitarla en Sincronización y repetirla.
bool guardadoEnCola(List<RegistroPendiente> cola, AfectacionEnfermedad a, OperacionCola op) => cola.any((p) =>
    p.operacion == op &&
    !p.conError &&
    (a.idLocal != null ? p.dependeDe == a.idLocal : p.carga?['afectacion_id'] == a.registroId));

/// Lista priorizada. El estado de cada afectación viene de la vista del servidor: aquí solo se ordena.
///
/// Reinspecciones: solo un SEGUIMIENTO saca una afectación de la lista; finalizar una labor no basta.
///  - Tratada y sin seguimiento posterior: siempre aparece.
///  - Ya reinspeccionada sin cerrarse (mejoró, sin cambios, empeoró): vuelve a aparecer cuando vence la siguiente.
///
/// Cuándo toca (ronda final): el último evento más los días que la tabla `reinspeccion_dias` da para la severidad
/// ACTUAL ([plazos]). Una labor de reinspección planificada solo cambia esa fecha si es posterior, y mientras esté sin
/// atender (DEF-27). Sin tabla descargada no se inventa un número: la reinspección queda sin plazo definido.
List<ItemPendiente> construirPendientes(
  List<AfectacionEnfermedad> afectaciones,
  List<TareaSanidad> labores,
  DateTime hoy, {
  PlazosReinspeccion? plazos,
  List<RegistroPendiente> enCola = const [],
}) {
  final porTratar = <ItemPendiente>[];
  final reinspecciones = <ItemPendiente>[];

  for (final a in afectaciones) {
    // DEF-29: lo ya registrado en el teléfono no se vuelve a pedir, aunque el servidor todavía no lo sepa.
    if (guardadoEnCola(enCola, a, OperacionCola.seguimiento) || guardadoEnCola(enCola, a, OperacionCola.tratamiento)) continue;
    // DEF-23: «por tratar» es no tener tratamiento vigente, no solo estar ABIERTA. Así vuelven a la lista las que un
    // seguimiento sin tratamiento dejó EN_SEGUIMIENTO antes de la corrección del servidor.
    if (a.porTratar) {
      final labor = laborDeTratamientoPara(labores, a);
      porTratar.add(ItemPendiente(tipo: TipoPendiente.porTratar, afectacion: a, labor: labor));
    } else if (a.estado == 'EN_SEGUIMIENTO') {
      final labor = labores.where((t) => !t.esTratamiento && laborCubre(t, a)).firstOrNull;
      final planificada = parseFecha(labor?.fechaFin ?? labor?.fechaInicio);
      final ev = eventosEnOrden(a);
      final iTratamiento = ev.lastIndexWhere((e) => e.esTratamiento);
      final iSeguimiento = ev.lastIndexWhere((e) => !e.esTratamiento);
      final faltaTrasTratamiento = iTratamiento >= 0 && iSeguimiento < iTratamiento;
      // DEF-27 (pruebas en teléfono del 07/12): una afectación reinspeccionada hoy seguía saliendo como vencida
      // en la fecha de su labor, mientras la pantalla de la labor decía que ya estaba hecha. La fecha del
      // docente manda, pero solo mientras nadie la haya atendido: si la última reinspección es de esa fecha o
      // posterior, esa labor ya quedó cumplida y toca contar los días desde esa reinspección.
      final ultimaReinspeccion = !faltaTrasTratamiento && iSeguimiento >= 0 ? parseFecha(ev[iSeguimiento].fecha) : null;
      final planificadaPendiente =
          planificada != null && (ultimaReinspeccion == null || ultimaReinspeccion.isBefore(planificada)) ? planificada : null;
      // Errores del teléfono (22/12 y 26/12): «Mancha blanca de la hoja», severa, tratada el 7 dic en una labor
      // planificada para el 5 dic (o para el mismo 7), salía «Atrasada … desde el 5 dic» o «desde el 7 dic»: una
      // fecha anterior o igual al último evento. Ahora la fecha es el último evento más el plazo de su severidad, y
      // la planificada solo manda si cae después. Nunca es el mismo día del último evento ni uno anterior.
      final ultimoEvento = _masReciente([
        parseFecha(a.fechaDeteccion),
        parseFecha(a.fechaUltimoEvento),
        for (final e in ev) parseFecha(e.fecha),
      ]);
      final dias = plazos?.dias(severidadActual(a));
      final sugerida = ultimoEvento == null || dias == null ? null : ultimoEvento.add(Duration(days: dias < 1 ? 1 : dias));
      final limite = sugerida ?? ultimoEvento; // la planificada tiene que ser posterior a esto
      final planificadaGana =
          planificadaPendiente != null && (limite == null || _dia(planificadaPendiente).isAfter(_dia(limite)));
      final fecha = planificadaGana ? planificadaPendiente : sugerida;
      // Sin plazo conocido y ya reinspeccionada: no se sabe cuándo toca la siguiente, así que no se pide todavía.
      if (!faltaTrasTratamiento && (fecha == null || fecha.isAfter(hoy))) continue; // la siguiente aún no vence
      reinspecciones.add(ItemPendiente(
          tipo: TipoPendiente.reinspeccion, afectacion: a, labor: labor, fecha: fecha, fechaSugerida: !planificadaGana));
    }
  }

  porTratar.sort((x, y) {
    final c = (_ordenSeveridad[x.afectacion.severidad] ?? 3).compareTo(_ordenSeveridad[y.afectacion.severidad] ?? 3);
    return c != 0 ? c : (x.afectacion.fechaDeteccion ?? '').compareTo(y.afectacion.fechaDeteccion ?? '');
  });
  // Las que no tienen plazo van al final: no se sabe cuándo tocan.
  reinspecciones.sort((x, y) => x.fecha == null
      ? (y.fecha == null ? 0 : 1)
      : y.fecha == null
          ? -1
          : x.fecha!.compareTo(y.fecha!));
  return [...porTratar, ...reinspecciones];
}

DateTime? _masReciente(Iterable<DateTime?> fechas) {
  DateTime? m;
  for (final f in fechas) {
    if (f != null && (m == null || f.isAfter(m))) m = f;
  }
  return m;
}

DateTime _dia(DateTime f) => DateTime.utc(f.year, f.month, f.day);

/// Días de atraso de una reinspección (0 si toca hoy o más adelante). Se cuentan días de calendario: la fecha
/// puede traer hora y, comparada con la medianoche de hoy, un atraso de ayer daba 0 días.
int diasDeAtraso(ItemPendiente i, DateTime hoy) {
  if (i.fecha == null) return 0;
  final d = _dia(hoy).difference(_dia(i.fecha!)).inDays;
  return d < 0 ? 0 : d;
}

/// MEJ-05: cuándo toca la reinspección, en palabras. Antes decía «Fecha sugerida: 21 dic» y no se entendía si
/// tocaba ya o no. Lo primero es cuánto se ha pasado; la fecha del docente y la que propone la app se dicen
/// distinto, para que se sepa de dónde sale.
String cuandoToca(ItemPendiente i, DateTime hoy) {
  if (i.fecha == null) return 'Sin plazo definido'; // no hay días de reinspección descargados para su severidad
  final dias = diasDeAtraso(i, hoy);
  final fecha = fechaCortaDt(i.fecha!);
  if (dias > 0) return 'Atrasada ${dias == 1 ? '1 día' : '$dias días'} · desde el $fecha';
  if (_dia(i.fecha!) == _dia(hoy)) return 'Toca hoy';
  return i.fechaSugerida ? 'Sugerida por la app para el $fecha' : 'Planificada para el $fecha';
}
