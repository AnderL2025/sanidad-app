import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import '../models/usuario_sesion.dart';
import '../config/api_config.dart';
import 'almacenamiento_local.dart';

class AuthException implements Exception {
  AuthException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Login y sesión contra backend-login-master (puerto 3001).
/// Separado de ApiClient porque vive en otro backend/puerto.
class AuthService {
  AuthService._();
  static final AuthService instance = AuthService._();

  static const String _authBaseUrl = ApiConfig.loginBase;
  static const _storage = FlutterSecureStorage();

  static const _kAccessToken = 'access_token';
  static const _kRefreshToken = 'refresh_token';
  static const _kUsuario = 'usuario_sesion';

  Future<UsuarioSesion> login(String cedula, String password) async {
    final http.Response res;
    try {
      res = await http
          .post(
            Uri.parse('$_authBaseUrl/auth/login'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'ruc': cedula, // el login actual acepta cédula (10) o RUC (13) bajo esta clave
              'password': password,
              'cliente': 'movil',
              'dispositivo': 'App Sanidad Flutter',
            }),
          )
          .timeout(const Duration(seconds: 12));
    } on TimeoutException {
      throw AuthException(
          'El servidor de login no responde ($_authBaseUrl). Revisa que esté encendido y que la app apunte a la IP correcta de tu PC.');
    } on SocketException {
      throw AuthException('No se pudo conectar con el servidor de login ($_authBaseUrl).');
    } on http.ClientException {
      throw AuthException('No se pudo conectar con el servidor de login ($_authBaseUrl).');
    }

    final decoded = res.body.isNotEmpty ? jsonDecode(res.body) : null;

    if (res.statusCode < 200 || res.statusCode >= 300) {
      String mensaje = 'No se pudo iniciar sesión';
      if (decoded is Map && decoded['message'] != null) {
        final m = decoded['message'];
        mensaje = m is List ? m.join('\n') : m.toString();
      }
      throw AuthException(mensaje);
    }

    final accessToken = decoded['access_token'] as String;
    final refreshToken = decoded['refresh_token'] as String?;
    final usuario = UsuarioSesion.fromJson(decoded['usuario'] as Map<String, dynamic>);

    await _storage.write(key: _kAccessToken, value: accessToken);
    if (refreshToken != null) {
      await _storage.write(key: _kRefreshToken, value: refreshToken);
    }
    await _storage.write(key: _kUsuario, value: jsonEncode(usuario.toJson()));

    return usuario;
  }

  Future<void> logout() async {
    await _storage.delete(key: _kAccessToken);
    await _storage.delete(key: _kRefreshToken);
    await _storage.delete(key: _kUsuario);
    await AlmacenamientoLocal.instance.limpiarCache(); // la cola de pendientes se conserva
  }

  Future<String?> obtenerToken() => _storage.read(key: _kAccessToken);

  Future<UsuarioSesion?> obtenerUsuarioActual() async {
    final raw = await _storage.read(key: _kUsuario);
    if (raw == null) return null;
    return UsuarioSesion.fromJson(jsonDecode(raw) as Map<String, dynamic>);
  }

  Future<bool> haySesionActiva() async => (await obtenerToken()) != null;
}