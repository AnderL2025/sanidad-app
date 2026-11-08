/// Ajustes del módulo que no dependen de un servidor.
class SanidadConfig {
  SanidadConfig._();

  /// Días tras el último tratamiento para sugerir una reinspección (plan del Sprint 3).
  /// Es solo una sugerencia: si hay una labor de reinspección planificada, manda su fecha.
  static const int diasReinspeccionSugeridos = 15;
}
