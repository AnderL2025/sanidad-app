/// Orden "natural": P2 va antes que P10 y L001 antes que L002.
int compararNatural(String a, String b) {
  final re = RegExp(r'(\d+)|(\D+)');
  final pa = re.allMatches(a.toLowerCase()).map((m) => m.group(0)!).toList();
  final pb = re.allMatches(b.toLowerCase()).map((m) => m.group(0)!).toList();
  for (var i = 0; i < pa.length && i < pb.length; i++) {
    final nx = int.tryParse(pa[i]);
    final ny = int.tryParse(pb[i]);
    final c = (nx != null && ny != null) ? nx.compareTo(ny) : pa[i].compareTo(pb[i]);
    if (c != 0) return c;
  }
  return pa.length.compareTo(pb.length);
}

/// Prioridad del nivel de importancia: 0 = Muy alto … 5 = Bajo; sin nivel al final.
int rangoNivel(String? nivel) {
  final k = (nivel ?? '').toLowerCase();
  if (k.isEmpty) return 9;
  if (k.contains('muy')) return 0;
  if (k.contains('medio') && k.contains('alto')) return 2;
  if (k.contains('alto')) return 1;
  if (k.contains('medio') && k.contains('bajo')) return 4;
  if (k.contains('medio')) return 3;
  if (k.contains('bajo')) return 5;
  return 8;
}
