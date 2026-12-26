import '../models/afectacion_enfermedad.dart';
import '../models/estado_sanidad.dart';
import '../models/severidad.dart';
import '../widgets/linea_eventos.dart' show textoResultado;
import 'fecha.dart';
import 'orden_eventos.dart';
import 'pendientes.dart' show severidadActual;

/// MEJ-01: el historial de una planta contaba afectaciones sueltas; no se leía como lo que pasó.
/// Aquí se arma la historia completa y en orden: cuándo se sembró, cuándo enfermó, con qué se trató,
/// cuándo se recuperó y cuánto estuvo sana entre una cosa y otra.
enum TipoNodo { siembra, inicioRegistro, sana, deteccion, tratamiento, reinspeccion, recuperada, enCurso }

class NodoVida {
  const NodoVida({
    required this.tipo,
    required this.titulo,
    this.fecha,
    this.detalle,
    this.observacion,
    this.registroId,
    this.severidad,
    this.clave,
  });

  final TipoNodo tipo;
  final String titulo;
  final DateTime? fecha;
  final String? detalle; // línea secundaria (duración, insumo, resultado)
  final String? observacion; // lo que escribió quien registró
  final int? registroId; // afectación a la que pertenece, para abrir su ficha
  final String? severidad;

  /// Identifica el paso para que una marca de la barra de vida pueda llevar hasta él: «d»+id la detección,
  /// «e»+id un tratamiento o una reinspección (id del evento) y «r»+id la resolución (id de la afectación).
  final String? clave;
}

/// Un tramo en el que la planta estuvo afectada: desde la detección hasta que se resolvió (o aún abierto).
class _Tramo {
  _Tramo(this.inicio, this.fin);
  final DateTime inicio;
  DateTime? fin; // null = sigue abierta
}


/// La reinspección que cerró una afectación resuelta (CONTROLADA o DESCARTADA), si se conoce.
EventoAfectacion? _eventoDeCierre(AfectacionEnfermedad a) {
  if (a.estado != 'RESUELTA') return null;
  return eventosEnOrden(a).where((e) => !e.esTratamiento && (e.resultado == 'CONTROLADA' || e.resultado == 'DESCARTADA')).lastOrNull;
}

/// Fecha en que una afectación quedó resuelta (null = sigue abierta). Manda la `fecha_resolucion` de la vista del
/// servidor; sin ella (copia local antigua o sin conexión) se calcula: la reinspección que la cerró, su último evento
/// y, a falta de eso, la detección. Una RESUELTA nunca se cuenta como abierta.
DateTime? _cierre(AfectacionEnfermedad a) {
  if (a.estado != 'RESUELTA') return null;
  final inicio = parseFecha(a.fechaDeteccion)!;
  final f = parseFecha(a.fechaResolucion) ??
      parseFecha(_eventoDeCierre(a)?.fecha) ??
      parseFecha(a.fechaUltimoEvento) ??
      inicio;
  return f.isBefore(inicio) ? inicio : f;
}

/// Junta los tramos que se solapan, para no decir que la planta estuvo sana mientras seguía
/// afectada por otra cosa. Un tramo sin fin se come todo lo que venga después.
/// Espera los tramos ordenados por inicio.
List<_Tramo> _unir(List<_Tramo> tramos) {
  final out = <_Tramo>[];
  for (final t in tramos) {
    if (out.isEmpty) {
      out.add(_Tramo(t.inicio, t.fin));
      continue;
    }
    final ult = out.last;
    if (ult.fin == null || !t.inicio.isAfter(ult.fin!)) {
      if (ult.fin != null && (t.fin == null || t.fin!.isAfter(ult.fin!))) ult.fin = t.fin;
    } else {
      out.add(_Tramo(t.inicio, t.fin));
    }
  }
  return out;
}

