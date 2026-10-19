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

/// "17 oct 2026" a partir de un DateTime.
String fechaCortaDt(DateTime f) => '${f.day} ${_mesesCortos[f.month - 1]} ${f.year}';

/// Edad aproximada desde una fecha: "1 año 9 meses", "5 meses", "12 días".
String edadDesde(String? iso) {
  final f = parseFecha(iso);
  if (f == null) return '';
  final hoy = DateTime.now();
  var meses = (hoy.year - f.year) * 12 + hoy.month - f.month;
  if (hoy.day < f.day) meses--;
  if (meses < 1) {
    final d = hoy.difference(f).inDays;
    return d <= 0 ? 'recién sembrada' : '$d ${d == 1 ? 'día' : 'días'}';
  }
  final a = meses ~/ 12;
  final m = meses % 12;
  final partes = <String>[
    if (a > 0) '$a ${a == 1 ? 'año' : 'años'}',
    if (m > 0) '$m ${m == 1 ? 'mes' : 'meses'}',
  ];
  return partes.join(' ');
}

/// Días enteros desde la fecha hasta hoy (0 si es hoy o futura).
int diasDesde(String? iso) {
  final f = parseFecha(iso);
  if (f == null) return 0;
  final hoy = DateTime.now();
  final d = DateTime(hoy.year, hoy.month, hoy.day).difference(f).inDays;
  return d < 0 ? 0 : d;
}
