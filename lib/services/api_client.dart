import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart' show MediaType;
import '../config/api_config.dart';
import '../utils/mensajes_error.dart';
import 'almacenamiento_local.dart';
import 'auth_service.dart';
import 'cambios.dart';
import 'carga_local_primero.dart';
import 'cliente_http.dart';

/// Texto de un error del servidor: `message` puede ser texto o lista (Sanidad, ERP y login).
String? mensajeDelServidor(dynamic cuerpo) {
  if (cuerpo is! Map) return null;
  final m = cuerpo['message'];
  if (m == null) return null;
  return m is List ? m.join('\n') : m.toString();
}

/// Decodifica una respuesta; lo que no sea JSON (p. ej. una página de error) se trata como vacío.
dynamic decodificar(String cuerpo) {
  if (cuerpo.isEmpty) return null;
  try {
    return jsonDecode(cuerpo);
  } on FormatException {
    return null;
  }
}

/// Mensaje para mostrar al usuario a partir de cualquier error. MSG-01: nunca el texto técnico de la excepción.
String textoError(Object? e) {
  if (e is ApiException || e is AuthException) return e.toString();
  if (e != null && ApiClient.esErrorDeRed(e)) return msgSinConexion;
  if (e != null) registrarDetalleTecnico('error inesperado', e);
  return msgInesperado;
}

/// Mensaje al fallar una consulta: sin red, lo que falta es tener esa información guardada.
String textoErrorConsulta(Object? e) => e != null && ApiClient.esErrorDeRed(e)
    ? 'No hay conexión y esta información aún no está guardada en el teléfono. Se descargará cuando vuelva la red.'
    : textoError(e);

/// Cliente HTTP con la sesión del usuario. Se usa para dos servidores:
///  - `ApiClient()`      → backend de Sanidad (puerto 3010).
///  - `ApiClient.erp()`  → ERP agronómico (puerto 3006): lotes, plantas, tareas, insumos.
/// Ambos reciben el mismo `Authorization: Bearer`; si responden 401 se renueva la sesión una vez.
class ApiClient {
  ApiClient({http.Client? cliente})
      : baseUrl = ApiConfig.sanidadBase,
        _prefijoCache = '',
        _inyectado = cliente;
  ApiClient.erp({http.Client? cliente})
      : baseUrl = ApiConfig.erpBase,
        _prefijoCache = 'erp:',
        _inyectado = cliente;

  final String baseUrl;
  final String _prefijoCache;
  final http.Client? _inyectado;
  http.Client get _http => _inyectado ?? ClienteHttp.instancia;

  Future<Map<String, String>> _headers({bool conContentType = false}) async {
    final token = await AuthService.instance.obtenerToken();
    return {
      if (conContentType) 'Content-Type': 'application/json',
      if (token != null) 'Authorization': 'Bearer $token',
    };
  }

  /// Las lecturas fallan rápido para pasar a lo guardado; los envíos esperan más.
  static const Duration esperaLectura = Duration(seconds: 5);
  static const Duration esperaEnvio = Duration(seconds: 15);

  bool get _esSanidad => _prefijoCache.isEmpty;

  /// Deja en el registro del teléfono cada petición fallida, con su causa técnica (MSG-01: también en release, para
  /// consultarla con `adb logcat`); en modo debug, además, las lentas.
  void _registrar(String metodo, String path, Stopwatch reloj, Object resultado) {
    final ms = reloj.elapsedMilliseconds;
    final fallo = resultado is! int || resultado >= 400;
    if (!fallo && (!kDebugMode || ms < 1500)) return;
    debugPrint('[red] $metodo $baseUrl$path → $resultado en $ms ms');
  }

  /// Cualquier respuesta prueba que el servidor está; un error de red, que no.
  void _anotarConexion(bool hay) {
    if (!_esSanidad) return;
    if (!hay) ClienteHttp.reiniciarConexiones();
    if (sanidadSinConexion.value != !hay) sanidadSinConexion.value = !hay;
  }

