import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart' show MaterialPageRoute;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import '../models/usuario_sesion.dart';
import '../config/api_config.dart';
import '../main.dart' show navegadorGlobal;
import '../screens/login_screen.dart';
import 'almacenamiento_local.dart';

class AuthException implements Exception {
  AuthException(this.message);
  final String message;
  @override
  String toString() => message;
}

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

  Future<UsuarioSesion> login(String correo, String password) async {
    final http.Response res;
    try {
      res = await http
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

    if (decoded['debe_cambiar_clave'] == true) {
      throw AuthException('Tu cuenta debe cambiar la contraseña. Hazlo en el sistema web y vuelve a entrar.');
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

  static Future<bool>? _renovando;

  /// true si la última renovación fue rechazada por el servidor (sesión caducada),
  /// false si solo falló la red (en ese caso la sesión se conserva).
  bool ultimaRenovacionRechazada = false;

  /// Renueva la sesión con el refresh token (el par anterior deja de servir). false si no se pudo.
  /// Varias peticiones que reciben 401 a la vez comparten una sola renovación.
  Future<bool> refrescar() => _renovando ??= _renovar().whenComplete(() => _renovando = null);

  Future<bool> _renovar() async {
    try {
      final refresh = await _storage.read(key: _kRefreshToken);
      if (refresh == null) {
        ultimaRenovacionRechazada = true;
        return false;
      }
      final res = await http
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