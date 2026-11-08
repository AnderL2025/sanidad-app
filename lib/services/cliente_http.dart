import 'package:http/http.dart' as http;

/// Un solo cliente HTTP para toda la app: comparte conexiones entre pantallas.
/// Las pruebas asignan [instancia] con uno falso.
class ClienteHttp {
  ClienteHttp._();

  static http.Client? _actual;
  static bool _dePrueba = false;

  static http.Client get instancia => _actual ??= http.Client();
  static set instancia(http.Client cliente) {
    _actual = cliente;
    _dePrueba = true;
  }

  /// Tras un corte se descartan las conexiones abiertas: una conexión vieja por el túnel USB
  /// puede quedar colgada hasta el tiempo de espera en vez de fallar enseguida.
  static void reiniciarConexiones() {
    if (_dePrueba) return; // el cliente falso de las pruebas no se reemplaza
    _actual?.close();
    _actual = null;
  }

  /// Se llama al salir de la app. Si algo vuelve a pedirlo, se crea uno nuevo.
  static void cerrar() {
    _actual?.close();
    _actual = null;
    _dePrueba = false;
  }
}