  /// true si el error significa "no hay conexión con el servidor".
  static bool esErrorDeRed(Object e) =>
      e is SocketException || e is http.ClientException || e is TimeoutException;

  /// true si conviene guardar y reintentar: sin red, o el servidor o el ERP no disponibles.
  static bool esReintentable(Object e) =>
      esErrorDeRed(e) || (e is ApiException && const {502, 503, 504}.contains(e.statusCode));

  /// Envía la petición; ante un 401 renueva la sesión (refresh token) y la repite una sola vez.
  Future<http.Response> _enviar(String metodo, String path, Future<http.Response> Function(Map<String, String> h) peticion,
      {bool conContentType = false, Duration espera = esperaEnvio}) async {
    if (enLecturaSoloLocal) throw const SinCopiaLocal(); // LENT-01: el paso local de una carga nunca usa la red
    final reloj = Stopwatch()..start();
    http.Response res;
    try {
      res = await peticion(await _headers(conContentType: conContentType)).timeout(espera);
    } catch (e) {
      _registrar(metodo, path, reloj, e);
      if (esErrorDeRed(e)) _anotarConexion(false);
      rethrow;
    }
    _registrar(metodo, path, reloj, res.statusCode);
    _anotarConexion(true);
    if (res.statusCode == 401) {
      if (await AuthService.instance.refrescar()) {
        res = await peticion(await _headers(conContentType: conContentType)).timeout(espera);
      } else if (AuthService.instance.ultimaRenovacionRechazada) {
        // El servidor rechazó el refresh token: la sesión caducó de verdad.
        await AuthService.instance.cerrarSesionYVolverALogin();
      } else {
        // El token venció y no hay red para renovarlo: la sesión se conserva y se reintenta luego.
        throw http.ClientException('No se pudo renovar la sesión por falta de conexión');
      }
    }
    return res;
  }

  /// true si el servidor responde, aunque sea con un error.
  Future<bool> alcanzable() async {
    try {
      await _http.get(Uri.parse('$baseUrl/health')).timeout(const Duration(seconds: 4));
      _anotarConexion(true);
      return true;
    } catch (_) {
      _anotarConexion(false);
      return false;
    }
  }

  /// GET con caché local: si va bien, guarda la respuesta; si no hay red,
  /// devuelve la última respuesta guardada (si existe).
  Future<dynamic> get(String path, {bool usarCache = true}) async {
    final clave = '$_prefijoCache$path';
    // LENT-01: paso local de CargaLocalPrimero: solo lo guardado, sin red y sin tocar el aviso «Datos del …».
    if (enLecturaSoloLocal) {
      final g = usarCache ? await AlmacenamientoLocal.instance.leerCacheConFecha(clave) : null;
      if (g == null || g.cuerpo.isEmpty) throw const SinCopiaLocal();
      anotarLecturaLocal(g.fecha);
      return jsonDecode(g.cuerpo);
    }
    // Si ya se sabe que no hay conexión, se usa lo guardado sin esperar al servidor.
    if (usarCache && _esSanidad && sanidadSinConexion.value) {
      final local = await _leerGuardado(clave);
      if (local != null) return local;
    }
    try {
      final res = await _enviar('GET', path, (h) => _http.get(Uri.parse('$baseUrl$path'), headers: h), espera: esperaLectura);
      final decoded = _handle(res);
      datosLocalesDesde.value = null;
      if (usarCache) {
        try {
          await AlmacenamientoLocal.instance.guardarCache(clave, res.body);
        } catch (_) {
          // La caché es un complemento: si no se puede guardar, la respuesta sigue siendo válida.
        }
      }
      return decoded;
    } catch (e) {
      if (usarCache && esReintentable(e)) {
        final local = await _leerGuardado(clave);
        if (local != null) return local;
      }
      rethrow;
    }
  }

