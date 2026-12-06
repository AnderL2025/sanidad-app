import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import '../config/api_config.dart';
import '../models/tipo_afectacion.dart';
import 'sanidad_service.dart' show fichasDeCatalogo;
import 'api_client.dart' show ApiClient, ApiException;
import '../utils/mensajes_error.dart';
import 'cliente_http.dart';
import 'almacenamiento_local.dart';
import 'cambios.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart' show MediaType;
import 'auth_service.dart';

/// MSG-01: es una [ApiException], así `textoError` muestra su mensaje (ya escrito para el usuario).
class CatalogoException extends ApiException {
  CatalogoException(super.message, {super.statusCode, super.delServidor});
}

/// Ficha del catálogo (enfermedad, plaga o tratamiento). Viene de la tabla fito_catalogo.
class FichaCatalogo {
  final int id;
  final String tipo;
  final String codigo;
  final String nombreComun;
  final String? nombreCientifico;
  final String? clasificacion;
  final String? nivelImportancia;
  final String? descripcion;
  final List<String> sintomas;
  final List<String> organosAfectados;
  final List<String> condicionesFavorables;
  final String? ingredienteActivo;
  final String? dosis;
  final String? modoUso;
  final List<int> relacionados;
  final String? imagenUrl;
  final String estado;

  FichaCatalogo({
    required this.id,
    required this.tipo,
    required this.codigo,
    required this.nombreComun,
    this.nombreCientifico,
    this.clasificacion,
    this.nivelImportancia,
    this.descripcion,
    this.sintomas = const [],
    this.organosAfectados = const [],
    this.condicionesFavorables = const [],
    this.ingredienteActivo,
    this.dosis,
    this.modoUso,
    this.relacionados = const [],
    this.imagenUrl,
    this.estado = 'ACTIVO',
  });

  /// La misma ficha con otra imagen oficial (p. ej. null después de quitarla).
  FichaCatalogo conImagen(String? url) => FichaCatalogo(
        id: id,
        tipo: tipo,
        codigo: codigo,
        nombreComun: nombreComun,
        nombreCientifico: nombreCientifico,
        clasificacion: clasificacion,
        nivelImportancia: nivelImportancia,
        descripcion: descripcion,
        sintomas: sintomas,
        organosAfectados: organosAfectados,
        condicionesFavorables: condicionesFavorables,
        ingredienteActivo: ingredienteActivo,
        dosis: dosis,
        modoUso: modoUso,
        relacionados: relacionados,
        imagenUrl: url,
        estado: estado,
      );

  static List<String> _strs(dynamic v) => (v as List?)?.map((e) => e.toString()).toList() ?? [];

  factory FichaCatalogo.fromJson(Map<String, dynamic> j) => FichaCatalogo(
        id: j['id'] as int,
        tipo: j['tipo'] as String,
        codigo: j['codigo'] as String,
        nombreComun: j['nombreComun'] as String,
        nombreCientifico: j['nombreCientifico'] as String?,
        clasificacion: j['clasificacion'] as String?,
        nivelImportancia: j['nivelImportancia'] as String?,
        descripcion: j['descripcion'] as String?,
        sintomas: _strs(j['sintomas']),
        organosAfectados: _strs(j['organosAfectados']),
        condicionesFavorables: _strs(j['condicionesFavorables']),
        ingredienteActivo: j['ingredienteActivo'] as String?,
        dosis: j['dosis'] as String?,
        modoUso: j['modoUso'] as String?,
        relacionados: ((j['relacionados'] as List?) ?? []).map((e) => e as int).toList(),
        imagenUrl: j['imagenUrl'] as String?,
        estado: (j['estado'] as String?) ?? 'ACTIVO',
      );
}

/// Cliente del catálogo. [ruta] = 'enfermedades' | 'plagas' | 'tratamientos'.
/// Las lecturas se guardan en el dispositivo: la lista aparece al instante y,
/// sin conexión, se muestran los últimos datos descargados.
class CatalogoService {
  CatalogoService._();
  static final CatalogoService instance = CatalogoService._();

  static const String _base = '${ApiConfig.sanidadBase}/catalogo';
  static const Duration _timeout = Duration(seconds: 15);

  Future<Map<String, String>> _headers() async {
    final token = await AuthService.instance.obtenerToken();
    return {
      'Content-Type': 'application/json',
      if (token != null) 'Authorization': 'Bearer $token',
    };
  }

  /// Ante un 401 renueva la sesión (refresh token) y repite la petición una vez.
  Future<http.Response> _conRefresco(Future<http.Response> Function() peticion) async {
    var r = await peticion();
    if (r.statusCode == 401) {
      if (await AuthService.instance.refrescar()) return peticion();
      if (!AuthService.instance.ultimaRenovacionRechazada) throw http.ClientException('Sin conexión para renovar la sesión');
    }
    return r;
  }

