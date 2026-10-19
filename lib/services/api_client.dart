import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import '../config/api_config.dart';
import 'almacenamiento_local.dart';
import 'auth_service.dart';

/// 10.0.2.2 apunta al localhost de tu PC desde el emulador Android.
/// En un dispositivo físico, usa la IP de tu máquina en la red local.
class ApiClient {
  static const String baseUrl = ApiConfig.sanidadBase;

  Future<Map<String, String>> _headers({bool conContentType = false}) async {
    final token = await AuthService.instance.obtenerToken();
    return {
      if (conContentType) 'Content-Type': 'application/json',
      if (token != null) 'Authorization': 'Bearer $token',
    };
  }

  static const Duration _timeout = Duration(seconds: 15);

  /// true si el error significa "no hay conexión con el servidor".
  static bool esErrorDeRed(Object e) =>
      e is SocketException || e is http.ClientException || e is TimeoutException;

  /// GET con caché local: si va bien, guarda la respuesta; si no hay red,
  /// devuelve la última respuesta guardada (si existe).
  Future<dynamic> get(String path, {bool usarCache = true}) async {
    try {
      final res = await http
          .get(Uri.parse('$baseUrl$path'), headers: await _headers())
          .timeout(_timeout);
      final decoded = _handle(res);
      if (usarCache) await AlmacenamientoLocal.instance.guardarCache(path, res.body);
      return decoded;
    } catch (e) {
      if (usarCache && esErrorDeRed(e)) {
        final guardado = await AlmacenamientoLocal.instance.leerCache(path);
        if (guardado != null && guardado.isNotEmpty) return jsonDecode(guardado);
      }
      rethrow;
    }
  }

  Future<dynamic> post(String path, Map<String, dynamic> body) async {
    final res = await http
        .post(
          Uri.parse('$baseUrl$path'),
          headers: await _headers(conContentType: true),
          body: jsonEncode(body),
        )
        .timeout(_timeout);
    return _handle(res);
  }

  Future<dynamic> patch(String path, Map<String, dynamic> body) async {
    final res = await http
        .patch(
          Uri.parse('$baseUrl$path'),
          headers: await _headers(conContentType: true),
          body: jsonEncode(body),
        )
        .timeout(_timeout);
    return _handle(res);
  }

  dynamic _handle(http.Response res) {
    final decoded = res.body.isNotEmpty ? jsonDecode(res.body) : null;
    if (res.statusCode >= 200 && res.statusCode < 300) return decoded;

    String mensaje = 'Error del servidor (${res.statusCode})';
    if (decoded is Map && decoded['message'] != null) {
      final m = decoded['message'];
      mensaje = m is List ? m.join('\n') : m.toString();
    }
    if (res.statusCode == 401) {
      mensaje = 'Tu sesión expiró o no es válida. Vuelve a iniciar sesión.';
    }
    throw ApiException(mensaje, statusCode: res.statusCode);
  }
}

class ApiException implements Exception {
  ApiException(this.message, {this.statusCode});
  final String message;
  final int? statusCode;
  @override
  String toString() => message;
}