/// La historia de la planta, del día más antiguo al más reciente.
///
/// Las afectaciones anuladas no entran: se registraron por error y no forman parte de lo que le pasó.
///
/// [incluir] deja fuera de la vista las que no pasan el filtro del historial, pero los tramos sanos se
/// calculan siempre con todas: una planta no estuvo «sin afectaciones» solo porque el filtro oculte una plaga.
///
/// Ronda final: antes de [fechaInicioRegistro] (la del lote; sin ella, el primer evento de la planta) el sistema no
/// registraba nada, así que ese tiempo no se cuenta como sano. La línea marca el paso «El lote empieza a registrarse»
/// (si la fecha es la del lote) o «Primer registro de esta planta» (si es su primer evento).
List<NodoVida> construirLineaDeVida(
  List<AfectacionEnfermedad> afectaciones,
  DateTime hoy, {
  String? fechaSiembra,
  String? fechaInicioRegistro,
  bool Function(AfectacionEnfermedad a)? incluir,
}) {
  DateTime deteccion(AfectacionEnfermedad a) => parseFecha(a.fechaDeteccion)!;
  final act = afectaciones.where((a) => a.estado != 'ANULADA' && parseFecha(a.fechaDeteccion) != null).toList()
    ..sort((x, y) => deteccion(x).compareTo(deteccion(y)));
  final visibles = incluir == null ? act : act.where(incluir).toList();
  final siembra = parseFecha(fechaSiembra);
  final registro = inicioDeRegistros(act, fechaInicioRegistro);
  if (act.isEmpty && siembra == null && registro == null) return const [];

  final tramos = _unir([for (final a in act) _Tramo(deteccion(a), _cierre(a))]);
  final nodos = <NodoVida>[];
  if (siembra != null) {
    nodos.add(NodoVida(tipo: TipoNodo.siembra, titulo: 'Sembrada', fecha: siembra));
  }
  final hueco = siembra != null && registro != null && registro.isAfter(siembra);
  // Sin fecha del lote y sin hueco desde la siembra, el paso caería el mismo día de la primera detección: sobra.
  if (registro != null && (hueco || parseFecha(fechaInicioRegistro) != null)) {
    nodos.add(NodoVida(
      tipo: TipoNodo.inicioRegistro,
      // Acabado: el paso salía con fechas distintas en plantas del mismo lote y sonaba a algo del lote. Ahora dice
      // de dónde sale la fecha.
      titulo: registroDelLote(act, fechaInicioRegistro) ? 'El lote empieza a registrarse' : 'Primer registro de esta planta',
      fecha: registro,
      detalle: hueco ? 'antes, ${duracionEntre(siembra, registro)} sin registros' : null,
    ));
  }

  // Antes de cada tramo afectado se cuenta cuánto llevaba sana: desde que el sistema registra (o la siembra) o
  // desde que se recuperó de lo anterior.
  DateTime? sanaDesde = registro ?? siembra;
  for (final t in tramos) {
    if (sanaDesde != null && t.inicio.isAfter(sanaDesde)) {
      nodos.add(NodoVida(
        tipo: TipoNodo.sana,
        titulo: 'Sin afectaciones',
        fecha: sanaDesde,
        detalle: 'durante ${duracionEntre(sanaDesde, t.inicio)}',
      ));
    }
    final delTramo = visibles.where((a) => !deteccion(a).isBefore(t.inicio) && (t.fin == null || !deteccion(a).isAfter(t.fin!))).toList();
    nodos.addAll(_tramoAfectado(delTramo, hoy));
    sanaDesde = t.fin;
  }
  // Acabado: la cronología termina en el último evento real. Ya no cierra con «Sana · desde hace…» (un estado, no un
  // evento; lo dice la cifra «Lleva sana» de la barra), y lo que sigue abierto (los nodos enCurso) lo muestra la
  // pantalla en un bloque aparte, «Qué queda pendiente hoy».
  return nodos;
}