  dynamic _procesar(http.Response r) {
    if (r.statusCode >= 200 && r.statusCode < 300) {
      return r.body.isEmpty ? null : jsonDecode(utf8.decode(r.bodyBytes));
    }
    if (r.statusCode == 401 || r.statusCode == 403) {
      throw CatalogoException(mensajePorCodigo(r.statusCode), statusCode: r.statusCode);
    }
    String? msg;
    try {
      final b = jsonDecode(utf8.decode(r.bodyBytes));
      final m = b['message'];
      if (m is List) {
        msg = m.join('\n');
      } else if (m is Map && m['message'] != null) {
        final mm = m['message'];
        msg = mm is List ? mm.join('\n') : mm.toString();
      } else if (m != null) {
        msg = m.toString();
      }
    } catch (_) {}
    registrarDetalleTecnico('catálogo → ${r.statusCode}', msg ?? '(sin mensaje)');
    throw CatalogoException(mensajeParaUsuario(r.statusCode, msg), statusCode: r.statusCode, delServidor: msg);
  }

  /// Escrituras: sin red no se puede guardar (el catálogo vive en la BD del servidor).
  Future<T> _escribir<T>(Future<T> Function() fn) async {
    try {
      final r = await fn();
      avisarCambioDeDatos(); // contadores y listas se actualizan al instante
      return r;
    } on CatalogoException {
      rethrow;
    } catch (e) {
      registrarDetalleTecnico('catálogo (escritura)', e);
      throw CatalogoException('No se pudo conectar con el servidor y el cambio no se guardó. Revisa tu conexión e intenta de nuevo.');
    }
  }

  /// GET con caché local. Devuelve (datos, vinoDelCache). Sin conexión conocida va directo a lo guardado.
  Future<(dynamic, bool)> _leer(String path) async {
    final clave = 'catalogo$path';
    if (sanidadSinConexion.value) {
      final g = await AlmacenamientoLocal.instance.leerCacheConFecha(clave);
      if (g != null && g.cuerpo.isNotEmpty) {
        datosLocalesDesde.value = g.fecha ?? DateTime.fromMillisecondsSinceEpoch(0);
        return (jsonDecode(g.cuerpo), true);
      }
    }
    try {
      final r = await _conRefresco(() async => ClienteHttp.instancia.get(Uri.parse('$_base$path'), headers: await _headers()).timeout(ApiClient.esperaLectura));
      final data = _procesar(r);
      datosLocalesDesde.value = null;
      sanidadSinConexion.value = false;
      unawaited(AlmacenamientoLocal.instance.guardarCache(clave, utf8.decode(r.bodyBytes)));
      return (data, false);
    } on CatalogoException {
      rethrow;
    } catch (_) {
      sanidadSinConexion.value = true;
      ClienteHttp.reiniciarConexiones();
      final g = await AlmacenamientoLocal.instance.leerCacheConFecha(clave);
      if (g != null && g.cuerpo.isNotEmpty) {
        datosLocalesDesde.value = g.fecha ?? DateTime.fromMillisecondsSinceEpoch(0);
        return (jsonDecode(g.cuerpo), true);
      }
      throw CatalogoException('No hay conexión y esta información aún no está guardada en el teléfono. Se descargará cuando vuelva la red.');
    }
  }

  static List<FichaCatalogo> _fichas(dynamic data) =>
      (data as List).map((e) => FichaCatalogo.fromJson(e as Map<String, dynamic>)).toList();

  static String _ruta(String ruta, bool inactivos) => inactivos ? '/$ruta?inactivos=true' : '/$ruta';

  /// Última lista guardada en el dispositivo (para pintar al instante). Null si no hay.
  Future<List<FichaCatalogo>?> listarDeCache(String ruta, {bool inactivos = false}) async {
    final c = await AlmacenamientoLocal.instance.leerCache('catalogo${_ruta(ruta, inactivos)}');
    if (c == null || c.isEmpty) return null;
    try {
      return _fichas(jsonDecode(c));
    } catch (_) {
      return null;
    }
  }

  /// Lista del servidor; [desdeCache] indica que no hubo red y son datos guardados.
  Future<({List<FichaCatalogo> items, bool desdeCache})> listarConEstado(String ruta, {bool inactivos = false}) async {
    final (data, cache) = await _leer(_ruta(ruta, inactivos));
    // DEF-24: la lista de activas recién descargada también es la que usa el formulario de registro sin conexión.
    final tipo = TipoAfectacion.values.where((t) => t.ruta == ruta).firstOrNull;
    if (!cache && !inactivos && tipo != null) {
      try {
        await AlmacenamientoLocal.instance.guardarCatalogo(tipo, fichasDeCatalogo(data));
      } catch (_) {}
    }
    return (items: _fichas(data), desdeCache: cache);
  }

