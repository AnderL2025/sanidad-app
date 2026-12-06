import 'package:flutter/foundation.dart' show debugPrint;

/// MSG-01 (pruebas en teléfono del 06/12/2026): los mensajes de error estaban escritos para el desarrollador
/// («El servidor de login no responde (http://192.168.1.16:3001)… la IP correcta de tu PC»). Aquí se traduce cualquier
/// falla a lenguaje corriente: qué pasó y qué puede hacer la persona, sin direcciones, puertos, códigos ni nombres
/// internos. El detalle técnico no se pierde: va al registro del teléfono (`adb logcat -s flutter`, líneas
/// «[sanidad] …»), también en el APK release.

const String msgSinConexion = 'No se pudo conectar con el servidor. Revisa tu conexión e inténtalo de nuevo.';
const String msgDemasiadosIntentos = 'Se intentó demasiadas veces seguidas. Espera un minuto e inténtalo de nuevo.';
const String msgServidorConProblemas = 'El servidor tuvo un problema y no pudo atender el pedido. Inténtalo de nuevo en unos minutos.';
const String msgInesperado = 'Ocurrió un error inesperado. Inténtalo de nuevo.';

/// Mensaje según el código de respuesta, cuando el servidor no manda uno que sirva para el usuario.
String mensajePorCodigo(int? codigo) => switch (codigo) {
      400 || 422 => 'Hay datos que el servidor no aceptó. Revisa el formulario e inténtalo de nuevo.',
      401 => 'Tu sesión expiró o no es válida. Vuelve a iniciar sesión.',
      403 => 'No tienes permiso para hacer esta acción.',
      404 => 'No se encontró lo que buscabas. Puede que ya no exista: actualiza la pantalla.',
      409 => 'Ese registro cambió mientras trabajabas. Actualiza la pantalla e inténtalo de nuevo.',
      413 => 'El archivo es demasiado grande para enviarlo.',
      429 => msgDemasiadosIntentos,
      final c? when c >= 500 => msgServidorConProblemas,
      _ => msgInesperado,
    };

// Señales de que un texto es técnico: direcciones, IP, puertos, códigos HTTP, nombres de campos o de archivos,
// excepciones, SQL o los mensajes en inglés por defecto de los frameworks.
final RegExp _tecnico = RegExp(
  // Los números sueltos no cuentan (un stock, un máximo de caracteres): solo un código junto a «error», «código»…
  r'https?://|\b\d{1,3}(\.\d{1,3}){3}\b|:\d{4,5}\b|\blocalhost\b|\b(error|code|status|c[oó]digo)\s*:?\s*\(?[1-5]\d\d\b|'
  r'\([1-5]\d\d\)|\w+\.(dart|ts|js|env)\b|Exception|'
  r'\b[a-z]+_[a-z_]+\b|\b(must|should|cannot|invalid|internal|server|request|not found|unauthorized|forbidden|'
  r'too many|null|undefined|relation|column|constraint|violates|syntax|query|stack|ECONN\w*)\b',
  caseSensitive: false,
);

/// true si el texto tiene detalle técnico que el usuario no debe ver.
bool esMensajeTecnico(String m) => _tecnico.hasMatch(m);

/// Mensaje para el usuario: el del servidor si ya está escrito para él; si no, uno por código (p. ej. el 429 del
/// login llega como «ThrottlerException: Too Many Requests» y se cambia por «Espera un minuto…»).
String mensajeParaUsuario(int? codigo, String? delServidor) {
  final s = delServidor?.trim();
  if (s == null || s.isEmpty || esMensajeTecnico(s)) return mensajePorCodigo(codigo);
  if (codigo != null && codigo >= 500) return msgServidorConProblemas;
  return s;
}

/// Deja el detalle técnico de una falla en el registro del teléfono (no en la pantalla).
void registrarDetalleTecnico(String donde, Object detalle) => debugPrint('[sanidad] $donde: $detalle');