/// Los nodos que no son eventos sino lo que sigue abierto hoy («Sigue por tratar», «Sigue en seguimiento»), lo más
/// atrasado primero (el que lleva más tiempo sin un evento). Van fuera de la cronología.
List<NodoVida> pendientesDeHoy(List<NodoVida> nodos) {
  final abiertos = nodos.where((n) => n.tipo == TipoNodo.enCurso).toList();
  final posicion = {for (var i = 0; i < abiertos.length; i++) abiertos[i]: i};
  abiertos.sort((x, y) {
    final c = (x.fecha ?? DateTime(9999)).compareTo(y.fecha ?? DateTime(9999));
    return c != 0 ? c : posicion[x]!.compareTo(posicion[y]!);
  });
  return abiertos;
}

/// Los pasos de un tramo afectado, en orden de fecha aunque haya varias afectaciones a la vez.
///
/// Si dos se solapan (enfermó de una y, sin curarse, apareció otra) sus pasos se intercalan por fecha y
/// cada uno dice de cuál es. Lo que sigue abierto va al final: es cómo está la planta hoy.
List<NodoVida> _tramoAfectado(List<AfectacionEnfermedad> xs, DateTime hoy) {
  final varias = xs.length > 1;
  final pasos = <({DateTime orden, int n, NodoVida nodo})>[];
  final abiertos = <NodoVida>[];
  var n = 0;
  for (final a in xs) {
    var ultima = parseFecha(a.fechaDeteccion)!; // un paso sin fecha se queda junto al anterior de su afectación
    for (final nodo in _capitulo(a, hoy, conNombre: varias)) {
      if (nodo.tipo == TipoNodo.enCurso) {
        abiertos.add(nodo);
        continue;
      }
      if (nodo.fecha != null) ultima = nodo.fecha!;
      pasos.add((orden: ultima, n: n++, nodo: nodo));
    }
  }
  pasos.sort((x, y) {
    final c = x.orden.compareTo(y.orden);
    return c != 0 ? c : x.n.compareTo(y.n);
  });
  return [for (final p in pasos) p.nodo, ...abiertos];
}

/// Lo que le pasó a la planta por una afectación concreta: la detección, lo que se le aplicó,
/// cada revisión posterior y cómo terminó. Con [conNombre], cada paso dice de qué afectación es.
List<NodoVida> _capitulo(AfectacionEnfermedad a, DateTime hoy, {bool conNombre = false}) {
  final nombre = a.enfermedad ?? a.tipo.titulo;
  String? conQue(String? detalle) => conNombre ? [nombre, ?detalle].join(' · ') : detalle;
  final nodos = <NodoVida>[
    NodoVida(
      tipo: TipoNodo.deteccion,
      titulo: 'Afectada por $nombre',
      fecha: parseFecha(a.fechaDeteccion),
      observacion: a.observacion,
      registroId: a.registroId,
      severidad: a.severidadInicial ?? a.severidad,
      clave: 'd${a.registroId}',
    ),
  ];

  final ev = eventosEnOrden(a); // por fecha; el mismo día, el tratamiento antes que su reinspección
  for (var i = 0; i < ev.length; i++) {
    final e = ev[i];
    final tratada = ev.take(i).any((x) => x.esTratamiento);
    nodos.add(e.esTratamiento
        ? NodoVida(
            tipo: TipoNodo.tratamiento,
            titulo: 'Tratada con ${e.insumo ?? 'un producto sin registrar'}',
            fecha: parseFecha(e.fecha),
            detalle: conQue(e.dosis == null ? null : '${formatoNumero(e.dosis!)} ${e.dosisUnidad ?? ''}'.trim()),
            observacion: e.observacion,
            registroId: a.registroId,
            clave: 'e${e.id}',
          )
        : NodoVida(
            tipo: TipoNodo.reinspeccion,
            titulo: 'Revisada: ${textoResultado(e.resultado, tratada: tratada)}',
            fecha: parseFecha(e.fecha),
            detalle: conQue(null),
            observacion: e.observacion,
            registroId: a.registroId,
            severidad: e.severidad,
            clave: 'e${e.id}',
          ));
  }

  final cierre = _cierre(a);
  if (cierre != null) {
    final falsa = _eventoDeCierre(a)?.resultado == 'DESCARTADA';
    nodos.add(NodoVida(
      tipo: TipoNodo.recuperada,
      titulo: falsa ? 'Descartada: no era $nombre' : 'Recuperada de $nombre',
      fecha: cierre,
      detalle: falsa ? null : _duro(parseFecha(a.fechaDeteccion)!, cierre),
      registroId: a.registroId,
      clave: 'r${a.registroId}',
    ));
  } else {
    final desde = parseFecha(a.fechaUltimoEvento) ?? parseFecha(a.fechaDeteccion);
    nodos.add(NodoVida(
      tipo: TipoNodo.enCurso,
      titulo: a.porTratar ? 'Sigue por tratar' : 'Sigue en seguimiento',
      fecha: desde,
      // Fuera de la cronología, la fila tiene que decir siempre de qué afectación es.
      detalle: [nombre, if (desde != null) desdeHace(desde, hoy)].join(' · '),
      registroId: a.registroId,
      severidad: a.severidad,
    ));
  }
  return nodos;
}

