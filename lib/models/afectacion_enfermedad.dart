import '../utils/fecha.dart';
import 'tipo_afectacion.dart';

/// Un hecho de la línea de tiempo de una afectación (tratamiento o seguimiento).
class EventoAfectacion {
  final int id;
  final String tipoEvento; // TRATAMIENTO | SEGUIMIENTO
  final int? tareaId; // tarea del ERP en que se hizo
  final int? insumoId;
  final String? fecha; // YYYY-MM-DD (hora de Ecuador)
  final String? severidad;
  final String? resultado;
  final String? insumo;
  final double? dosis;
  final String? dosisUnidad;
  final String? observacion;
  final String estado; // REGISTRADO | VALIDADO | ANULADO

  EventoAfectacion({
    required this.id,
    required this.tipoEvento,
    required this.fecha,
    this.tareaId,
    this.insumoId,
    this.severidad,
    this.resultado,
    this.insumo,
    this.dosis,
    this.dosisUnidad,
    this.observacion,
    this.estado = 'REGISTRADO',
  });

  factory EventoAfectacion.fromJson(Map<String, dynamic> j) => EventoAfectacion(
        id: (j['id'] as num).toInt(),
        tipoEvento: j['tipo_evento'].toString(),
        tareaId: (j['tarea_id'] as num?)?.toInt(),
        insumoId: (j['insumo_id'] as num?)?.toInt(),
        fecha: fechaEcuador(j['fecha']?.toString()),
        severidad: j['severidad'] as String?,
        resultado: j['resultado'] as String?,
        insumo: j['insumo'] as String?,
        dosis: (j['dosis'] as num?)?.toDouble(),
        dosisUnidad: j['dosis_unidad'] as String?,
        observacion: j['observacion'] as String?,
        estado: (j['estado'] ?? 'REGISTRADO').toString(),
      );

  bool get esTratamiento => tipoEvento == 'TRATAMIENTO';

  Map<String, dynamic> toJson() => {
        'id': id,
        'tipo_evento': tipoEvento,
        'tarea_id': tareaId,
        'insumo_id': insumoId,
        'fecha': fecha,
        'severidad': severidad,
        'resultado': resultado,
        'insumo': insumo,
        'dosis': dosis,
        'dosis_unidad': dosisUnidad,
        'observacion': observacion,
        'estado': estado,
      };
}

/// Afectación (enfermedad o plaga) detectada en una planta, con su estado y su línea de tiempo.
/// Viene de GET /fitosanitario/afectaciones; el estado lo calcula el servidor.
class AfectacionEnfermedad {
  final TipoAfectacion tipo;
  final int registroId; // id de la afectación (la DETECCION)
  final int? tareaId;
  final int loteId;
  final int? plantaId;
  final String? codigoPlanta;
  final String? enfermedadId; // código de la ficha
  final String? enfermedad; // nombre de la ficha
  final String? fechaDeteccion; // YYYY-MM-DD (hora de Ecuador)
  final String? observacion;
  final String estadoRegistro; // REGISTRADO | VALIDADO
  final String? codigoLote;
  final String? nombreLote;
  final String? nombreCientifico;
  final String? nivelImportancia;
  final String? registradoPor;
  final String? severidad; // actual (la última informada)
  final String? severidadInicial;
  final String estado; // ABIERTA | EN_SEGUIMIENTO | RESUELTA
  final int tratamientos;
  final String? ultimoResultado;
  final String? fechaUltimoEvento;
  final String? fechaResolucion; // de la vista: cuándo quedó RESUELTA (null si sigue activa o no llegó el dato)
  final List<EventoAfectacion> eventos; // del más antiguo al más reciente
  final String? idLocal; // id en la cola si la detección aún no llega al servidor

  AfectacionEnfermedad({
    this.tipo = TipoAfectacion.enfermedad,
    this.tareaId,
    required this.registroId,
    required this.loteId,
    required this.plantaId,
    required this.codigoPlanta,
    required this.enfermedadId,
    required this.enfermedad,
    required this.fechaDeteccion,
    required this.observacion,
    required this.estadoRegistro,
    this.codigoLote,
    this.nombreLote,
    this.nombreCientifico,
    this.nivelImportancia,
    this.registradoPor,
    this.severidad,
    this.severidadInicial,
    this.estado = 'ABIERTA',
    this.tratamientos = 0,
    this.ultimoResultado,
    this.fechaUltimoEvento,
    this.fechaResolucion,
    this.eventos = const [],
    this.idLocal,
  });

