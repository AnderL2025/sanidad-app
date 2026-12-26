/// Días de reinspección por severidad (tabla `reinspeccion_dias`, solo lectura). Los fija el docente fuera de la app;
/// aquí solo se leen. Si una severidad no está en la tabla, no hay plazo: la app no inventa uno.
class PlazosReinspeccion {
  const PlazosReinspeccion(this.diasPorSeveridad);

  final Map<String, int> diasPorSeveridad; // SEVERA | MODERADA | LEVE → días

  /// Días que corresponden a [severidad] (null si no hay plazo para ella).
  int? dias(String? severidad) => severidad == null ? null : diasPorSeveridad[severidad.trim().toUpperCase()];

  /// Lista `[{severidad, dias}]` (directa o en `data`). null si no trae ninguna fila válida.
  static PlazosReinspeccion? deRespuesta(dynamic r) {
    final filas = r is List ? r : (r is Map ? r['data'] : null);
    final m = <String, int>{
      for (final f in (filas is List ? filas : const []))
        if (f is Map && f['severidad'] != null && int.tryParse('${f['dias']}') != null)
          f['severidad'].toString().trim().toUpperCase(): int.parse('${f['dias']}'),
    };
    return m.isEmpty ? null : PlazosReinspeccion(m);
  }
}