/// «duró 12 días»; si se resolvió el día en que se detectó, «se resolvió el mismo día» (no «duró el mismo día»).
String _duro(DateTime desde, DateTime hasta) {
  final d = duracionEntre(desde, hasta);
  return d == 'el mismo día' ? 'se resolvió el mismo día' : 'duró $d';
}

/// Desde cuándo hay registros de la planta: la fecha de inicio de registro del lote o, si el lote no la tiene, el
/// primer evento de la planta. Nunca después de la primera detección. Null si no hay ni una cosa ni la otra.
DateTime? inicioDeRegistros(List<AfectacionEnfermedad> afectaciones, String? fechaInicioRegistro) {
  final lote = parseFecha(fechaInicioRegistro);
  DateTime? primera;
  for (final a in afectaciones) {
    final f = a.estado == 'ANULADA' ? null : parseFecha(a.fechaDeteccion);
    if (f != null && (primera == null || f.isBefore(primera))) primera = f;
  }
  if (lote == null) return primera;
  return primera != null && primera.isBefore(lote) ? primera : lote;
}

/// ¿La fecha de [inicioDeRegistros] es la del lote? Si no, es el primer evento de la planta (el lote no tiene fecha o
/// la planta ya tenía registros antes).
bool registroDelLote(List<AfectacionEnfermedad> afectaciones, String? fechaInicioRegistro) {
  final lote = parseFecha(fechaInicioRegistro);
  return lote != null && inicioDeRegistros(afectaciones, fechaInicioRegistro) == lote;
}

/// Un evento de la planta, para su marca sobre la barra de vida.
class MarcaVida {
  const MarcaVida({required this.fecha, required this.tipo, required this.registroId, required this.nombre, required this.clave});
  final DateTime fecha; // día
  final TipoNodo tipo; // deteccion, tratamiento, reinspeccion o recuperada (resolución)
  final int registroId;
  final String nombre; // de la afectación
  final String clave; // la del paso de la línea de vida al que lleva (ver [NodoVida.clave])

  String get que => switch (tipo) {
        TipoNodo.deteccion => 'detección',
        TipoNodo.tratamiento => 'tratamiento',
        TipoNodo.reinspeccion => 'reinspección',
        _ => 'resolución',
      };

  /// Lo que dice el lector de pantalla: «14 oct 2026, detección de Perforador del fruto».
  String get descripcion => '${fechaCortaDt(fecha)}, $que de $nombre';
}

// ───────────────────────── Barra de vida ─────────────────────────

/// Un tramo de la barra de vida: del día [inicio] (incluido) al día [fin] (excluido).
class TramoVida {
  const TramoVida({required this.inicio, required this.fin, required this.estado, this.registroId, this.sinRegistros = false});
  final DateTime inicio;
  final DateTime fin;
  final EstadoSanidad estado; // sana, porTratar o enSeguimiento
  final int? registroId; // afectación a cuyo capítulo lleva al tocarlo (null en los tramos sanos)
  final bool sinRegistros; // antes de que el sistema empezara a registrar: ni sana ni afectada, no se sabe

