import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import '../models/tipo_catalogo.dart';
import 'cambios.dart';
import 'catalogo_service.dart';
import 'fotos_evidencia.dart' show Compresor, ladoParaComprimir, medidasJpeg;

/// Lado mayor y calidad JPEG de la imagen oficial de una ficha (de sobra para una ficha; las fotos de evidencia van a
/// 1600 px). Se comprime en el teléfono: el servidor solo valida y guarda.
const int ladoMaximoImagenFicha = 1200;
const int calidadImagenFicha = 80;

/// Ruta con la que el backend de Sanidad sirve las imágenes del catálogo (lo que viene en `imagenUrl`).
const String prefijoUrlImagen = '/api/v1/catalogo/imagenes/';

/// Solo los nombres que genera el servidor: `<tipo>_<id>_<uuid>.<ext>`. Sin barras ni «..».
final RegExp _nombreDelServidor =
    RegExp(r'^(enfermedad|plaga|tratamiento)_[1-9]\d{0,9}_[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.(jpg|png|webp)$');

/// Nombre del archivo al que apunta [imagenUrl], o null si no es una imagen del servidor de Sanidad. Una dirección de
/// otro sitio nunca se pide con la sesión del usuario.
String? archivoDeImagen(String? imagenUrl) {
  if (imagenUrl == null || !imagenUrl.startsWith(prefijoUrlImagen)) return null;
  final n = imagenUrl.substring(prefijoUrlImagen.length);
  return _nombreDelServidor.hasMatch(n) ? n : null;
}

/// `enfermedad_12_`: lo que comparten todos los archivos de una misma ficha.
String _prefijoDeFicha(String archivo) {
  final a = archivo.indexOf('_');
  return archivo.substring(0, archivo.indexOf('_', a + 1) + 1);
}

typedef Descargador = Future<Uint8List> Function(String imagenUrl);

Future<Uint8List?> _comprimirConPlugin(String origen, int lado, int calidad) => FlutterImageCompress.compressWithFile(
      origen,
      minWidth: lado,
      minHeight: lado,
      quality: calidad,
      format: CompressFormat.jpeg,
      keepExif: false,
      autoCorrectionAngle: true,
    );

/// Imagen oficial de las fichas del catálogo (la pone el docente o el administrador; el estudiante solo la ve).
///
/// Esta clase ya NO guarda fotos que elija cada usuario: es la **caché en el teléfono** de la imagen oficial. Al bajarla
/// se guarda en la carpeta privada `catalogo_img` con el mismo nombre que tiene en el servidor (lleva un uuid, así que
/// un nombre igual es la misma imagen). Sin red se muestra la última copia de esa ficha: en la granja no hay señal.
class ImagenLocal {
  ImagenLocal({Future<Directory> Function()? carpeta, Descargador? descargar, ImagePicker? galeria, Compresor? compresor})
      : _carpetaBase = carpeta ?? getApplicationDocumentsDirectory,
        _descargar = descargar ?? CatalogoService.instance.descargarImagen,
        _galeria = galeria ?? ImagePicker(),
        _comprimir = compresor ?? _comprimirConPlugin;

  static ImagenLocal instance = ImagenLocal();

  /// Las pruebas la cambian por una con carpeta y servidor falsos.
  @visibleForTesting
  static set instanciaDePrueba(ImagenLocal i) => instance = i;

  final Future<Directory> Function() _carpetaBase;
  final Descargador _descargar;
  final ImagePicker _galeria;
  final Compresor _comprimir;

  /// nombre del archivo → ruta en el teléfono. Se indexa una vez: dibujar una lista no toca el disco por cada fila.
  final Map<String, String> _archivos = {};
  final Map<String, Future<String?>> _enCurso = {};
  Directory? _dir;
  Future<void>? _carga;

  /// Idempotente: carga el índice la primera vez.
  Future<void> iniciar() => _carga ??= _cargar();

  Future<void> _cargar() async {
    try {
      final d = Directory('${(await _carpetaBase()).path}/catalogo_img');
      if (!await d.exists()) await d.create(recursive: true);
      _dir = d;
      await for (final e in d.list()) {
        if (e is! File) continue;
        final nombre = e.uri.pathSegments.last;
        // Las fotos personales del formato viejo (<clave>~<hora>.jpg) no se indexan: ya no se muestran.
        if (_nombreDelServidor.hasMatch(nombre)) _archivos[nombre] = '${d.path}/$nombre';
      }
    } catch (_) {
      // Sin almacenamiento disponible: la app sigue funcionando, solo sin imágenes guardadas.
    }
  }

  /// Copia en caché de exactamente esa imagen, o null. Síncrono (lee el índice en memoria).
  String? rutaExacta(String? imagenUrl) {
    final n = archivoDeImagen(imagenUrl);
    return n == null ? null : _archivos[n];
  }

