/// Formato de fechas en español sin depender de paquetes extra.
/// Entrada: "YYYY-MM-DD" (o ISO-8601 completo).
const _mesesCortos = ['ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sep', 'oct', 'nov', 'dic'];
const _mesesLargos = [
  'Enero', 'Febrero', 'Marzo', 'Abril', 'Mayo', 'Junio',
  'Julio', 'Agosto', 'Septiembre', 'Octubre', 'Noviembre', 'Diciembre',
];

DateTime? parseFecha(String? iso) {
  if (iso == null || iso.length < 10) return null;
  final y = int.tryParse(iso.substring(0, 4));
  final m = int.tryParse(iso.substring(5, 7));
  final d = int.tryParse(iso.substring(8, 10));
  if (y == null || m == null || d == null || m < 1 || m > 12) return null;
  return DateTime(y, m, d);
}

/// "17 oct 2026"
String fechaCorta(String? iso) {
  final f = parseFecha(iso);
  if (f == null) return iso ?? '—';
  return '${f.day} ${_mesesCortos[f.month - 1]} ${f.year}';
}

/// "Octubre 2026"
String mesAnio(String? iso) {
  final f = parseFecha(iso);
  if (f == null) return 'Sin fecha';
  return '${_mesesLargos[f.month - 1]} ${f.year}';
}

String mesCorto(String? iso) {
  final f = parseFecha(iso);
  return f == null ? '' : _mesesCortos[f.month - 1].toUpperCase();
}

String diaDe(String? iso) => parseFecha(iso)?.day.toString().padLeft(2, '0') ?? '--';

String anioDe(String? iso) => parseFecha(iso)?.year.toString() ?? '';

/// "hoy", "ayer", "hace 5 días", "hace 3 meses"…
String haceCuanto(String? iso) {
  final f = parseFecha(iso);
  if (f == null) return '';
  final hoy = DateTime.now();
  final dias = DateTime(hoy.year, hoy.month, hoy.day).difference(f).inDays;
  if (dias <= 0) return 'hoy';
  if (dias == 1) return 'ayer';
  if (dias < 30) return 'hace $dias días';
  if (dias < 365) {
    final m = dias ~/ 30;
    return m == 1 ? 'hace 1 mes' : 'hace $m meses';
  }
  final a = dias ~/ 365;
  return a == 1 ? 'hace 1 año' : 'hace $a años';
}
