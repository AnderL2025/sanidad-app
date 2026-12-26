/// Ajustes del módulo que no dependen de un servidor.
class SanidadConfig {
  SanidadConfig._();

  // Los días de reinspección ya no están aquí: salen de la tabla reinspeccion_dias (PlazosReinspeccion).

  /// Lo más atrás que se puede fechar un registro. El servidor acepta hasta 366 días; aquí 365 deja margen por la hora.
  static const int diasAtrasMaximo = 365;
}
