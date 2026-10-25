class Planta {
  final int id;
  final int loteId;
  final String codigoPlanta;
  final String? fechaSiembra;
  final String estadoPlanta;
  final int totalRegistros; // registros de enfermedad (no anulados)
  final String? ultimoRegistro; // YYYY-MM-DD
  final int totalPlagas; // registros de plaga (no anulados)
  final String? ultimaPlaga; // YYYY-MM-DD

  Planta({
    required this.id,
    required this.loteId,
    required this.codigoPlanta,
    required this.fechaSiembra,
    required this.estadoPlanta,
    this.totalRegistros = 0,
    this.ultimoRegistro,
    this.totalPlagas = 0,
    this.ultimaPlaga,
  });

  factory Planta.fromJson(Map<String, dynamic> json) => Planta(
        id: json['id'],
        loteId: json['loteId'],
        codigoPlanta: json['codigoPlanta'],
        fechaSiembra: json['fechaSiembra'],
        estadoPlanta: json['estadoPlanta'],
        totalRegistros: (json['totalRegistros'] as num?)?.toInt() ?? 0,
        ultimoRegistro: json['ultimoRegistro'] as String?,
        totalPlagas: (json['totalPlagas'] as num?)?.toInt() ?? 0,
        ultimaPlaga: json['ultimaPlaga'] as String?,
      );
}
