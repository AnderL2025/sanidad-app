class Enfermedad {
  final String id;
  final String nombreComun;
  final String nombreCientifico;
  final String nivelImportancia;

  Enfermedad({
    required this.id,
    required this.nombreComun,
    required this.nombreCientifico,
    required this.nivelImportancia,
  });

  factory Enfermedad.fromJson(Map<String, dynamic> json) => Enfermedad(
        id: json['id'],
        nombreComun: json['nombreComun'],
        nombreCientifico: json['nombreCientifico'],
        nivelImportancia: json['nivelImportancia'],
      );
}