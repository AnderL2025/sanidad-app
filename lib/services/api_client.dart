import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import '../config/api_config.dart';
import 'almacenamiento_local.dart';
import 'auth_service.dart';

/// Cliente HTTP con la sesión del usuario. Se usa para dos servidores:
///  - `ApiClient()`      → backend de Sanidad (puerto 3007).
///  - `ApiClient.erp()`  → ERP agronómico (puerto 3006): lotes, plantas, tareas, insumos.
/// Ambos reciben el mismo `Authorization: Bearer`; si responden 401 se renueva la sesión una vez.
class ApiClient {
  ApiClient() : baseUrl = ApiConfig.sanidadBase, _prefijoCache = '';
  ApiClient.erp() : baseUrl = ApiConfig.erpBase, _prefijoCache = 'erp:';

  final String baseUrl;
  final String _prefijoCache;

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

  /// Envía la petición; ante un 401 renueva la sesión (refresh token) y la repite una sola vez.
  Future<http.Response> _enviar(Future<http.Response> Function(Map<String, String> h) peticion, {bool conContentType = false}) async {
    var res = await peticion(await _headers(conContentType: conContentType)).timeout(_timeout);
    if (res.statusCode == 401) {
      if (await AuthService.instance.refrescar()) {
        res = await peticion(await _headers(conContentType: conContentType)).timeout(_timeout);
      } else if (AuthService.instance.ultimaRenovacionRechazada) {
        // El servidor rechazó el refresh token: la sesión caducó de verdad.
        await AuthService.instance.cerrarSesionYVolverALogin();
      }
    }
    return res;
  }

  /// GET con caché local: si va bien, guarda la respuesta; si no hay red,
  /// devuelve la última respuesta guardada (si existe).
  Future<dynamic> get(String path, {bool usarCache = true}) async {
    final clave = '$_prefijoCache$path';
    try {
      final res = await _enviar((h) => http.get(Uri.parse('$baseUrl$path'), headers: h));
      final decoded = _handle(res);
      if (usarCache) await AlmacenamientoLocal.instance.guardarCache(clave, res.body);
      return decoded;
    } catch (e) {
      if (usarCache && esErrorDeRed(e)) {
        final guardado = await AlmacenamientoLocal.instance.leerCache(clave);
        if (guardado != null && guardado.isNotEmpty) return jsonDecode(guardado);
      }
      rethrow;
    }
  }

  Future<dynamic> post(String path, Map<String, dynamic> body) async {
    final res = await _enviar((h) => http.post(Uri.parse('$baseUrl$path'), headers: h, body: jsonEncode(body)), conContentType: true);
    return _handle(res);
  }

  Future<dynamic> patch(String path, Map<String, dynamic> body) async {
    final res = await _enviar((h) => http.patch(Uri.parse('$baseUrl$path'), headers: h, body: jsonEncode(body)), conContentType: true);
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
