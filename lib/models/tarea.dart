import 'package:flutter/foundation.dart' show debugPrint;
import 'afectacion_enfermedad.dart';
import 'tarea_campos.dart';

int? _entero(dynamic v) => v is num ? v.toInt() : int.tryParse(v?.toString() ?? '');
double? _decimal(dynamic v) => v is num ? v.toDouble() : double.tryParse(v?.toString() ?? '');

/// Nombre de un dato que el ERP puede entregar como texto o como objeto.
String? _nombre(dynamic v) => (v is Map ? primerValor(v, CamposTarea.nombreDeObjeto) : v)?.toString();

/// Planta sobre la que se planificó la tarea.
class PlantaDeTarea {
  const PlantaDeTarea(this.id, this.codigo);
  final int id;
  final String? codigo;
}

/// Insumo previsto por el docente para la tarea.
class InsumoPlanificado {
  const InsumoPlanificado({required this.insumoId, this.nombre, this.unidad, this.cantidad});
  final int insumoId;
  final String? nombre;
  final String? unidad;
  final double? cantidad;
}

/// Tarea de Sanidad recibida de GET /agronomia/mis-tareas. Es del ERP: la app solo la lee y la finaliza.
class TareaSanidad {
  TareaSanidad({
    required this.id,
    required this.tipo,
    required this.estado,
    required this.loteId,
    this.lote,
    this.plantas = const [],
    this.insumos = const [],
    this.fechaInicio,
    this.fechaFin,
    this.observacion,
    this.fotosMinimas = 0,
    this.fotosFaltantes,
    this.tipoTareaId,
    this.consumeInsumos,
  });

  final int id;
  final String tipo; // «Inspeccion Fitosanitaria» o «Tratamiento Fitosanitario»
  final String estado; // PENDIENTE | EN_PROCESO | FINALIZADA | CANCELADA
  final int loteId;
  final String? lote;
  final List<PlantaDeTarea> plantas; // vacío = todo el lote
  final List<InsumoPlanificado> insumos;
  final String? fechaInicio;
  final String? fechaFin;
  final String? observacion;
  final int fotosMinimas; // v13: fotos de evidencia que pide cada evento de esta labor
  final int? fotosFaltantes; // DEF-19: las que le faltan a la labor para poder finalizarla (null = el ERP no lo manda)

  final int? tipoTareaId;
  final bool? consumeInsumos; // DEF-21: del tipo, según GET /tipos-tarea (null = el ERP no lo dio)

  /// DEF-21: el tratamiento es la labor de Sanidad que gasta insumo (`consume_insumos` de su tipo); la inspección no.
  /// El nombre solo es el respaldo cuando el ERP no entrega el tipo (ERP anterior, o tipo INACTIVO).
  bool get esTratamiento => consumeInsumos ?? tipo.toUpperCase().contains('TRATAMIENTO');
  bool get abierta => estado == 'PENDIENTE' || estado == 'EN_PROCESO';
  bool get todoElLote => plantas.isEmpty;

  /// true si es una tarea de Sanidad. El dato viene en la tarea o dentro de su tipo.
  static bool esDeSanidad(Map<dynamic, dynamic> j) {
    final tipo = primerValor(j, CamposTarea.tipo);
    final app = j[CamposTarea.appRegistro] ?? (tipo is Map ? tipo[CamposTarea.appRegistro] : null);
    return app?.toString().toUpperCase() == 'SANIDAD';
  }

  static int? _idDeLote(Map<dynamic, dynamic> j) {
    final lote = j[CamposTarea.lote];
    return _entero(j[CamposTarea.loteId] ?? (lote is Map ? lote[CamposTarea.id] : null));
  }