  bool get activa => estado == 'ABIERTA' || estado == 'EN_SEGUIMIENTO';

  /// DEF-23: activa y sin ningún tratamiento vigente. Solo admite tratarla o cerrarla como falsa alarma (DESCARTADA);
  /// el servidor rechaza cualquier otro seguimiento. También cubre las que quedaron EN_SEGUIMIENTO sin tratar antes
  /// de la corrección.
  bool get porTratar => activa && tratamientos == 0 && !eventos.any((e) => e.esTratamiento && e.estado != 'ANULADO');

  /// Último evento no anulado registrado en la tarea [tareaId] (de ese [tipo], si se indica).
  EventoAfectacion? eventoDeTarea(int tareaId, {String? tipo}) =>
      eventos.reversed.where((e) => e.tareaId == tareaId && e.estado != 'ANULADO' && (tipo == null || e.tipoEvento == tipo)).firstOrNull;

  factory AfectacionEnfermedad.fromJson(Map<String, dynamic> j) => AfectacionEnfermedad(
        tipo: TipoAfectacion.deClave(j['tipo']?.toString()),
        registroId: (j['id'] as num).toInt(),
        tareaId: (j['tarea_id'] as num?)?.toInt(),
        loteId: (j['lote_id'] as num).toInt(),
        plantaId: (j['planta_id'] as num?)?.toInt(),
        codigoPlanta: j['codigo_planta'] as String?,
        enfermedadId: j['codigo'] as String?,
        enfermedad: j['nombre'] as String?,
        fechaDeteccion: fechaEcuador(j['fecha_deteccion']?.toString()),
        observacion: j['observacion'] as String?,
        estadoRegistro: (j['estado_registro'] ?? 'REGISTRADO').toString(),
        codigoLote: j['codigo_lote'] as String?,
        nombreLote: j['nombre_lote'] as String?,
        nombreCientifico: j['nombre_cientifico'] as String?,
        nivelImportancia: j['nivel_importancia'] as String?,
        registradoPor: (j['registrado_por_nombre'] as String?)?.trim(),
        severidad: j['severidad'] as String?,
        severidadInicial: j['severidad_inicial'] as String?,
        estado: (j['estado'] ?? 'ABIERTA').toString(),
        tratamientos: (j['tratamientos'] as num?)?.toInt() ?? 0,
        ultimoResultado: j['ultimo_resultado'] as String?,
        fechaUltimoEvento: fechaEcuador(j['fecha_ultimo_evento']?.toString()),
        fechaResolucion: fechaEcuador(j['fecha_resolucion']?.toString()),
        eventos: (j['eventos'] as List<dynamic>? ?? const [])
            .map((e) => EventoAfectacion.fromJson(e as Map<String, dynamic>))
            .toList(),
      );

  /// Formato de la copia local (mismo esquema que el del servidor, con las fechas ya convertidas).
  Map<String, dynamic> toJson() => {
        'tipo': tipo.clave,
        'id': registroId,
        'tarea_id': tareaId,
        'lote_id': loteId,
        'planta_id': plantaId,
        'codigo_planta': codigoPlanta,
        'codigo': enfermedadId,
        'nombre': enfermedad,
        'fecha_deteccion': fechaDeteccion,
        'observacion': observacion,
        'estado_registro': estadoRegistro,
        'codigo_lote': codigoLote,
        'nombre_lote': nombreLote,
        'nombre_cientifico': nombreCientifico,
        'nivel_importancia': nivelImportancia,
        'registrado_por_nombre': registradoPor,
        'severidad': severidad,
        'severidad_inicial': severidadInicial,
        'estado': estado,
        'tratamientos': tratamientos,
        'ultimo_resultado': ultimoResultado,
        'fecha_ultimo_evento': fechaUltimoEvento,
        'fecha_resolucion': fechaResolucion,
        'eventos': eventos.map((e) => e.toJson()).toList(),
      };
}
