import 'tipo_afectacion.dart';

/// Afectación registrada en una planta. Sirve para enfermedades y plagas: en las plagas el
/// servidor envía `plagaId`/`plaga`, que aquí se leen como [enfermedadId]/[enfermedad]
/// (código y nombre de la ficha del catálogo).
class AfectacionEnfermedad {
  final TipoAfectacion tipo;
  final int tareaId;
  final int registroId;
  final int loteId;
  final int? plantaId;
  final String? codigoPlanta;
  final String? enfermedadId;
  final String? enfermedad;
  final String? fechaDeteccion;
  final String? observacion;
  final String estadoRegistro;
  final String? codigoLote;
  final String? nombreLote;
  final String? nombreCientifico;
  final String? nivelImportancia;
  final String? registradoPor;

  AfectacionEnfermedad({
    this.tipo = TipoAfectacion.enfermedad,
    required this.tareaId,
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
  });

  factory AfectacionEnfermedad.fromJson(Map<String, dynamic> json) => AfectacionEnfermedad(
        // El servidor no envía el tipo: las plagas se reconocen por su campo plagaId.
        tipo: json['tipo'] != null
            ? TipoAfectacion.deClave(json['tipo'].toString())
            : (json['plagaId'] != null ? TipoAfectacion.plaga : TipoAfectacion.enfermedad),
        tareaId: json['tareaId'],
        registroId: json['registroId'],
        loteId: json['loteId'],
        plantaId: json['plantaId'],
        codigoPlanta: json['codigoPlanta'],
        enfermedadId: json['enfermedadId'] ?? json['plagaId'],
        enfermedad: json['enfermedad'] ?? json['plaga'],
        fechaDeteccion: json['fechaDeteccion'],
        observacion: json['observacion'],
        estadoRegistro: json['estadoRegistro'] ?? 'REGISTRADO',
        codigoLote: json['codigoLote'],
        nombreLote: json['nombreLote'],
        nombreCientifico: json['nombreCientifico'],
        nivelImportancia: json['nivelImportancia'],
        registradoPor: json['registradoPor'],
      );

  Map<String, dynamic> toJson() => {
        'tipo': tipo.clave,
        'tareaId': tareaId,
        'registroId': registroId,
        'loteId': loteId,
        'plantaId': plantaId,
        'codigoPlanta': codigoPlanta,
        'enfermedadId': enfermedadId,
        'enfermedad': enfermedad,
        'fechaDeteccion': fechaDeteccion,
        'observacion': observacion,
        'estadoRegistro': estadoRegistro,
        'codigoLote': codigoLote,
        'nombreLote': nombreLote,
        'nombreCientifico': nombreCientifico,
        'nivelImportancia': nivelImportancia,
        'registradoPor': registradoPor,
      };
}
