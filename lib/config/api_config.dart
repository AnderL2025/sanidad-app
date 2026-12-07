/// Dirección de los servidores. Por defecto es la del EMULADOR de Android
/// (10.0.2.2 = el localhost de tu PC). En un teléfono REAL ejecuta con la IP
/// de tu PC en la red Wi-Fi (ver con `ipconfig`):
///
///   flutter run --dart-define=API_HOST=192.168.1.50
///
/// Puertos: 3001 = login (Freddy), 3006 = ERP agronómico (García), 3010 = backend de Sanidad.
///
/// Para el APK de entrega (servidor de la granja) cada dirección se puede dar completa, también con https y sin puerto
/// si el servidor está detrás de un proxy:
///
///   flutter build apk --release --dart-define=SANIDAD_URL=https://granja.ejemplo/sanidad/api/v1
///     --dart-define=LOGIN_URL=https://granja.ejemplo/login --dart-define=ERP_URL=https://granja.ejemplo/agronomia
///
/// Si no se dan, se arman con API_HOST y los puertos de siempre (igual que antes).
class ApiConfig {
  ApiConfig._();

  static const String host = String.fromEnvironment('API_HOST', defaultValue: '10.0.2.2');

  static const String _sanidadUrl = String.fromEnvironment('SANIDAD_URL');
  static const String _loginUrl = String.fromEnvironment('LOGIN_URL');
  static const String _erpUrl = String.fromEnvironment('ERP_URL');

  static const String sanidadBase = _sanidadUrl != '' ? _sanidadUrl : 'http://$host:3010/api/v1';
  static const String loginBase = _loginUrl != '' ? _loginUrl : 'http://$host:3001';
  static const String erpBase = _erpUrl != '' ? _erpUrl : 'http://$host:3006/agronomia';

  /// TEMPORAL: mientras el ERP no esté disponible, lotes y plantas se leen del backend de Sanidad
  /// (mismas tablas, solo lectura). Cuando el ERP corra en el puerto 3006 pon `defaultValue: false`
  /// o ejecuta con `--dart-define=LOTES_DE_SANIDAD=false`.
  static const bool lotesDeSanidad = bool.fromEnvironment('LOTES_DE_SANIDAD', defaultValue: true);
}
