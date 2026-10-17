class Lote {
  final int id;
  final String codigoLote;
  final String nombreLote;
  final String? ubicacion;
  final String estado;

  Lote({
    required this.id,
    required this.codigoLote,
    required this.nombreLote,
    required this.ubicacion,
    required this.estado,
  });

  factory Lote.fromJson(Map<String, dynamic> json) => Lote(
        id: json['id'],
        codigoLote: json['codigoLote'],
        nombreLote: json['nombreLote'],
        ubicacion: json['ubicacion'],
        estado: json['estado'],
      );
}