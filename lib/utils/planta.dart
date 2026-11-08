final _filaColumna = RegExp(r'F(\d+)C(\d+)$', caseSensitive: false);

(int, int)? _filaYColumna(String? codigo) {
  final m = codigo == null ? null : _filaColumna.firstMatch(codigo);
  return m == null ? null : (int.parse(m.group(1)!), int.parse(m.group(2)!));
}

/// Para el detalle de una planta: "T001-L1-F03C04" → "Fila 3 · Columna 4".
/// Si el código no sigue ese patrón se muestra tal cual.
String etiquetaPlanta(String? codigo) {
  final fc = _filaYColumna(codigo);
  if (fc == null) return (codigo == null || codigo.isEmpty) ? '—' : codigo;
  return 'Fila ${fc.$1} · Columna ${fc.$2}';
}

/// Para listas y chips: "T001-L1-F03C04" → "F3 · C4".
String etiquetaPlantaCorta(String? codigo) {
  final fc = _filaYColumna(codigo);
  if (fc == null) return (codigo == null || codigo.isEmpty) ? '—' : codigo;
  return 'F${fc.$1} · C${fc.$2}';
}

/// Línea de ayuda sobre las listas de plantas.
const ayudaFilaColumna = 'F = fila, C = columna';
