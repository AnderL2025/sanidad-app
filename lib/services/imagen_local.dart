import 'dart:io';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

/// Fotos de plagas, enfermedades y tratamientos elegidas desde la galería.
/// Se guardan SOLO en este dispositivo (carpeta privada de la app): no van a la BD
/// ni al servidor. Las rutas se indexan una vez en memoria para que dibujar
/// una lista no haga accesos a disco por cada fila.
class ImagenLocal {
  ImagenLocal._();
  static final ImagenLocal instance = ImagenLocal._();

  final ImagePicker _picker = ImagePicker();
  final Map<String, String> _rutas = {};
  Directory? _dir;
  Future<void>? _carga;

  /// Idempotente: carga el índice la primera vez.
  Future<void> iniciar() => _carga ??= _cargar();

  static String _clave(String tipoApi, String codigo) =>
      '${tipoApi}_$codigo'.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');

  Future<void> _cargar() async {
    try {
      final base = await getApplicationDocumentsDirectory();
      final d = Directory('${base.path}/catalogo_img');
      if (!await d.exists()) await d.create(recursive: true);
      _dir = d;

      // Archivos: <clave>~<timestamp>.jpg ; se conserva el más reciente de cada clave.
      final mejores = <String, (int, File)>{};
      await for (final e in d.list()) {
        if (e is! File) continue;
        final nombre = e.uri.pathSegments.last;
        final punto = nombre.lastIndexOf('.');
        final tilde = nombre.indexOf('~');
        if (punto <= 0 || tilde <= 0 || tilde > punto) continue;
        final clave = nombre.substring(0, tilde);
        final ts = int.tryParse(nombre.substring(tilde + 1, punto)) ?? 0;
        final previo = mejores[clave];
        if (previo == null || ts > previo.$1) {
          if (previo != null) _borrarSilencioso(previo.$2);
          mejores[clave] = (ts, e);
        } else {
          _borrarSilencioso(e);
        }
      }
      mejores.forEach((k, v) => _rutas[k] = v.$2.path);
    } catch (_) {
      // Sin almacenamiento disponible: la app sigue funcionando, solo sin fotos.
    }
  }

  void _borrarSilencioso(File f) {
    try {
      f.deleteSync();
    } catch (_) {}
  }

  /// Ruta de la foto de esa ficha o null. Es síncrono (lee el índice en memoria).
  String? rutaDe(String tipoApi, String codigo) => _rutas[_clave(tipoApi, codigo)];

  /// Abre la galería y devuelve la ruta de la foto elegida (ya reducida) o null si cancela.
  /// Se reduce a 900 px y calidad 72 para ocupar poco espacio y memoria en teléfonos viejos.
  Future<String?> elegirDeGaleria() async {
    final x = await _picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 900,
      maxHeight: 900,
      imageQuality: 72,
    );
    return x?.path;
  }

  /// Copia la foto elegida a la carpeta privada de la app y la asocia a la ficha.
  Future<String?> guardar(String tipoApi, String codigo, String origen) async {
    await iniciar();
    final dir = _dir;
    if (dir == null) return null;
    final clave = _clave(tipoApi, codigo);
    final destino = File('${dir.path}/$clave~${DateTime.now().millisecondsSinceEpoch}.jpg');
    await File(origen).copy(destino.path);
    final anterior = _rutas[clave];
    _rutas[clave] = destino.path;
    if (anterior != null && anterior != destino.path) _borrarSilencioso(File(anterior));
    return destino.path;
  }

  Future<void> quitar(String tipoApi, String codigo) async {
    final anterior = _rutas.remove(_clave(tipoApi, codigo));
    if (anterior != null) _borrarSilencioso(File(anterior));
  }
}
