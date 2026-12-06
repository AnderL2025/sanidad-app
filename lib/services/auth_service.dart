import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:material_ui/material_ui.dart' show MaterialPageRoute;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import '../models/usuario_sesion.dart';
import '../config/api_config.dart';
import '../main.dart' show navegadorGlobal;
import '../screens/cambiar_clave_screen.dart';
import '../screens/login_screen.dart';
import 'almacenamiento_local.dart';
import 'api_client.dart' show decodificar, mensajeDelServidor;
import 'cliente_http.dart';
import '../utils/mensajes_error.dart';

class AuthException implements Exception {
  AuthException(this.message, {this.statusCode, this.delServidor, this.sinConexion = false});
  final String message; // MSG-01: siempre en lenguaje de usuario
  final int? statusCode;
  final String? delServidor; // el texto tal como lo mandó el login (para decidir, no para mostrar)
  final bool sinConexion;
  @override
  String toString() => message;
}

/// CLAVE-01: el enlace de recuperación no sirve (no existe, ya se usó o venció). La pantalla ofrece pedir otro.
class EnlaceRecuperacionNoValido extends AuthException {
  EnlaceRecuperacionNoValido(super.message, {required this.vencido, super.statusCode, super.delServidor});
  final bool vencido;
}

const String msgRecuperarSinConexion = 'Sin conexión: para recuperar la contraseña necesitas internet. Conéctate e inténtalo de nuevo.';
const String msgEnlaceVencido = 'El enlace venció: dura 15 minutos. Pide otro enlace.';
const String msgEnlaceNoValido = 'Ese enlace no es válido o ya se usó. Revisa que lo copiaste completo o pide otro enlace.';

/// Login y sesión contra backend-login (puerto 3001).
/// Separado de ApiClient porque vive en otro backend/puerto.
class AuthService {
  AuthService._();
  static final AuthService instance = AuthService._();

  static const String _authBaseUrl = ApiConfig.loginBase;
  static const _storage = FlutterSecureStorage();

  static const _kAccessToken = 'access_token';
  static const _kRefreshToken = 'refresh_token';
  static const _kUsuario = 'usuario_sesion';
  static const _kDebeCambiarClave = 'debe_cambiar_clave';

  http.Client get httpClient => ClienteHttp.instancia;

  Future<UsuarioSesion> login(String correo, String password) async {
    final http.Response res;
    try {
      res = await httpClient
          .post(
            Uri.parse('$_authBaseUrl/auth/login'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'correo': correo,
              'password': password,
              'cliente': 'movil',
              'dispositivo': 'App Sanidad Flutter',
            }),
          )
          .timeout(const Duration(seconds: 12));
    } on TimeoutException catch (e) {
      throw _sinConexion('login', e);
    } on SocketException catch (e) {
      throw _sinConexion('login', e);
    } on http.ClientException catch (e) {
      throw _sinConexion('login', e);
    }

