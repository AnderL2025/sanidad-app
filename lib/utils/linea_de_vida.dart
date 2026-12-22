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

/// Fecha en que una afectación quedó resuelta: la reinspección que la cerró.
DateTime? _cierre(AfectacionEnfermedad a) {
  if (a.estado != 'RESUELTA') return null;
  final ev = a.eventos.where((e) => e.estado != 'ANULADO' && !e.esTratamiento).toList();
  for (final e in ev.reversed) {
    if (e.resultado == 'CONTROLADA' || e.resultado == 'DESCARTADA') return parseFecha(e.fecha);
  }
  return parseFecha(a.fechaUltimoEvento);
}

/// Junta los tramos que se solapan, para no decir que la planta estuvo sana mientras seguía
/// afectada por otra cosa. Un tramo sin fin se come todo lo que venga después.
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
List<NodoVida> construirLineaDeVida(
  List<AfectacionEnfermedad> afectaciones,
  DateTime hoy, {
  String? fechaSiembra,
}) {
  final act = afectaciones.where((a) => a.estado != 'ANULADA' && parseFecha(a.fechaDeteccion) != null).toList()
    ..sort((x, y) => (x.fechaDeteccion ?? '').compareTo(y.fechaDeteccion ?? ''));
  if (act.isEmpty && fechaSiembra == null) return const [];

  final tramos = _unir([for (final a in act) _Tramo(parseFecha(a.fechaDeteccion)!, _cierre(a))]);
  final nodos = <NodoVida>[];
  final siembra = parseFecha(fechaSiembra);
  if (siembra != null) {
    nodos.add(NodoVida(tipo: TipoNodo.siembra, titulo: 'Sembrada', fecha: siembra));
  }

  // Antes de cada tramo afectado se cuenta cuánto llevaba sana: desde la siembra o desde que se
  // recuperó de lo anterior.
  DateTime? sanaDesde = siembra;
  for (var i = 0; i < tramos.length; i++) {
    final t = tramos[i];
    if (sanaDesde != null && t.inicio.isAfter(sanaDesde)) {
      nodos.add(NodoVida(
        tipo: TipoNodo.sana,
        titulo: 'Sin afectaciones',
        fecha: sanaDesde,
        detalle: 'durante ${duracionEntre(sanaDesde, t.inicio)}',
      ));
    }
    for (final a in act.where((a) => !parseFecha(a.fechaDeteccion)!.isBefore(t.inicio) && (t.fin == null || !parseFecha(a.fechaDeteccion)!.isAfter(t.fin!)))) {
      nodos.addAll(_capitulo(a, hoy));
    }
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

/// Lo que le pasó a la planta por una afectación concreta: la detección, lo que se le aplicó,
/// cada revisión posterior y cómo terminó.
List<NodoVida> _capitulo(AfectacionEnfermedad a, DateTime hoy) {
  final nombre = a.enfermedad ?? a.tipo.titulo;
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
  for (final e in ev) {
    final tratada = ev.takeWhile((x) => x != e).any((x) => x.esTratamiento);
    nodos.add(e.esTratamiento
        ? NodoVida(
            tipo: TipoNodo.tratamiento,
            titulo: 'Tratada con ${e.insumo ?? 'un producto sin registrar'}',
            fecha: parseFecha(e.fecha),
            detalle: e.dosis == null ? null : '${formatoNumero(e.dosis!)} ${e.dosisUnidad ?? ''}'.trim(),
            observacion: e.observacion,
            registroId: a.registroId,
          )
        : NodoVida(
            tipo: TipoNodo.reinspeccion,
            titulo: 'Revisada: ${textoResultado(e.resultado, tratada: tratada)}',
            fecha: parseFecha(e.fecha),
            observacion: e.observacion,
            registroId: a.registroId,
            severidad: e.severidad,
          ));
  }

  final cierre = _cierre(a);
  if (cierre != null) {
    final falsa = ev.isNotEmpty && ev.last.resultado == 'DESCARTADA';
    nodos.add(NodoVida(
      tipo: TipoNodo.recuperada,
      titulo: falsa ? 'Descartada: no era $nombre' : 'Recuperada de $nombre',
      fecha: cierre,
      detalle: falsa ? null : 'duró ${duracionEntre(parseFecha(a.fechaDeteccion)!, cierre)}',
      registroId: a.registroId,
    ));
  } else {
    final desde = parseFecha(a.fechaUltimoEvento ?? a.fechaDeteccion);
    nodos.add(NodoVida(
      tipo: TipoNodo.enCurso,
      titulo: a.porTratar ? 'Sigue por tratar' : 'Sigue en seguimiento',
      fecha: desde,
      detalle: desde == null ? null : 'desde hace ${duracionEntre(desde, hoy)}',
      registroId: a.registroId,
      severidad: a.severidad,
    ));
  }
  return nodos;
}
