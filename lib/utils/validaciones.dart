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

/// Caracteres que backend-login cuenta como «especiales» (`recuperar.dto.ts`). Un guion o un guion bajo NO cuentan.
const String especialesDeClave = r'! @ # $ % ^ & * ( ) , . ? " : { } | < >';
final RegExp _especial = RegExp(r'[!@#$%^&*(),.?":{}|<>]');

/// CLAVE-01: las cuatro reglas que exige el login, para mostrarlas mientras se escribe (las mismas expresiones).
List<({String texto, bool cumple})> reglasDeClave(String c) => [
      (texto: 'Mínimo 8 caracteres', cumple: c.length >= 8),
      (texto: 'Al menos un número', cumple: c.contains(RegExp(r'\d'))),
      (texto: 'Al menos una mayúscula', cumple: c.contains(RegExp(r'[A-Z]'))),
      (texto: 'Al menos un carácter especial', cumple: c.contains(_especial)),
    ];

/// Las mismas reglas que exige el login para una contraseña nueva. Null si es válida.
String? validarClaveNueva(String? v) {
  final c = v ?? '';
  if (c.length < 8) return 'Mínimo 8 caracteres';
  if (!c.contains(RegExp(r'\d'))) return 'Debe tener al menos un número';
  if (!c.contains(RegExp(r'[A-Z]'))) return 'Debe tener al menos una mayúscula';
  if (!c.contains(_especial)) return 'Debe tener al menos un carácter especial';
  return null;
}

/// Un correo con forma de correo (algo@algo.algo). El servidor vuelve a comprobarlo.
bool esCorreoValido(String c) => RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s.]+$').hasMatch(c.trim());