  /// Cualquier copia en caché de la misma ficha (p. ej. la anterior, si el docente la cambió y no hay red). Null si no hay.
  String? rutaDeRespaldo(String? imagenUrl) {
    final n = archivoDeImagen(imagenUrl);
    if (n == null) return null;
    final p = _prefijoDeFicha(n);
    for (final e in _archivos.entries) {
      if (e.key.startsWith(p)) return e.value;
    }
    return null;
  }

  /// Ruta de la imagen para mostrar: la oficial (de la caché o descargada con la sesión) y, si no se puede bajar,
  /// la última copia de esa ficha. Null = sin imagen (se ve el ícono del tipo). Nunca lanza.
  Future<String?> obtener(String? imagenUrl) async {
    final nombre = archivoDeImagen(imagenUrl);
    if (nombre == null) return null;
    await iniciar();
    final exacta = _archivos[nombre];
    if (exacta != null) return exacta;
    if (_dir == null) return null;
    if (sanidadSinConexion.value) return rutaDeRespaldo(imagenUrl);
    // Una sola descarga por imagen aunque la pidan varias filas a la vez. (Con llaves: si el cierre devolviera el futuro
    // quitado del mapa, whenComplete lo esperaría a sí mismo y nunca terminaría.)
    return _enCurso[nombre] ??= _bajar(imagenUrl!, nombre).whenComplete(() {
      _enCurso.remove(nombre);
    });
  }

  Future<String?> _bajar(String imagenUrl, String nombre) async {
    try {
      final bytes = await _descargar(imagenUrl);
      return await _escribir(nombre, bytes);
    } catch (_) {
      return rutaDeRespaldo(imagenUrl);
    }
  }

  /// Escribe la imagen con su nombre del servidor y borra las demás copias de la misma ficha (la oficial manda).
  Future<String> _escribir(String nombre, Uint8List bytes) async {
    final dir = _dir!;
    final destino = File('${dir.path}/$nombre');
    final temporal = File('${dir.path}/$nombre.tmp');
    await temporal.writeAsBytes(bytes, flush: true);
    await temporal.rename(destino.path);
    final p = _prefijoDeFicha(nombre);
    for (final viejo in _archivos.keys.where((k) => k.startsWith(p) && k != nombre).toList()) {
      _borrarSilencioso(File(_archivos.remove(viejo)!));
    }
    _archivos[nombre] = destino.path;
    return destino.path;
  }

  /// Lo que el docente acaba de subir queda en caché sin volver a descargarlo.
  Future<void> guardarBytes(String imagenUrl, Uint8List bytes) async {
    final nombre = archivoDeImagen(imagenUrl);
    if (nombre == null) return;
    await iniciar();
    if (_dir == null) return;
    try {
      await _escribir(nombre, bytes);
    } catch (_) {}
  }

  /// La ficha se quedó sin imagen: se borran sus copias del teléfono.
  Future<void> olvidarFicha(TipoCatalogo tipo, int id) async {
    await iniciar();
    final p = '${tipo.tipoApi.toLowerCase()}_${id}_';
    for (final k in _archivos.keys.where((k) => k.startsWith(p)).toList()) {
      _borrarSilencioso(File(_archivos.remove(k)!));
    }
  }

  void _borrarSilencioso(File f) {
    try {
      f.deleteSync();
    } catch (_) {}
  }

  // ───────────────────────── elegir y comprimir (solo docente/administrador) ─────────────────────────

  /// Abre la GALERÍA (es una foto de referencia, no una captura del momento) y devuelve la imagen ya comprimida
  /// (JPEG, lado mayor ≤ 1200 px, calidad 80, sin EXIF). Null si el usuario canceló.
  Future<Uint8List?> elegirDeGaleria() async {
    final x = await _galeria.pickImage(source: ImageSource.gallery, requestFullMetadata: false);
    if (x == null) return null;
    return comprimir(x.path);
  }

  /// JPEG con el lado mayor ≤ 1200 px y calidad 80. Si el original no es JPEG (no se leen sus medidas) o el resultado
  /// aún es más grande, se repite sobre el JPEG obtenido, que ya tiene medidas conocidas.
  Future<Uint8List> comprimir(String origen) async {
    final temporal = File('${Directory.systemTemp.path}/ficha_${DateTime.now().microsecondsSinceEpoch}.jpg');
    var ruta = origen;
    try {
      for (var paso = 0; paso < 3; paso++) {
        final m = medidasJpeg(await File(ruta).readAsBytes());
        final lado = m == null ? ladoMaximoImagenFicha : ladoParaComprimir(m.ancho, m.alto, maximo: ladoMaximoImagenFicha);
        final salida = await _comprimir(ruta, lado, calidadImagenFicha);
        if (salida == null) break;
        final ms = medidasJpeg(salida);
        if (ms != null && max(ms.ancho, ms.alto) <= ladoMaximoImagenFicha) return salida;
        await temporal.writeAsBytes(salida, flush: true);
        ruta = temporal.path;
      }
    } finally {
      try {
        if (await temporal.exists()) await temporal.delete();
      } catch (_) {}
    }
    throw Exception('No se pudo procesar la imagen. Prueba con otra foto.');
  }
}