  int get dias => fin.difference(inicio).inDays;
  bool get afectado => !sinRegistros && estado != EstadoSanidad.sana;
  bool get sana => !sinRegistros && estado == EstadoSanidad.sana;
}

/// Lo que la barra de vida y sus tres cifras necesitan.
class ResumenVida {
  const ResumenVida({
    required this.inicio,
    required this.hoy,
    required this.desdeSiembra,
    required this.tramos,
    required this.detecciones,
    required this.afectaciones,
    required this.diasSana,
    required this.masGrave,
    required this.masGraveNombre,
    this.desdeInicioRegistro = false,
    this.inicioRegistro,
    this.registroDelLote = false,
    this.marcas = const [],
    this.masGraveAhora,
  });

  final DateTime inicio; // siembra; sin ella, el inicio de registros o la primera detección
  final bool desdeInicioRegistro; // sin siembra, la barra empieza en la fecha de inicio de registro del lote
  final DateTime hoy;
  final bool desdeSiembra;
  final List<TramoVida> tramos; // cubren de [inicio] a [hoy] incluido, sin huecos
  final List<({DateTime fecha, int registroId})> detecciones; // una marca por detección
  final int afectaciones; // cuántas ha tenido (sin las anuladas)
  final int? diasSana; // cuántos días lleva sana hoy; null si hoy sigue afectada
  final Severidad? masGrave; // la peor severidad que llegó a tener
  final String? masGraveNombre;
  final Severidad? masGraveAhora; // la severidad actual de esa afectación, si sigue abierta y ya no es la peor
  final DateTime? inicioRegistro; // día en que empiezan los registros (ver [inicioDeRegistros])
  final bool registroDelLote; // esa fecha es la del lote y no el primer evento de la planta
  final List<MarcaVida> marcas; // un evento por marca, en orden de fecha

  int get diasTotal => tramos.fold(0, (n, t) => n + t.dias);
  int get diasAfectada => tramos.where((t) => t.afectado).fold(0, (n, t) => n + t.dias);
  int get diasSinRegistros => tramos.where((t) => t.sinRegistros).fold(0, (n, t) => n + t.dias);
}

DateTime _d(DateTime f) => DateTime.utc(f.year, f.month, f.day);
const _unDia = Duration(days: 1);

