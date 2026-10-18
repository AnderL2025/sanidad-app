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

  /// El login puede enviar el rol como texto ("Docente", "DOCENTE") o como objeto
  /// ({id, nombre}); aquí se deja siempre en MAYÚSCULAS y con el nombre oficial.
  static String _normalizarRol(dynamic v) {
    var s = v is Map ? (v['nombre'] ?? v['nombre_rol'] ?? v['name'] ?? '').toString() : (v?.toString() ?? '');
    s = s.trim().toUpperCase();
    if (s.startsWith('ADMIN')) return 'ADMINISTRADOR';
    if (s.startsWith('DOCENTE')) return 'DOCENTE';
    if (s.startsWith('ESTUDIANTE')) return 'ESTUDIANTE';
    return s.isEmpty ? 'ESTUDIANTE' : s;
  }

  factory UsuarioSesion.fromJson(Map<String, dynamic> json) {
    return UsuarioSesion(
      id: json['id'] as int,
      cedula: json['cedula']?.toString() ?? '',
      nombres: json['nombres']?.toString() ?? '',
      apellidos: json['apellidos']?.toString() ?? '',
      rol: _normalizarRol(json['rol']),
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