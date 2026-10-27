/// Ficha del catálogo para elegir al registrar (enfermedad o plaga).
class Enfermedad {
  final String id; // código de la ficha (ej. ANTRACNOSIS)
  final int catalogoId; // id de fito_catalogo: es lo que recibe el servidor
  final String nombreComun;
  final String nombreCientifico;
  final String nivelImportancia;

  Enfermedad({
    required this.id,
    this.catalogoId = 0,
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