  Future<dynamic> _leerGuardado(String clave) async {
    final g = await AlmacenamientoLocal.instance.leerCacheConFecha(clave);
    if (g == null || g.cuerpo.isEmpty) return null;
    datosLocalesDesde.value = g.fecha ?? DateTime.fromMillisecondsSinceEpoch(0);
    return jsonDecode(g.cuerpo);
  }

  /// [espera] permite esperar más en envíos lentos (p. ej. el asistente); por defecto [esperaEnvio].
  Future<dynamic> post(String path, Map<String, dynamic> body, {Duration espera = esperaEnvio}) async {
    final res = await _enviar('POST', path, (h) => _http.post(Uri.parse('$baseUrl$path'), headers: h, body: jsonEncode(body)), conContentType: true, espera: espera);
    return _handle(res);
  }

  Future<dynamic> patch(String path, Map<String, dynamic> body) async {
    final res = await _enviar('PATCH', path, (h) => _http.patch(Uri.parse('$baseUrl$path'), headers: h, body: jsonEncode(body)), conContentType: true);
    return _handle(res);
  }

  Future<dynamic> delete(String path) async {
    final res = await _enviar('DELETE', path, (h) => _http.delete(Uri.parse('$baseUrl$path'), headers: h));
    return _handle(res);
  }

  /// Sube un archivo JPEG (multipart/form-data) y devuelve la respuesta tal cual, para que quien llama decida según el
  /// código (las fotos de evidencia tratan distinto un 404, un 409 o un 429). La petición se arma de nuevo en cada
  /// intento: ante un 401 se renueva la sesión y se repite una sola vez, como en el resto de la app.
  Future<http.Response> subirArchivo(String path, {required Map<String, String> campos, required String campoArchivo, required String rutaArchivo}) =>
      _enviar('POST', path, (h) async {
        final req = http.MultipartRequest('POST', Uri.parse('$baseUrl$path'))
          ..headers.addAll(h)
          ..fields.addAll(campos)
          ..files.add(await http.MultipartFile.fromPath(campoArchivo, rutaArchivo,
              filename: '${campos['uuid'] ?? 'foto'}.jpg', contentType: MediaType('image', 'jpeg')));
        return http.Response.fromStream(await _http.send(req));
      }, espera: esperaArchivo);

  /// Una foto de 300–500 KB con mala señal en el campo puede tardar.
  static const Duration esperaArchivo = Duration(seconds: 60);

  /// Dirección completa de una ruta que devuelve el ERP (p. ej. `/agronomia/evidencias/15/archivo`).
  static Uri urlDelErp(String ruta) => Uri.parse(ApiConfig.erpBase).resolve(ruta);

  dynamic _handle(http.Response res) {
    final decoded = decodificar(res.body);
    if (res.statusCode >= 200 && res.statusCode < 300) return decoded;
    final delServidor = mensajeDelServidor(decoded);
    if (delServidor != null) registrarDetalleTecnico('respuesta ${res.statusCode}', delServidor);
    // MSG-01: el texto del servidor solo se muestra si está escrito para el usuario.
    final mensaje = res.statusCode == 401 ? mensajePorCodigo(401) : mensajeParaUsuario(res.statusCode, delServidor);
    // DEF-20: 403 por contraseña temporal sin cambiar: se lleva a cambiarla en vez de dejar solo el texto del error.
    if (AuthService.esClaveTemporal(res.statusCode, delServidor)) unawaited(AuthService.instance.irACambiarClave());
    throw ApiException(mensaje, statusCode: res.statusCode, cuerpo: decoded, delServidor: delServidor);
  }
}

class ApiException implements Exception {
  ApiException(this.message, {this.statusCode, this.cuerpo, String? delServidor}) : delServidor = delServidor ?? message;
  final String message; // MSG-01: siempre en lenguaje de usuario
  final int? statusCode;
  final dynamic cuerpo; // DEF-18: la respuesta del servidor ya decodificada (p. ej. el 422 trae tiene y minimo)
  final String delServidor; // texto original del servidor (técnico): para reconocer casos, nunca para mostrarlo
  @override
  String toString() => message;
}
