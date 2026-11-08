class UsuarioSesion {
  UsuarioSesion({
    required this.id,
    this.cedula = '',
    this.correo = '',
    this.permisos = const [],
    required this.nombres,
    required this.apellidos,
    required this.rol,
    this.carrera,
  });

  final int id;
  final String cedula; // el login nuevo ya no la entrega
  final String correo;
  final List<String> permisos; // p. ej. FITO_REGISTRAR, FITO_CONSULTAR
  final String nombres;
  final String apellidos;
  final String rol; // 'ADMINISTRADOR' | 'DOCENTE' | 'ESTUDIANTE'
  final String? carrera; // ej. 'AGROPECUARIA', null para docente/admin

  String get nombreCompleto => '$nombres $apellidos';

  /// Inicial del primer nombre y del primer apellido, para el avatar.
  String get iniciales {
    String primera(String t) => t.trim().isEmpty ? '' : t.trim()[0].toUpperCase();
    return '${primera(nombres)}${primera(apellidos)}';
  }

  String get rolLegible {
    if (rol.isEmpty) return '';
    return '${rol[0]}${rol.substring(1).toLowerCase()}';
  }

  bool get esAdministrador => rol == 'ADMINISTRADOR';
  bool get esDocente => rol == 'DOCENTE';
  bool get esEstudiante => rol == 'ESTUDIANTE';

  /// Según las reglas del módulo Sanidad: solo docente/admin editan el catálogo fitosanitario.
  bool get puedeEditarCatalogo => esAdministrador || esDocente;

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
      id: (json['id'] as num).toInt(),
      cedula: json['cedula']?.toString() ?? '',
      correo: json['correo']?.toString() ?? '',
      permisos: (json['permisos'] as List<dynamic>? ?? const []).map((e) => e.toString()).toList(),
      nombres: json['nombres']?.toString() ?? '',
      apellidos: json['apellidos']?.toString() ?? '',
      rol: _normalizarRol(json['rol']),
      carrera: json['carrera']?.toString(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'cedula': cedula,
        'correo': correo,
        'permisos': permisos,
        'nombres': nombres,
        'apellidos': apellidos,
        'rol': rol,
        'carrera': carrera,
      };
}