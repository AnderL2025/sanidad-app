class AfectacionEnfermedad {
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

  AfectacionEnfermedad({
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
  });

  factory AfectacionEnfermedad.fromJson(Map<String, dynamic> json) => AfectacionEnfermedad(
        tareaId: json['tareaId'],
        registroId: json['registroId'],
        loteId: json['loteId'],
        plantaId: json['plantaId'],
        codigoPlanta: json['codigoPlanta'],
        enfermedadId: json['enfermedadId'],
        enfermedad: json['enfermedad'],
        fechaDeteccion: json['fechaDeteccion'],
        observacion: json['observacion'],
        estadoRegistro: json['estadoRegistro'],
      );
}