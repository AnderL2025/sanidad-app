import 'tipo_afectacion.dart';

/// Registro de afectación (enfermedad o plaga) guardado en el dispositivo
/// mientras no hay conexión con el servidor.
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
    this.error,
    this.tipo = TipoAfectacion.enfermedad,
  });

  final String localId; // identificador local (no existe en el servidor)
  final int usuarioId; // dueño del registro: solo él lo ve y lo sincroniza
  final int loteId;
  final int plantaId;
  final String enfermedadId;
  final String enfermedadNombre;
  final String codigoLote;
  final String codigoPlanta;
  final String fechaDeteccion; // YYYY-MM-DD
  final String observacion;
  final String creadoEn; // ISO-8601
  final String? error; // motivo si el servidor lo rechazó (queda para revisión)
  final TipoAfectacion tipo; // enfermedad o plaga (enfermedadId/enfermedadNombre llevan la ficha elegida)

  RegistroPendiente conError(String? mensaje) => RegistroPendiente(
        localId: localId,
        usuarioId: usuarioId,
        loteId: loteId,
        plantaId: plantaId,
        enfermedadId: enfermedadId,
        enfermedadNombre: enfermedadNombre,
        codigoLote: codigoLote,
        codigoPlanta: codigoPlanta,
        fechaDeteccion: fechaDeteccion,
        observacion: observacion,
        creadoEn: creadoEn,
        error: mensaje,
        tipo: tipo,
      );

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
        'error': error,
        'tipo': tipo.clave,
      };
}
