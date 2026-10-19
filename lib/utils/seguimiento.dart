import 'fecha.dart';

/// Cada cuántos días se sugiere volver a inspeccionar una planta con una detección.
/// Corresponde al monitoreo semanal de las buenas prácticas preventivas; el técnico
/// responsable puede ajustarlo cambiando solo este valor.
const int kDiasReinspeccion = 7;

enum EstadoReinspeccion { vencida, hoy, alDia }

class Reinspeccion {
  Reinspeccion({required this.ultima, required this.diasDesdeUltima, required this.proxima, required this.diasRestantes, required this.estado});

  final String ultima; // fecha de la última detección (YYYY-MM-DD)
  final int diasDesdeUltima;
  final DateTime proxima; // fecha sugerida de reinspección
  final int diasRestantes; // negativo si ya venció
  final EstadoReinspeccion estado;

  /// "Vencida hace 3 días", "Toca hoy", "En 2 días".
  String get texto {
    switch (estado) {
      case EstadoReinspeccion.vencida:
        final d = -diasRestantes;
        return 'Vencida hace $d ${d == 1 ? 'día' : 'días'}';
      case EstadoReinspeccion.hoy:
        return 'Toca hoy';
      case EstadoReinspeccion.alDia:
        return diasRestantes == 1 ? 'Mañana' : 'En $diasRestantes días';
    }
  }
}

/// Reinspección sugerida a partir de la fecha de la última detección. Null si no hay fecha.
Reinspeccion? calcularReinspeccion(String? ultimaFecha) {
  final f = parseFecha(ultimaFecha);
  if (f == null) return null;
  final hoy = DateTime.now();
  final hoyDia = DateTime(hoy.year, hoy.month, hoy.day);
  final proxima = DateTime(f.year, f.month, f.day + kDiasReinspeccion);
  final restantes = proxima.difference(hoyDia).inDays;
  return Reinspeccion(
    ultima: ultimaFecha!,
    diasDesdeUltima: diasDesde(ultimaFecha),
    proxima: proxima,
    diasRestantes: restantes,
    estado: restantes < 0 ? EstadoReinspeccion.vencida : (restantes == 0 ? EstadoReinspeccion.hoy : EstadoReinspeccion.alDia),
  );
}

/// Días entre dos fechas YYYY-MM-DD (b - a).
int diasEntre(String? a, String? b) {
  final x = parseFecha(a);
  final y = parseFecha(b);
  if (x == null || y == null) return 0;
  return y.difference(x).inDays;
}