/// MEJ (segunda vuelta): la vida de la planta en una sola barra, de la siembra (o la primera detección) a hoy.
///
/// En cada día la barra toma el peor estado de las afectaciones vigentes ese día: «por tratar» desde la detección
/// hasta su primer tratamiento, «en seguimiento» desde el tratamiento hasta que se cierra, y «sana» si no había
/// ninguna. Las anuladas no entran. Null si no hay de dónde partir (ni siembra ni detecciones).
///
/// Ronda final: de la siembra a [fechaInicioRegistro] (la del lote; sin ella, el primer evento de la planta) la
/// barra va en gris, «sin registros»: el sistema no llevaba el historial y no se puede decir que estuviera sana.
ResumenVida? resumenDeVida(List<AfectacionEnfermedad> afectaciones, DateTime hoy, {String? fechaSiembra, String? fechaInicioRegistro}) {
  final act = afectaciones.where((a) => a.estado != 'ANULADA' && parseFecha(a.fechaDeteccion) != null).toList()
    ..sort((x, y) => parseFecha(x.fechaDeteccion)!.compareTo(parseFecha(y.fechaDeteccion)!));
  final siembra = parseFecha(fechaSiembra);
  final registro = inicioDeRegistros(act, fechaInicioRegistro);
  final origen = siembra == null ? registro : (registro != null && registro.isBefore(siembra) ? registro : siembra);
  if (origen == null) return null;
  final inicio = _d(origen);
  final fin = _d(hoy).isBefore(inicio) ? inicio.add(_unDia) : _d(hoy).add(_unDia); // hoy incluido
  final desdeRegistro = registro == null ? inicio : _d(registro); // antes de este día: sin registros

  // Intervalos de cada afectación: [desde, hasta) por tratar y en seguimiento.
  final intervalos = <({DateTime desde, DateTime hasta, EstadoSanidad estado, int id, DateTime deteccion})>[];
  for (final a in act) {
    final det = _d(parseFecha(a.fechaDeteccion)!);
    final c = _cierre(a);
    var hasta = c == null ? fin : _d(c);
    if (!hasta.isAfter(det)) hasta = det.add(_unDia); // cerrada el mismo día: se ve al menos ese día
    final t = eventosEnOrden(a).where((e) => e.esTratamiento).map((e) => parseFecha(e.fecha)).nonNulls.firstOrNull;
    final tratada = t == null ? null : _d(t);
    final corte = tratada == null || tratada.isAfter(hasta) ? hasta : (tratada.isBefore(det) ? det : tratada);
    if (corte.isAfter(det)) intervalos.add((desde: det, hasta: corte, estado: EstadoSanidad.porTratar, id: a.registroId, deteccion: det));
    if (hasta.isAfter(corte)) intervalos.add((desde: corte, hasta: hasta, estado: EstadoSanidad.enSeguimiento, id: a.registroId, deteccion: det));
  }

  // Cortes de la barra: cada cambio de algún intervalo, dentro de [inicio, fin].
  final cortes = <DateTime>{inicio, fin, if (desdeRegistro.isAfter(inicio) && desdeRegistro.isBefore(fin)) desdeRegistro};
  for (final i in intervalos) {
    for (final f in [i.desde, i.hasta]) {
      if (f.isAfter(inicio) && f.isBefore(fin)) cortes.add(f);
    }
  }
  final orden = cortes.toList()..sort();
  const peso = {EstadoSanidad.porTratar: 2, EstadoSanidad.enSeguimiento: 1};
  final tramos = <TramoVida>[];
  for (var k = 0; k + 1 < orden.length; k++) {
    final p = orden[k];
    final vigentes = intervalos.where((i) => !i.desde.isAfter(p) && i.hasta.isAfter(p)).toList();
    var estado = EstadoSanidad.sana;
    int? id;
    DateTime? detMin;
    for (final i in vigentes) {
      if ((peso[i.estado] ?? 0) > (peso[estado] ?? 0)) estado = i.estado;
      if (detMin == null || i.deteccion.isBefore(detMin)) {
        detMin = i.deteccion;
        id = i.id;
      }
    }
    final sinRegistros = vigentes.isEmpty && p.isBefore(desdeRegistro);
    final previo = tramos.lastOrNull;
    if (previo != null && previo.estado == estado && previo.registroId == id && previo.sinRegistros == sinRegistros) {
      tramos[tramos.length - 1] =
          TramoVida(inicio: previo.inicio, fin: orden[k + 1], estado: estado, registroId: id, sinRegistros: sinRegistros);
    } else {
      tramos.add(TramoVida(inicio: p, fin: orden[k + 1], estado: estado, registroId: id, sinRegistros: sinRegistros));
    }
  }

  Severidad? masGrave;
  String? nombre;
  AfectacionEnfermedad? deLaMasGrave;
  for (final a in act) {
    for (final c in [a.severidadInicial, a.severidad, for (final e in eventosEnOrden(a)) e.severidad]) {
      final s = Severidad.deClave(c);
      if (s != null && (masGrave == null || s.index > masGrave.index)) {
        masGrave = s;
        nombre = a.enfermedad ?? a.tipo.titulo;
        deLaMasGrave = a;
      }
    }
  }
  // Acabado: la barra mostraba lo peor que llegó a estar y la labor cómo está ahora, y parecían contradecirse.
  final ahora = deLaMasGrave == null || deLaMasGrave.estado == 'RESUELTA' ? null : Severidad.deClave(severidadActual(deLaMasGrave));

  final marcas = <MarcaVida>[];
  for (final a in act) {
    final n = a.enfermedad ?? a.tipo.titulo;
    marcas.add(MarcaVida(fecha: _d(parseFecha(a.fechaDeteccion)!), tipo: TipoNodo.deteccion, registroId: a.registroId, nombre: n, clave: 'd${a.registroId}'));
    for (final e in eventosEnOrden(a)) {
      final f = parseFecha(e.fecha);
      if (f == null) continue;
      marcas.add(MarcaVida(
        fecha: _d(f),
        tipo: e.esTratamiento ? TipoNodo.tratamiento : TipoNodo.reinspeccion,
        registroId: a.registroId,
        nombre: n,
        clave: 'e${e.id}',
      ));
    }
    final c = _cierre(a);
    if (c != null) marcas.add(MarcaVida(fecha: _d(c), tipo: TipoNodo.recuperada, registroId: a.registroId, nombre: n, clave: 'r${a.registroId}'));
  }
  // El mismo día, en el orden en que se armaron (la detección, lo que se le hizo, su cierre): List.sort no es estable.
  final posicion = {for (var i = 0; i < marcas.length; i++) marcas[i]: i};
  marcas.sort((x, y) {
    final c = x.fecha.compareTo(y.fecha);
    return c != 0 ? c : posicion[x]!.compareTo(posicion[y]!);
  });

  final ultimo = tramos.last;
  return ResumenVida(
    inicio: inicio,
    hoy: fin.subtract(_unDia),
    desdeSiembra: siembra != null && !_d(siembra).isAfter(inicio),
    desdeInicioRegistro: siembra == null && parseFecha(fechaInicioRegistro) != null && _d(parseFecha(fechaInicioRegistro)!) == inicio,
    tramos: tramos,
    detecciones: [for (final a in act) (fecha: _d(parseFecha(a.fechaDeteccion)!), registroId: a.registroId)],
    afectaciones: act.length,
    diasSana: !ultimo.sana ? null : fin.subtract(_unDia).difference(ultimo.inicio).inDays,
    masGrave: masGrave,
    masGraveNombre: nombre,
    masGraveAhora: ahora == masGrave ? null : ahora,
    inicioRegistro: registro == null ? null : _d(registro),
    registroDelLote: registroDelLote(act, fechaInicioRegistro),
    marcas: marcas,
  );
}

