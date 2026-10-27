/// Severidad de una afectación (contrato con el ERP): se fija en la detección y
/// cada seguimiento puede actualizarla.
enum Severidad {
  leve('LEVE', 'Leve'),
  moderada('MODERADA', 'Moderada'),
  severa('SEVERA', 'Severa');

  const Severidad(this.clave, this.etiqueta);
  final String clave;
  final String etiqueta;

  static Severidad? deClave(String? c) {
    for (final s in Severidad.values) {
      if (s.clave == c) return s;
    }
    return null;
  }
}

/// Resultado de una reinspección (seguimiento). CONTROLADA y DESCARTADA cierran la afectación.
enum ResultadoSeguimiento {
  mejoro('MEJORO', 'Mejoró', false),
  sinCambios('SIN_CAMBIOS', 'Sin cambios', false),
  empeoro('EMPEORO', 'Empeoró', false),
  controlada('CONTROLADA', 'Controlada', true),
  descartada('DESCARTADA', 'Descartada (falsa alarma)', true);

  const ResultadoSeguimiento(this.clave, this.etiqueta, this.cierra);
  final String clave;
  final String etiqueta;
  final bool cierra;

  static ResultadoSeguimiento? deClave(String? c) {
    for (final r in ResultadoSeguimiento.values) {
      if (r.clave == c) return r;
    }
    return null;
  }
}

/// Estado de una afectación, calculado por el servidor (vista del contrato).
String etiquetaEstadoAfectacion(String? e) {
  switch (e) {
    case 'ABIERTA':
      return 'Abierta · sin tratar';
    case 'EN_SEGUIMIENTO':
      return 'En seguimiento';
    case 'RESUELTA':
      return 'Resuelta';
    case 'ANULADA':
      return 'Anulada';
    default:
      return e ?? '';
  }
}
