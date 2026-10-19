/// Última lectura de un sensor de un lote (temperatura, humedad, etc.).
class CondicionAmbiental {
  CondicionAmbiental({
    required this.sensorId,
    required this.tipo,
    required this.unidad,
    required this.umbralMin,
    required this.umbralMax,
    required this.ultimoValor,
    required this.fechaLectura,
  });

  final int sensorId;
  final String tipo; // TEMPERATURA, HUMEDAD, PH, LUMINOSIDAD…
  final String unidad;
  final double? umbralMin;
  final double? umbralMax;
  final double? ultimoValor;
  final String? fechaLectura; // ISO-8601

  static double? _n(dynamic v) => v == null ? null : double.tryParse(v.toString());

  factory CondicionAmbiental.fromJson(Map<String, dynamic> j) => CondicionAmbiental(
        sensorId: (j['sensorId'] as num).toInt(),
        tipo: (j['tipo'] ?? '').toString().toUpperCase(),
        unidad: (j['unidad'] ?? '').toString(),
        umbralMin: _n(j['umbralMin']),
        umbralMax: _n(j['umbralMax']),
        ultimoValor: _n(j['ultimoValor']),
        fechaLectura: j['fechaLectura'] as String?,
      );
}
