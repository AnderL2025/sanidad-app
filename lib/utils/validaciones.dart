/// Convierte lo que escribe el usuario en un número; acepta coma o punto decimal ("2,5").
double? leerDecimal(String? texto) => double.tryParse((texto ?? '').trim().replaceAll(',', '.'));

/// Valida una cantidad mayor que cero con [decimales] como máximo. Null si es válida.
String? validarCantidad(String? texto, {int decimales = 2, double maximo = 99999999}) {
  final limpio = (texto ?? '').trim().replaceAll(',', '.');
  if (limpio.isEmpty) return 'Obligatorio';
  final n = double.tryParse(limpio);
  if (n == null || !n.isFinite) return 'Escribe un número';
  if (n <= 0) return 'Debe ser mayor que 0';
  if (n > maximo) return 'Es demasiado grande';
  final punto = limpio.indexOf('.');
  if (punto >= 0 && limpio.length - punto - 1 > decimales) return 'Máximo $decimales decimales';
  return null;
}

/// Las mismas reglas que exige el login para una contraseña nueva. Null si es válida.
String? validarClaveNueva(String? v) {
  final c = v ?? '';
  if (c.length < 8) return 'Mínimo 8 caracteres';
  if (!c.contains(RegExp(r'\d'))) return 'Debe tener al menos un número';
  if (!c.contains(RegExp(r'[A-Z]'))) return 'Debe tener al menos una mayúscula';
  if (!c.contains(RegExp(r'[!@#$%^&*(),.?":{}|<>]'))) return 'Debe tener al menos un carácter especial';
  return null;
}
