import 'fecha.dart';

/// Días entre dos fechas YYYY-MM-DD (b - a).
int diasEntre(String? a, String? b) {
  final x = parseFecha(a);
  final y = parseFecha(b);
  if (x == null || y == null) return 0;
  return y.difference(x).inDays;
}

/// Una afectación sigue "activa" mientras no se haya controlado ni descartado.
bool estadoActivo(String? estado) => estado == 'ABIERTA' || estado == 'EN_SEGUIMIENTO';