/// La barra en una frase, para el lector de pantalla: «Vida de la planta: de 33 meses, 31 sin registros, 2 con
/// afectaciones. Hoy sigue afectada.» Se cuenta en meses desde 60 días; antes, en días. Cada parte sale solo si no
/// es cero, y las partes suman el total.
String describirVida(ResumenVida r) {
  final total = r.diasTotal;
  final enMeses = total >= 60;
  int aUnidad(int dias) => enMeses ? (dias / 30.44).round() : dias;
  String cant(int n, String uno, String varios) => '$n ${n == 1 ? uno : varios}';
  final t = aUnidad(total);
  final s = aUnidad(r.diasSinRegistros).clamp(r.diasSinRegistros > 0 ? 1 : 0, t);
  final a = aUnidad(r.diasAfectada).clamp(r.diasAfectada > 0 ? 1 : 0, t - s);
  final sana = t - s - a;
  final unidad = enMeses ? ('mes', 'meses') : ('día', 'días');
  final ultimo = r.tramos.last;
  final hoy = ultimo.sinRegistros ? 'Aún no hay registros.' : (ultimo.afectado ? 'Hoy sigue afectada.' : 'Hoy está sana.');
  final de = 'Vida de la planta: de ${cant(t, unidad.$1, unidad.$2)}';
  if (r.afectaciones == 0 && s == 0) return '$de, siempre sana. $hoy';
  final partes = [if (s > 0) '$s sin registros', if (sana > 0) '$sana sana', if (a > 0) '$a con afectaciones'];
  return '$de, ${partes.join(', ')}. $hoy';
}

