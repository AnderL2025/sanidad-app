/// Lote del ERP (GET /agronomia/lotes) con los conteos de Sanidad ya unidos.
class Lote {
  final int id;
  final String codigoLote;
  final String nombreLote;
  final String? ubicacion;
  final String estado;
  final double? areaHectareas;
  final int totalPlantas;
  final int plantasEnfermas; // estado_planta = ENFERMA (lo fija el ERP)
  final int totalRegistros; // enfermedades (no anuladas)
  final String? ultimoRegistro; // YYYY-MM-DD
  final int totalPlagas;
  final String? ultimaPlaga;
  final int afectacionesActivas; // abiertas o en seguimiento
  final String? fechaInicioRegistro; // YYYY-MM-DD: desde cuándo el sistema lleva el historial del lote (null si no llega)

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
    this.totalPlagas = 0,
    this.ultimaPlaga,
    this.afectacionesActivas = 0,
    this.fechaInicioRegistro,
  });

  /// Acepta los nombres del ERP (snake_case) y los de la versión anterior (camelCase).
  factory Lote.fromJson(Map<String, dynamic> j) {
    final codigo = (j['codigo_lote'] ?? j['codigoLote'] ?? 'L${j['id']}').toString();
    return Lote(
      id: (j['id'] as num).toInt(),
      codigoLote: codigo,
      nombreLote: (j['nombre_lote'] ?? j['nombreLote'] ?? j['nombre'] ?? codigo).toString(),
      ubicacion: (j['ubicacion'] as String?),
      estado: (j['estado'] ?? 'ACTIVO').toString(),
      areaHectareas: (j['area_hectareas'] ?? j['areaHectareas']) == null ? null : double.tryParse((j['area_hectareas'] ?? j['areaHectareas']).toString()),
      totalPlantas: (j['totalPlantas'] as num?)?.toInt() ?? 0,
      plantasEnfermas: (j['plantasEnfermas'] as num?)?.toInt() ?? 0,
      totalRegistros: (j['totalRegistros'] as num?)?.toInt() ?? 0,
      ultimoRegistro: j['ultimoRegistro'] as String?,
      totalPlagas: (j['totalPlagas'] as num?)?.toInt() ?? 0,
      ultimaPlaga: j['ultimaPlaga'] as String?,
      afectacionesActivas: (j['afectacionesActivas'] as num?)?.toInt() ?? 0,
      fechaInicioRegistro: (j['fecha_inicio_registro'] ?? j['fechaInicioRegistro'])?.toString(),
    );
  }
}
