/// Dirección de los servidores. Por defecto es la del EMULADOR de Android
/// (10.0.2.2 = el localhost de tu PC). En un teléfono REAL ejecuta con la IP
/// de tu PC en la red Wi-Fi (ver con `ipconfig`):
///
///   flutter run --dart-define=API_HOST=192.168.1.50
///
/// Puertos: 3000 = backend fitosanitario, 3001 = servicio de login.
class ApiConfig {
  ApiConfig._();

  static const String host = String.fromEnvironment('API_HOST', defaultValue: '10.0.2.2');
  static const String sanidadBase = 'http://$host:3000/api/v1';
  static const String loginBase = 'http://$host:3001';
}