  /// Convierte una tarea, o devuelve null si le falta un dato obligatorio. Una tarea mal
  /// formada no debe tumbar toda la lista.
  static TareaSanidad? intentar(Map<dynamic, dynamic> j, {Map<int, bool> consumeInsumosPorTipo = const {}}) {
    final id = _entero(j[CamposTarea.id]);
    final loteId = _idDeLote(j);
    final tipoCrudo = primerValor(j, CamposTarea.tipo);
    final tipo = _nombre(tipoCrudo);
    final tipoId = _entero(j[CamposTarea.tipoTareaId] ?? (tipoCrudo is Map ? tipoCrudo[CamposTarea.id] : null));
    if (id == null || loteId == null || tipo == null || tipo.isEmpty) {
      debugPrint('Tarea ignorada por datos incompletos (id: ${j[CamposTarea.id]}, lote: $loteId, tipo: $tipo)');
      return null;
    }

    final plantas = <PlantaDeTarea>[];
    final listaPlantas = j[CamposTarea.plantas];
    for (final p in (listaPlantas is List ? listaPlantas : const [])) {
      final plantaId = _entero(p is Map ? (p[CamposTarea.plantaId] ?? p[CamposTarea.id]) : p);
      if (plantaId != null) plantas.add(PlantaDeTarea(plantaId, p is Map ? p[CamposTarea.codigoPlanta]?.toString() : null));
    }
    final unica = _entero(j[CamposTarea.plantaId]);
    if (plantas.isEmpty && unica != null) plantas.add(PlantaDeTarea(unica, j[CamposTarea.codigoPlanta]?.toString()));

    final insumos = <InsumoPlanificado>[];
    final listaInsumos = j[CamposTarea.insumos];
    for (final i in (listaInsumos is List ? listaInsumos : const [])) {
      if (i is! Map) continue;
      final insumoId = _entero(i[CamposTarea.insumoId] ?? i[CamposTarea.id]);
      if (insumoId == null) continue;
      insumos.add(InsumoPlanificado(
        insumoId: insumoId,
        nombre: primerValor(i, CamposTarea.nombreInsumo)?.toString(),
        unidad: i[CamposTarea.unidad]?.toString(),
        cantidad: _decimal(primerValor(i, CamposTarea.cantidadPlanificada)),
      ));
    }

    return TareaSanidad(
      id: id,
      tipo: tipo,
      estado: (j[CamposTarea.estado] ?? 'PENDIENTE').toString().toUpperCase(),
      loteId: loteId,
      lote: _nombre(j[CamposTarea.lote] ?? j[CamposTarea.nombreLote]),
      plantas: plantas,
      insumos: insumos,
      fechaInicio: j[CamposTarea.fechaInicio]?.toString(),
      fechaFin: j[CamposTarea.fechaFin]?.toString(),
      observacion: j[CamposTarea.observacion]?.toString(),
      fotosMinimas: _entero(j[CamposTarea.fotosMinimas] ?? (tipoCrudo is Map ? tipoCrudo[CamposTarea.fotosMinimas] : null)) ?? 0,
      fotosFaltantes: _entero(j[CamposTarea.fotosFaltantes]),
      tipoTareaId: tipoId,
      consumeInsumos: tipoId == null ? null : consumeInsumosPorTipo[tipoId],
    );
  }

  factory TareaSanidad.fromJson(Map<String, dynamic> j) => intentar(j)!;
}

/// Tareas de Sanidad aún por hacer, de la respuesta de GET /mis-tareas (lista directa o en `data`).
/// Las mal formadas se ignoran.
List<TareaSanidad> tareasAbiertasDeSanidad(dynamic respuesta, {Map<int, bool> consumeInsumosPorTipo = const {}}) {
  final datos = respuesta is Map ? respuesta['data'] : respuesta;
  final tareas = <TareaSanidad>[];
  for (final e in (datos is List ? datos : const [])) {
    if (e is! Map || !TareaSanidad.esDeSanidad(e)) continue;
    final t = TareaSanidad.intentar(e, consumeInsumosPorTipo: consumeInsumosPorTipo);
    if (t != null && t.abierta) tareas.add(t);
  }
  return tareas..sort((a, b) => (a.fechaFin ?? a.fechaInicio ?? '').compareTo(b.fechaFin ?? b.fechaInicio ?? ''));
}

/// DEF-21: `consume_insumos` de cada tipo de GET /tipos-tarea (lista directa o en `data`), por su id.
Map<int, bool> consumeInsumosPorTipo(dynamic respuesta) {
  final datos = respuesta is Map ? respuesta['data'] : respuesta;
  return {
    for (final t in (datos is List ? datos : const []))
      if (t is Map && _entero(t[CamposTarea.id]) != null && t[CamposTarea.consumeInsumos] is bool)
        _entero(t[CamposTarea.id])!: t[CamposTarea.consumeInsumos] as bool,
  };
}

/// ¿La labor alcanza a la planta de esta afectación? Mismo lote y, si no es de todo el lote, la planta en su lista.
bool laborCubre(TareaSanidad t, AfectacionEnfermedad a) =>
    t.loteId == a.loteId && (t.todoElLote || t.plantas.any((p) => p.id == a.plantaId));

/// Labor de tratamiento asignada que permite tratar esta afectación (null si no hay ninguna).
TareaSanidad? laborDeTratamientoPara(List<TareaSanidad> labores, AfectacionEnfermedad a) =>
    labores.where((t) => t.esTratamiento && laborCubre(t, a)).firstOrNull;

/// Afectaciones que le tocan a la tarea: las activas de sus plantas (o del lote si la tarea es de todo
/// el lote) y las que ya recibieron un evento de esta tarea, aunque ese evento las haya cerrado.
/// Solo se omite un hallazgo nuevo de esta misma labor que aún no tiene ningún evento: recién se
/// detectó, no hay nada que reinspeccionar todavía. Una afectación detectada antes en esta labor y
/// tratada después sí se reinspecciona.
List<AfectacionEnfermedad> afectacionesDeTarea(TareaSanidad t, List<AfectacionEnfermedad> delLote) {
  final ids = t.plantas.map((p) => p.id).toSet();
  // Ronda final: la tarjeta de Labores le pasa las activas de TODOS los lotes. Sin mirar el lote, una labor de todo
  // el lote contaba las de los demás («16 por tratar» con 3 en su lote). Cada labor cuenta solo su lote y su alcance.
  return delLote
      .where((a) => a.loteId == t.loteId)
      .where((a) => t.todoElLote || ids.contains(a.plantaId))
      .where((a) => !(a.tareaId == t.id && a.estado == 'ABIERTA' && a.eventos.isEmpty))
      .where((a) => a.activa || a.eventoDeTarea(t.id) != null)
      .toList();
}
