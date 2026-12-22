import '../models/afectacion_enfermedad.dart';
import '../widgets/linea_eventos.dart' show textoResultado;
import 'fecha.dart';

/// MEJ-01: el historial de una planta contaba afectaciones sueltas; no se leía como lo que pasó.
/// Aquí se arma la historia completa y en orden: cuándo se sembró, cuándo enfermó, con qué se trató,
/// cuándo se recuperó y cuánto estuvo sana entre una cosa y otra.
enum TipoNodo { siembra, sana, deteccion, tratamiento, reinspeccion, recuperada, enCurso }

class NodoVida {
  const NodoVida({
    required this.tipo,
    required this.titulo,
    this.fecha,
    this.detalle,
    this.observacion,
    this.registroId,
    this.severidad,
  });

  final TipoNodo tipo;
  final String titulo;
  final DateTime? fecha;
  final String? detalle; // línea secundaria (duración, insumo, resultado)
  final String? observacion; // lo que escribió quien registró
  final int? registroId; // afectación a la que pertenece, para abrir su ficha
  final String? severidad;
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
  return a.eventos
      .where((e) => e.estado != 'ANULADO' && !e.esTratamiento && (e.resultado == 'CONTROLADA' || e.resultado == 'DESCARTADA'))
      .lastOrNull;
}

/// Fecha en que una afectación quedó resuelta (null = sigue abierta). Si no se sabe qué reinspección la
/// cerró, se usa su último evento y, a falta de eso, la detección: una RESUELTA nunca se cuenta como abierta.
DateTime? _cierre(AfectacionEnfermedad a) {
  if (a.estado != 'RESUELTA') return null;
  final inicio = parseFecha(a.fechaDeteccion)!;
  final f = parseFecha(_eventoDeCierre(a)?.fecha) ?? parseFecha(a.fechaUltimoEvento) ?? inicio;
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
List<NodoVida> construirLineaDeVida(
  List<AfectacionEnfermedad> afectaciones,
  DateTime hoy, {
  String? fechaSiembra,
  bool Function(AfectacionEnfermedad a)? incluir,
}) {
  DateTime deteccion(AfectacionEnfermedad a) => parseFecha(a.fechaDeteccion)!;
  final act = afectaciones.where((a) => a.estado != 'ANULADA' && parseFecha(a.fechaDeteccion) != null).toList()
    ..sort((x, y) => deteccion(x).compareTo(deteccion(y)));
  final visibles = incluir == null ? act : act.where(incluir).toList();
  final siembra = parseFecha(fechaSiembra);
  if (act.isEmpty && siembra == null) return const [];

  final tramos = _unir([for (final a in act) _Tramo(deteccion(a), _cierre(a))]);
  final nodos = <NodoVida>[];
  if (siembra != null) {
    nodos.add(NodoVida(tipo: TipoNodo.siembra, titulo: 'Sembrada', fecha: siembra));
  }

  // Antes de cada tramo afectado se cuenta cuánto llevaba sana: desde la siembra o desde que se
  // recuperó de lo anterior.
  DateTime? sanaDesde = siembra;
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

  if (sanaDesde != null && hoy.isAfter(sanaDesde)) {
    nodos.add(NodoVida(
      tipo: TipoNodo.sana,
      titulo: 'Sana',
      fecha: sanaDesde,
      detalle: 'desde hace ${duracionEntre(sanaDesde, hoy)}',
    ));
  }
  return nodos;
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
    ),
  ];

  final ev = a.eventos.where((e) => e.estado != 'ANULADO').toList();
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
          )
        : NodoVida(
            tipo: TipoNodo.reinspeccion,
            titulo: 'Revisada: ${textoResultado(e.resultado, tratada: tratada)}',
            fecha: parseFecha(e.fecha),
            detalle: conQue(null),
            observacion: e.observacion,
            registroId: a.registroId,
            severidad: e.severidad,
          ));
  }

  final cierre = _cierre(a);
  if (cierre != null) {
    final falsa = _eventoDeCierre(a)?.resultado == 'DESCARTADA';
    nodos.add(NodoVida(
      tipo: TipoNodo.recuperada,
      titulo: falsa ? 'Descartada: no era $nombre' : 'Recuperada de $nombre',
      fecha: cierre,
      detalle: falsa ? null : 'duró ${duracionEntre(parseFecha(a.fechaDeteccion)!, cierre)}',
      registroId: a.registroId,
    ));
  } else {
    final desde = parseFecha(a.fechaUltimoEvento) ?? parseFecha(a.fechaDeteccion);
    nodos.add(NodoVida(
      tipo: TipoNodo.enCurso,
      titulo: a.porTratar ? 'Sigue por tratar' : 'Sigue en seguimiento',
      fecha: desde,
      detalle: conQue(desde == null ? null : 'desde hace ${duracionEntre(desde, hoy)}'),
      registroId: a.registroId,
      severidad: a.severidad,
    ));
  }
  return nodos;
}
