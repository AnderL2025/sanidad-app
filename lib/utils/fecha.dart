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

/// Número con coma decimal y sin ceros sobrantes: 2.5 → "2,5", 3.0 → "3".
String formatoNumero(double n) {
  var t = n.toStringAsFixed(3);
  t = t.replaceFirst(RegExp(r'\.?0+$'), '');
  return t.replaceAll('.', ',');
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

/// "7 nov 2026, 18:30".
String fechaHoraCorta(DateTime f) => '${fechaCortaDt(f)}, ${f.hour.toString().padLeft(2, '0')}:${f.minute.toString().padLeft(2, '0')}';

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

/// Cuánto duró un tramo, en palabras: «12 días», «1 mes 3 días», «1 año 2 meses».
/// Se usa en la línea de vida de la planta para contar los periodos sanos.
///
/// Cuenta días de calendario (la hora no importa). Hasta 30 días se dicen en días; desde ahí, en meses de
/// calendario y los días que sobran; desde un año, en años y meses (los días ya no aportan).
String duracionEntre(DateTime desde, DateTime hasta) {
  final a = DateTime.utc(desde.year, desde.month, desde.day);
  final b = DateTime.utc(hasta.year, hasta.month, hasta.day);
  final dias = b.difference(a).inDays;
  if (dias <= 0) return 'el mismo día';
  String enDias(int n) => '$n ${n == 1 ? 'día' : 'días'}';
  if (dias <= 30) return enDias(dias);
  var meses = (b.year - a.year) * 12 + b.month - a.month;
  if (b.day < a.day) meses--;
  // Días que sobran después de sumar los meses enteros (el día se ajusta al último del mes si no existe).
  final y = a.year + (a.month - 1 + meses) ~/ 12;
  final mes = (a.month - 1 + meses) % 12 + 1;
  final ultimoDia = DateTime.utc(y, mes + 1, 0).day;
  final resto = b.difference(DateTime.utc(y, mes, a.day > ultimoDia ? ultimoDia : a.day)).inDays;
  final anios = meses ~/ 12;
  final m = meses % 12;
  final partes = <String>[
    if (anios > 0) '$anios ${anios == 1 ? 'año' : 'años'}',
    if (m > 0) '$m ${m == 1 ? 'mes' : 'meses'}',
    if (anios == 0 && resto > 0) enDias(resto),
  ];
  return partes.isEmpty ? enDias(dias) : partes.join(' ');
}

/// Desde cuándo sigue algo, en palabras: «desde hoy», «desde ayer», «desde hace 3 días».
/// Acabado: antes decía «desde hace el mismo día» cuando la afectación se abrió hoy.
String desdeHace(DateTime desde, DateTime hoy) {
  final a = DateTime.utc(desde.year, desde.month, desde.day);
  final b = DateTime.utc(hoy.year, hoy.month, hoy.day);
  final dias = b.difference(a).inDays;
  if (dias <= 0) return 'desde hoy';
  if (dias == 1) return 'desde ayer';
  return 'desde hace ${duracionEntre(desde, hoy)}';
}

/// Días enteros desde la fecha hasta hoy (0 si es hoy o futura).
int diasDesde(String? iso) {
  final f = parseFecha(iso);
  if (f == null) return 0;
  final hoy = DateTime.now();
  final d = DateTime(hoy.year, hoy.month, hoy.day).difference(f).inDays;
  return d < 0 ? 0 : d;
}

/// "Hoy" en Ecuador (UTC-5), aunque el reloj del dispositivo o emulador esté en UTC.
DateTime hoyEcuador() {
  final e = DateTime.now().toUtc().subtract(const Duration(hours: 5));
  return DateTime(e.year, e.month, e.day);
}

/// Fecha (YYYY-MM-DD) de un instante ISO-8601 según la hora de Ecuador (UTC-5, sin horario de verano).
/// Si ya viene como fecha sin hora se devuelve igual. Así un registro de las 10 p. m. no "salta" al día siguiente.
String? fechaEcuador(String? iso) {
  if (iso == null || iso.isEmpty) return null;
  if (iso.length <= 10 || !iso.contains('T')) return iso.length >= 10 ? iso.substring(0, 10) : iso;
  final d = DateTime.tryParse(iso);
  if (d == null) return iso.substring(0, 10);
  final e = d.toUtc().subtract(const Duration(hours: 5));
  return '${e.year.toString().padLeft(4, '0')}-${e.month.toString().padLeft(2, '0')}-${e.day.toString().padLeft(2, '0')}';
}

/// Instante (UTC, ISO-8601) para enviar al servidor a partir del día elegido (hora de Ecuador).
/// Hoy → la hora actual; otro día → mediodía de Ecuador.
String instanteParaServidor(DateTime diaEcuador) {
  final ahora = DateTime.now().toUtc();
  final e = ahora.subtract(const Duration(hours: 5));
  final esHoy = e.year == diaEcuador.year && e.month == diaEcuador.month && e.day == diaEcuador.day;
  final utc = esHoy ? ahora : DateTime.utc(diaEcuador.year, diaEcuador.month, diaEcuador.day, 17);
  return utc.toIso8601String();
}

/// Como [fechaEcuador], para valores que pueden venir nulos o numéricos (resúmenes del servidor).
String? fechaCortaIso(dynamic v) => v == null ? null : fechaEcuador(v.toString());