  Future<List<FichaCatalogo>> listar(String ruta, {bool inactivos = false}) async =>
      (await listarConEstado(ruta, inactivos: inactivos)).items;

  Future<FichaCatalogo> crear(String ruta, Map<String, dynamic> body) => _escribir(() async {
        final r = await _conRefresco(() async => ClienteHttp.instancia
            .post(Uri.parse('$_base/$ruta'), headers: await _headers(), body: jsonEncode(body))
            .timeout(_timeout));
        return FichaCatalogo.fromJson(_procesar(r));
      });

  Future<FichaCatalogo> editar(String ruta, int id, Map<String, dynamic> body) => _escribir(() async {
        final r = await _conRefresco(() async => ClienteHttp.instancia
            .patch(Uri.parse('$_base/$ruta/$id'), headers: await _headers(), body: jsonEncode(body))
            .timeout(_timeout));
        return FichaCatalogo.fromJson(_procesar(r));
      });

  /// Elimina la ficha: en la BD queda INACTIVA y deja de verse en la app.
  Future<void> eliminar(String ruta, int id) => _escribir(() async {
        final r = await _conRefresco(() async => ClienteHttp.instancia.delete(Uri.parse('$_base/$ruta/$id'), headers: await _headers()).timeout(_timeout));
        _procesar(r);
      });

  /// Una imagen de 200–400 KB con mala señal puede tardar.
  static const Duration _esperaImagen = Duration(seconds: 60);

  /// Sube (o reemplaza) la imagen oficial de la ficha: solo DOCENTE/ADMINISTRADOR (el servidor lo exige).
  /// [jpeg] ya viene comprimida desde el teléfono. Devuelve la ficha con su `imagenUrl` nueva.
  Future<FichaCatalogo> subirImagen(String ruta, int id, Uint8List jpeg) => _escribir(() async {
        // La petición se arma en cada intento: tras renovar la sesión (401) lleva el token nuevo.
        final r = await _conRefresco(() async {
          final token = await AuthService.instance.obtenerToken();
          final req = http.MultipartRequest('POST', Uri.parse('$_base/$ruta/$id/imagen'))
            ..headers.addAll({if (token != null) 'Authorization': 'Bearer $token'})
            ..files.add(http.MultipartFile.fromBytes('archivo', jpeg, filename: 'imagen.jpg', contentType: MediaType('image', 'jpeg')));
          return http.Response.fromStream(await ClienteHttp.instancia.send(req).timeout(_esperaImagen));
        });
        return FichaCatalogo.fromJson(_procesar(r));
      });

  /// Quita la imagen oficial de la ficha (el servidor responde 204 aunque no tuviera).
  Future<void> quitarImagen(String ruta, int id) => _escribir(() async {
        final r = await _conRefresco(
            () async => ClienteHttp.instancia.delete(Uri.parse('$_base/$ruta/$id/imagen'), headers: await _headers()).timeout(_timeout));
        _procesar(r);
      });

  /// Descarga una imagen del catálogo con la sesión (la carpeta del servidor no es pública). [imagenUrl] es la ruta que
  /// trae la ficha (`/api/v1/catalogo/imagenes/…`): se arma con el servidor de Sanidad, nunca con otro.
  Future<Uint8List> descargarImagen(String imagenUrl) async {
    final url = Uri.parse(ApiConfig.sanidadBase).resolve(imagenUrl);
    final r = await _conRefresco(() async {
      final token = await AuthService.instance.obtenerToken();
      return ClienteHttp.instancia.get(url, headers: {if (token != null) 'Authorization': 'Bearer $token'}).timeout(_esperaImagen);
    });
    if (r.statusCode != 200 || r.bodyBytes.isEmpty) {
      registrarDetalleTecnico('imagen del catálogo → ${r.statusCode}', imagenUrl);
      throw CatalogoException('No se pudo descargar la imagen. Intenta de nuevo más tarde.', statusCode: r.statusCode);
    }
    return r.bodyBytes;
  }

  /// Tratamientos que aplican a una enfermedad o plaga.
  Future<List<FichaCatalogo>> tratamientosDe(String ruta, int id) async {
    final (data, _) = await _leer('/$ruta/$id/tratamientos');
    return _fichas(data);
  }

  /// Cantidad de fichas ACTIVAS de cada tipo, leída de la BD.
  Future<({int enfermedades, int plagas, int tratamientos})> conteos() async {
    final r = await Future.wait([
      listar('enfermedades'),
      listar('plagas'),
      listar('tratamientos'),
    ]);
    return (enfermedades: r[0].length, plagas: r[1].length, tratamientos: r[2].length);
  }
}
