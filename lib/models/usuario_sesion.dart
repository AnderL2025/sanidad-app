class UsuarioSesion {
  UsuarioSesion({
    required this.id,
    required this.cedula,
    required this.nombres,
    required this.apellidos,
    required this.rol,
    this.carrera,
  });

  final int id;
  final String cedula;
  final String nombres;
  final String apellidos;
  final String rol; // 'ADMINISTRADOR' | 'DOCENTE' | 'ESTUDIANTE'
  final String? carrera; // ej. 'AGROPECUARIA', null para docente/admin

  String get nombreCompleto => '$nombres $apellidos';

  bool get esAdministrador => rol == 'ADMINISTRADOR';
  bool get esDocente => rol == 'DOCENTE';
  bool get esEstudiante => rol == 'ESTUDIANTE';

  /// Según las reglas del módulo Sanidad: solo docente/admin editan el
  /// catálogo fitosanitario y registran tratamientos.
  bool get puedeEditarCatalogo => esAdministrador || esDocente;
  bool get puedeRegistrarTratamiento => esAdministrador || esDocente;

  factory UsuarioSesion.fromJson(Map<String, dynamic> json) {
    return UsuarioSesion(
      id: json['id'] as int,
      cedula: json['cedula']?.toString() ?? '',
      nombres: json['nombres']?.toString() ?? '',
      apellidos: json['apellidos']?.toString() ?? '',
      rol: json['rol']?.toString() ?? 'ESTUDIANTE',
      carrera: json['carrera']?.toString(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'cedula': cedula,
        'nombres': nombres,
        'apellidos': apellidos,
        'rol': rol,
        'carrera': carrera,
      };
}