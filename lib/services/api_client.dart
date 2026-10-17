import 'dart:convert';
import 'package:http/http.dart' as http;
import 'auth_service.dart';

/// 10.0.2.2 apunta al localhost de tu PC desde el emulador Android.
/// En un dispositivo físico, usa la IP de tu máquina en la red local.
class ApiClient {
  static const String baseUrl = 'http://10.0.2.2:3000/api/v1';

  Future<Map<String, String>> _headers({bool conContentType = false}) async {
    final token = await AuthService.instance.obtenerToken();
    return {
      if (conContentType) 'Content-Type': 'application/json',
      if (token != null) 'Authorization': 'Bearer $token',
    };
  }

  Future<dynamic> get(String path) async {
    final res = await http.get(Uri.parse('$baseUrl$path'), headers: await _headers());
    return _handle(res);
  }

  Future<dynamic> post(String path, Map<String, dynamic> body) async {
    final res = await http.post(
      Uri.parse('$baseUrl$path'),
      headers: await _headers(conContentType: true),
      body: jsonEncode(body),
    );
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