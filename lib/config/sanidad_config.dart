/// Ajustes del módulo que no dependen de un servidor.
class SanidadConfig {
  SanidadConfig._();

  /// Días tras el último tratamiento para sugerir una reinspección (plan del Sprint 3).
  /// Es solo una sugerencia: si hay una labor de reinspección planificada, manda su fecha.
  static const int diasReinspeccionSugeridos = 15;

  /// Lo más atrás que se puede fechar un registro. El servidor acepta hasta 366 días; aquí 365 deja margen por la hora.
  static const int diasAtrasMaximo = 365;
}
