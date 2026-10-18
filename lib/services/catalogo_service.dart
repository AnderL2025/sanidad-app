import '../config/api_config.dart';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'auth_service.dart';

class CatalogoException implements Exception {
  final String message;
  CatalogoException(this.message);
  @override
  String toString() => message;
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
class CatalogoService {
  CatalogoService._();
  static final CatalogoService instance = CatalogoService._();

  static const String _base = '${ApiConfig.sanidadBase}/catalogo';

  Future<Map<String, String>> _headers() async {
    final token = await AuthService.instance.obtenerToken();
    return {
      'Content-Type': 'application/json',
      if (token != null) 'Authorization': 'Bearer $token',
    };
  }

  dynamic _procesar(http.Response r) {
    if (r.statusCode >= 200 && r.statusCode < 300) {
      return r.body.isEmpty ? null : jsonDecode(utf8.decode(r.bodyBytes));
    }
    if (r.statusCode == 401) {
      throw CatalogoException('Tu sesión expiró o no es válida. Vuelve a iniciar sesión.');
    }
    if (r.statusCode == 403) {
      throw CatalogoException('No tienes permisos para realizar esta acción.');
    }
    String msg = 'Error ${r.statusCode}';
    try {
      final b = jsonDecode(utf8.decode(r.bodyBytes));
      final m = b['message'];
      msg = m is List ? m.join('\n') : m.toString();
    } catch (_) {}
    throw CatalogoException(msg);
  }

  Future<T> _try<T>(Future<T> Function() fn) async {
    try {
      return await fn();
    } on CatalogoException {
      rethrow;
    } catch (_) {
      throw CatalogoException('No se pudo conectar con el servidor.');
    }
  }

  Future<List<FichaCatalogo>> listar(String ruta) => _try(() async {
        final r = await http.get(Uri.parse('$_base/$ruta'), headers: await _headers());
        return (_procesar(r) as List).map((e) => FichaCatalogo.fromJson(e)).toList();
      });

  Future<FichaCatalogo> crear(String ruta, Map<String, dynamic> body) => _try(() async {
        final r = await http.post(Uri.parse('$_base/$ruta'),
            headers: await _headers(), body: jsonEncode(body));
        return FichaCatalogo.fromJson(_procesar(r));
      });

  Future<FichaCatalogo> editar(String ruta, int id, Map<String, dynamic> body) => _try(() async {
        final r = await http.patch(Uri.parse('$_base/$ruta/$id'),
            headers: await _headers(), body: jsonEncode(body));
        return FichaCatalogo.fromJson(_procesar(r));
      });

  Future<void> desactivar(String ruta, int id) => _try(() async {
        final r = await http.delete(Uri.parse('$_base/$ruta/$id'), headers: await _headers());
        _procesar(r);
      });

  /// Tratamientos que aplican a una enfermedad o plaga.
  Future<List<FichaCatalogo>> tratamientosDe(String ruta, int id) => _try(() async {
        final r = await http.get(Uri.parse('$_base/$ruta/$id/tratamientos'), headers: await _headers());
        return (_procesar(r) as List).map((e) => FichaCatalogo.fromJson(e)).toList();
      });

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
