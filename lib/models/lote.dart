class Lote {
  final int id;
  final String codigoLote;
  final String nombreLote;
  final String? ubicacion;
  final String estado;
  final double? areaHectareas;
  final int totalPlantas;
  final int plantasEnfermas;
  final int totalRegistros; // registros de enfermedad (no anulados)
  final String? ultimoRegistro; // YYYY-MM-DD

  Lote({
    required this.id,
    required this.codigoLote,
    required this.nombreLote,
    required this.ubicacion,
    required this.estado,
    this.areaHectareas,
    this.totalPlantas = 0,
    this.plantasEnfermas = 0,
    this.totalRegistros = 0,
    this.ultimoRegistro,
  });

  factory Lote.fromJson(Map<String, dynamic> json) => Lote(
        id: json['id'],
        codigoLote: json['codigoLote'],
        nombreLote: json['nombreLote'],
        ubicacion: json['ubicacion'],
        estado: json['estado'],
        areaHectareas: json['areaHectareas'] == null ? null : double.tryParse(json['areaHectareas'].toString()),
        totalPlantas: (json['totalPlantas'] as num?)?.toInt() ?? 0,
        plantasEnfermas: (json['plantasEnfermas'] as num?)?.toInt() ?? 0,
        totalRegistros: (json['totalRegistros'] as num?)?.toInt() ?? 0,
        ultimoRegistro: json['ultimoRegistro'] as String?,
      );
}