    final decoded = decodificar(res.body);

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw _rechazo('login', res.statusCode, decoded);
    }
    if (decoded is! Map || decoded['access_token'] is! String) {
      registrarDetalleTecnico('login', 'respuesta sin access_token: ${res.body.length} bytes');
      throw AuthException('No se pudo iniciar sesión. Intenta de nuevo en unos minutos.');
    }

    final usuario = UsuarioSesion.fromJson(Map<String, dynamic>.from(decoded['usuario'] as Map));
    final refreshToken = decoded['refresh_token'] as String?;
    await _storage.write(key: _kAccessToken, value: decoded['access_token'] as String);
    if (refreshToken != null) {
      await _storage.write(key: _kRefreshToken, value: refreshToken);
    }
    await _storage.write(key: _kUsuario, value: jsonEncode(usuario.toJson()));
    await _storage.write(key: _kDebeCambiarClave, value: decoded['debe_cambiar_clave'] == true ? '1' : null);

    return usuario;
  }

  /// true mientras la cuenta tenga una contraseña temporal: el ERP responde 403 hasta cambiarla.
  Future<bool> debeCambiarClave() async => (await _storage.read(key: _kDebeCambiarClave)) == '1';

  /// DEF-20: ¿es el 403 del ERP por la contraseña temporal? (`sesion.guard.ts`: «Debes cambiar tu contraseña temporal
  /// antes de usar el sistema»; `permisos.guard.ts`: «…antes de continuar»). Otros 403 (tarea ajena, sin permiso) no.
  static bool esClaveTemporal(int? codigo, String? mensaje) {
    if (codigo != 403 || mensaje == null) return false;
    final m = mensaje.toLowerCase();
    return m.contains('cambiar') && m.contains('contraseña');
  }

  static bool _llevandoACambiarClave = false;

  /// DEF-20: el ERP no deja usar nada hasta cambiar la contraseña temporal (p. ej. un administrador la restableció
  /// después de que el usuario entró). Se marca el cambio pendiente y se lleva a esa pantalla una sola vez, aunque
  /// lleguen varios 403 a la vez.
  Future<void> irACambiarClave() async {
    await _storage.write(key: _kDebeCambiarClave, value: '1');
    final nav = navegadorGlobal.currentState;
    if (nav == null || _llevandoACambiarClave) return;
    _llevandoACambiarClave = true;
    try {
      await nav.pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const CambiarClaveScreen()), (_) => false);
    } finally {
      _llevandoACambiarClave = false;
    }
  }

  /// Primer ingreso: pide el código de verificación al correo. Devuelve el correo si se envió,
  /// o null si la cuenta ya está verificada y no hace falta código.
  Future<String?> enviarCodigoVerificacion() async {
    final d = await _postConSesion('/auth/verificacion/enviar', const {});
    return d is Map && d['verificado'] != true ? d['correo']?.toString() ?? 'tu correo' : null;
  }

  /// POST /auth/cambiar-clave. [codigo] solo en el primer ingreso con el correo sin verificar.
  Future<void> cambiarClave(String claveActual, String nuevaClave, {String? codigo}) async {
    await _postConSesion('/auth/cambiar-clave', {
      'claveActual': claveActual,
      'nuevaClave': nuevaClave,
      if (codigo != null && codigo.isNotEmpty) 'codigo': codigo,
    });
    await _storage.delete(key: _kDebeCambiarClave);
  }

  Future<dynamic> _postConSesion(String ruta, Map<String, dynamic> cuerpo) async {
    final token = await obtenerToken();
    final http.Response res;
    try {
      res = await httpClient
          .post(
            Uri.parse('$_authBaseUrl$ruta'),
            headers: {'Content-Type': 'application/json', if (token != null) 'Authorization': 'Bearer $token'},
            body: jsonEncode(cuerpo),
          )
          .timeout(const Duration(seconds: 12));
    } on TimeoutException catch (e) {
      throw _sinConexion(ruta, e);
    } on SocketException catch (e) {
      throw _sinConexion(ruta, e);
    } on http.ClientException catch (e) {
      throw _sinConexion(ruta, e);
    }
    final d = decodificar(res.body);
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw _rechazo(ruta, res.statusCode, d);
    }
    return d;
  }

  /// MSG-01: sin dirección del servidor ni IP en la pantalla; el detalle queda en el registro del teléfono.
  AuthException _sinConexion(String donde, Object e) {
    registrarDetalleTecnico('$donde ($_authBaseUrl)', e);
    return AuthException(msgSinConexion, sinConexion: true);
  }

  AuthException _rechazo(String donde, int codigo, dynamic cuerpo) {
    final delServidor = mensajeDelServidor(cuerpo);
    registrarDetalleTecnico('$donde → $codigo', delServidor ?? '(sin mensaje)');
    return AuthException(mensajeParaUsuario(codigo, delServidor), statusCode: codigo, delServidor: delServidor);
  }

  // ───────────── CLAVE-01: recuperar la contraseña (sin sesión; backend-login, auth.controller.ts) ─────────────

  /// POST /auth/recuperar {correo}. El login responde lo mismo exista o no el correo: se devuelve ese texto tal cual.
  Future<String> solicitarRecuperacion(String correo) async {
    final d = await _sinSesion('/auth/recuperar', () => httpClient.post(
          Uri.parse('$_authBaseUrl/auth/recuperar'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'correo': correo.trim()}),
        ));
    final m = d is Map ? d['message']?.toString() : null;
    return m != null && m.isNotEmpty && !esMensajeTecnico(m) ? m : 'Si el correo está registrado, recibirás un enlace de recuperación en unos minutos.';
  }

  /// GET /auth/verificar-token/:token. Se comprueba antes de pedir la contraseña nueva.
  Future<void> verificarEnlaceRecuperacion(String token) =>
      _sinSesion('/auth/verificar-token', () => httpClient.get(Uri.parse('$_authBaseUrl/auth/verificar-token/${Uri.encodeComponent(token)}')));

  /// POST /auth/reset-password {token, newPassword}. El login cierra las demás sesiones de esa cuenta.
  Future<void> restablecerClave(String token, String nuevaClave) => _sinSesion('/auth/reset-password', () => httpClient.post(
        Uri.parse('$_authBaseUrl/auth/reset-password'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'token': token, 'newPassword': nuevaClave}),
      ));

  /// Petición sin sesión con los mensajes de la recuperación: sin red lo dice claro (no hay modo sin conexión) y los
  /// 400 del enlace («Token inválido», «El enlace ha expirado») se traducen a lenguaje corriente.
  Future<dynamic> _sinSesion(String ruta, Future<http.Response> Function() peticion) async {
    final http.Response res;
    try {
      res = await peticion().timeout(const Duration(seconds: 12));
    } on TimeoutException catch (e) {
      throw _sinRedRecuperar(ruta, e);
    } on SocketException catch (e) {
      throw _sinRedRecuperar(ruta, e);
    } on http.ClientException catch (e) {
      throw _sinRedRecuperar(ruta, e);
    }
    final d = decodificar(res.body);
    if (res.statusCode >= 200 && res.statusCode < 300) return d;
    final e = _rechazo(ruta, res.statusCode, d);
    final s = (e.delServidor ?? '').toLowerCase();
    if (res.statusCode == 400 && s.contains('expirado')) {
      throw EnlaceRecuperacionNoValido(msgEnlaceVencido, vencido: true, statusCode: 400, delServidor: e.delServidor);
    }
    if (res.statusCode == 400 && s.contains('token')) {
      throw EnlaceRecuperacionNoValido(msgEnlaceNoValido, vencido: false, statusCode: 400, delServidor: e.delServidor);
    }
    throw e;
  }

  AuthException _sinRedRecuperar(String ruta, Object e) {
    registrarDetalleTecnico('$ruta ($_authBaseUrl)', e);
    return AuthException(msgRecuperarSinConexion, sinConexion: true);
  }

  static Future<bool>? _renovando;

  /// true si la última renovación fue rechazada por el servidor (sesión caducada),
  /// false si solo falló la red (en ese caso la sesión se conserva).
  bool ultimaRenovacionRechazada = false;

  /// Renueva la sesión con el refresh token (el par anterior deja de servir). false si no se pudo.
  /// Varias peticiones que reciben 401 a la vez comparten una sola renovación.
  Future<bool> refrescar() => _renovando ??= _renovar().whenComplete(() => _renovando = null);

  Future<bool> _renovar() async {
    ultimaRenovacionRechazada = false;
    try {
      final refresh = await _storage.read(key: _kRefreshToken);
      if (refresh == null) {
        ultimaRenovacionRechazada = true;
        return false;
      }
      final res = await httpClient
          .post(
            Uri.parse('$_authBaseUrl/auth/refresh'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'refresh_token': refresh}),
          )
          .timeout(const Duration(seconds: 12));
      ultimaRenovacionRechazada = false;
      if (res.statusCode < 200 || res.statusCode >= 300) {
        ultimaRenovacionRechazada = res.statusCode == 400 || res.statusCode == 401 || res.statusCode == 403;
        return false;
      }
      final d = jsonDecode(res.body) as Map<String, dynamic>;
      final acceso = d['access_token'] as String?;
      if (acceso == null) return false;
      await _storage.write(key: _kAccessToken, value: acceso);
      final nuevo = d['refresh_token'] as String?;
      if (nuevo != null) await _storage.write(key: _kRefreshToken, value: nuevo);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> logout() async {
    await _storage.delete(key: _kAccessToken);
    await _storage.delete(key: _kRefreshToken);
    await _storage.delete(key: _kUsuario);
    await _storage.delete(key: _kDebeCambiarClave);
    await AlmacenamientoLocal.instance.limpiarCache(); // la cola de pendientes se conserva
  }

  /// Cierra la sesión y vuelve al login (borra tokens y caché; la cola de pendientes se conserva).
  Future<void> cerrarSesionYVolverALogin() async {
    await logout();
    navegadorGlobal.currentState?.pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (_) => false,
    );
  }

  Future<String?> obtenerToken() => _storage.read(key: _kAccessToken);

  Future<UsuarioSesion?> obtenerUsuarioActual() async {
    final raw = await _storage.read(key: _kUsuario);
    if (raw == null) return null;
    return UsuarioSesion.fromJson(jsonDecode(raw) as Map<String, dynamic>);
  }

  Future<bool> haySesionActiva() async => (await obtenerToken()) != null;
}