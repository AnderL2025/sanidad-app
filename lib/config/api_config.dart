/// Dirección de los servidores. Por defecto es la del EMULADOR de Android
/// (10.0.2.2 = el localhost de tu PC). En un teléfono REAL ejecuta con la IP
/// de tu PC en la red Wi-Fi (ver con `ipconfig`):
///
///   flutter run --dart-define=API_HOST=192.168.1.50
///
/// Puertos: 3001 = login (Freddy), 3006 = ERP agronómico (García), 3007 = backend de Sanidad.
class ApiConfig {
  ApiConfig._();

  static const String host = String.fromEnvironment('API_HOST', defaultValue: '10.0.2.2');
  static const String sanidadBase = 'http://$host:3007/api/v1';
  static const String loginBase = 'http://$host:3001';
  static const String erpBase = 'http://$host:3006/agronomia';

  /// TEMPORAL: mientras el ERP no esté disponible, lotes y plantas se leen del backend de Sanidad
  /// (mismas tablas, solo lectura). Cuando el ERP corra en el puerto 3006 pon `defaultValue: false`
  /// o ejecuta con `--dart-define=LOTES_DE_SANIDAD=false`.
  static const bool lotesDeSanidad = bool.fromEnvironment('LOTES_DE_SANIDAD', defaultValue: true);
}
