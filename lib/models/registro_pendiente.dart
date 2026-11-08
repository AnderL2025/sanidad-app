import 'tipo_afectacion.dart';

/// Qué hay que enviar. La detección usa sus columnas propias; las demás llevan sus datos en `carga`.
enum OperacionCola {
  deteccion('DETECCION', 'Detección'),
  tratamiento('TRATAMIENTO', 'Tratamiento'),
  seguimiento('SEGUIMIENTO', 'Reinspección'),
  gastoInsumo('GASTO_INSUMO', 'Gasto de insumo'),
  finalizarTarea('FINALIZAR_TAREA', 'Finalizar labor');

  const OperacionCola(this.clave, this.etiqueta);
  final String clave;
  final String etiqueta;

  static OperacionCola deClave(String? c) => OperacionCola.values.firstWhere((o) => o.clave == c, orElse: () => OperacionCola.deteccion);
}

class EstadoCola {
  EstadoCola._();
  static const pendiente = 'pendiente';
  static const enviando = 'enviando';
  static const error = 'error';
}

/// Evento guardado en el dispositivo mientras no hay conexión con el servidor.
class RegistroPendiente {
  RegistroPendiente({
    required this.localId,
    required this.usuarioId,
    required this.loteId,
    required this.plantaId,
    required this.enfermedadId,
    required this.enfermedadNombre,
    required this.codigoLote,
    required this.codigoPlanta,
    required this.fechaDeteccion,
    required this.observacion,
    required this.creadoEn,
    this.severidad = 'MODERADA',
    this.catalogoId = 0,
    this.tareaId,
    this.error,
    this.tipo = TipoAfectacion.enfermedad,
    this.operacion = OperacionCola.deteccion,
    this.carga,
    this.estado = EstadoCola.pendiente,
    this.intentos = 0,
    this.dependeDe,
  });

  final String localId; // uuid: se envía como id_cliente para que reintentar no duplique el registro
  final int usuarioId; // dueño del registro: solo él lo ve y lo sincroniza
  final int loteId;
  final int plantaId;
  final String enfermedadId;
  final String enfermedadNombre;
  final String codigoLote;
  final String codigoPlanta;
  final String fechaDeteccion; // instante ISO-8601 (UTC) en que se detectó en campo
  final String observacion;
  final String creadoEn; // ISO-8601
  final String severidad; // LEVE | MODERADA | SEVERA
  final int catalogoId; // id de la ficha en fito_catalogo
  final int? tareaId; // tarea de inspección del ERP; null = hallazgo fuera de una tarea
  final String? error; // motivo si el servidor lo rechazó (queda para revisión)
  final TipoAfectacion tipo; // enfermedad o plaga (enfermedadId/enfermedadNombre llevan la ficha elegida)
  final OperacionCola operacion;
  final Map<String, dynamic>? carga; // datos de tratamiento, seguimiento, gasto o finalizar
  final String estado; // pendiente | enviando | error
  final int intentos;
  final String? dependeDe; // id local del evento que debe enviarse antes

  bool get conError => estado == EstadoCola.error;
  bool get esDeteccion => operacion == OperacionCola.deteccion;

  factory RegistroPendiente.fromJson(Map<String, dynamic> j) => RegistroPendiente(
        localId: j['localId'] as String,
        usuarioId: (j['usuarioId'] as num).toInt(),
        loteId: (j['loteId'] as num).toInt(),
        plantaId: (j['plantaId'] as num).toInt(),
        enfermedadId: j['enfermedadId'] as String,
        enfermedadNombre: j['enfermedadNombre']?.toString() ?? '',
        codigoLote: j['codigoLote']?.toString() ?? '',
        codigoPlanta: j['codigoPlanta']?.toString() ?? '',
        fechaDeteccion: j['fechaDeteccion'] as String,
        observacion: j['observacion']?.toString() ?? '',
        creadoEn: j['creadoEn']?.toString() ?? '',
        severidad: j['severidad']?.toString() ?? 'MODERADA',
        catalogoId: (j['catalogoId'] as num?)?.toInt() ?? 0,
        tareaId: (j['tareaId'] as num?)?.toInt(),
        error: j['error']?.toString(),
        tipo: TipoAfectacion.deClave(j['tipo']?.toString()),
      );

  Map<String, dynamic> toJson() => {
        'localId': localId,
        'usuarioId': usuarioId,
        'loteId': loteId,
        'plantaId': plantaId,
        'enfermedadId': enfermedadId,
        'enfermedadNombre': enfermedadNombre,
        'codigoLote': codigoLote,
        'codigoPlanta': codigoPlanta,
        'fechaDeteccion': fechaDeteccion,
        'observacion': observacion,
        'creadoEn': creadoEn,
        'severidad': severidad,
        'catalogoId': catalogoId,
        'tareaId': tareaId,
        'error': error,
        'tipo': tipo.clave,
      };
}
