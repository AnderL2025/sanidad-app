class Planta {
  final int id;
  final int loteId;
  final String codigoPlanta;
  final String? fechaSiembra;
  final String estadoPlanta;

  Planta({
    required this.id,
    required this.loteId,
    required this.codigoPlanta,
    required this.fechaSiembra,
    required this.estadoPlanta,
  });

  factory Planta.fromJson(Map<String, dynamic> json) => Planta(
        id: json['id'],
        loteId: json['loteId'],
        codigoPlanta: json['codigoPlanta'],
        fechaSiembra: json['fechaSiembra'],
        estadoPlanta: json['estadoPlanta'],
      );
}