/// Identidad del asistente fitosanitario en la app. Es el único lugar de la app con su nombre; en el backend el
/// nombre está en `reglas/ajustes/identidad.json` (si se cambia, cambiar los dos).
class AsistenteConfig {
  AsistenteConfig._();

  /// Por *Annona muricata*, la guanábana.
  static const String nombre = 'Anona';

  /// Subtítulo de la pantalla de chat.
  static const String rol = 'Tu asistente experta en guanábana';

  /// Saludo del globo de la bienvenida.
  static const String saludo = '¡Hola! Soy $nombre. ¿En qué te ayudo?';

  /// Imagen de la mascota (WebP con transparencia). Ver docs/COMO_CAMBIAR_MASCOTA.md.
  static const String imagen = 'assets/anona/anona_cuerpo.webp';

  /// Cara de Anona para el avatar pequeño (cabecera y respuestas).
  static const String avatar = 'assets/anona/anona_avatar.webp';
}
