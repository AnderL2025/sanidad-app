import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sanidad_uleam/models/tipo_catalogo.dart';
import 'package:sanidad_uleam/screens/catalogo_detalle_screen.dart';
import 'package:sanidad_uleam/services/cambios.dart';
import 'package:sanidad_uleam/services/catalogo_service.dart';
import 'package:sanidad_uleam/services/cliente_http.dart';
import 'package:sanidad_uleam/services/fotos_evidencia.dart' show medidasJpeg;
import 'package:sanidad_uleam/services/imagen_local.dart';
import 'package:sanidad_uleam/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

/// Cabecera mínima de un JPEG con sus medidas (SOI, APP0, SOF0).
Uint8List jpeg(int ancho, int alto, {int relleno = 0}) => Uint8List.fromList([
      0xFF, 0xD8, //
      0xFF, 0xE0, 0x00, 0x10, ...List.filled(14, 0),
      0xFF, 0xC0, 0x00, 0x11, 0x08, alto >> 8, alto & 255, ancho >> 8, ancho & 255, 0x03, ...List.filled(9, 0),
      ...List.filled(relleno, 0),
      0xFF, 0xD9,
    ]);

/// Imita a flutter_image_compress: escala por min(ancho/minWidth, alto/minHeight), nunca agranda. Un PNG lo
/// «decodifica» con las medidas de [medidasPng].
class CompresorFalso {
  final llamadas = <(int lado, int calidad)>[];
  ({int ancho, int alto}) medidasPng = (ancho: 4000, alto: 3000);
  Future<Uint8List?> call(String origen, int lado, int calidad) async {
    llamadas.add((lado, calidad));
    final b = await File(origen).readAsBytes();
    final m = medidasJpeg(b) ?? medidasPng;
    final escala = [1.0, [m.ancho / lado, m.alto / lado].reduce((a, b) => a < b ? a : b)].reduce((a, b) => a > b ? a : b);
    return jpeg((m.ancho / escala).round(), (m.alto / escala).round(), relleno: 1000);
  }
}

const uuidA = '0f8fad5b-d9cb-469f-a165-70867728950e';
const uuidB = '7c9e6679-7425-40de-944b-e07fc1f90ae7';
const urlA = '/api/v1/catalogo/imagenes/enfermedad_1_$uuidA.jpg';
const urlB = '/api/v1/catalogo/imagenes/enfermedad_1_$uuidB.jpg';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory raiz;
  late List<String> descargas;
  late Future<Uint8List> Function(String url) servidor;

  ImagenLocal nueva({CompresorFalso? compresor}) => ImagenLocal(
        carpeta: () async => raiz,
        descargar: (url) {
          descargas.add(url);
          return servidor(url);
        },
        compresor: compresor?.call,
      );
  File enCache(String archivo) => File('${raiz.path}/catalogo_img/$archivo');

  setUp(() async {
    raiz = await Directory.systemTemp.createTemp('img_catalogo_');
    descargas = [];
    servidor = (url) async => url == urlB ? jpeg(800, 600, relleno: 22) : throw http.ClientException('404');
    sanidadSinConexion.value = false;
  });
  tearDown(() async {
    sanidadSinConexion.value = false;
    try {
      await raiz.delete(recursive: true);
    } catch (_) {}
  });

  group('ImagenLocal: caché de la imagen oficial', () {
    test('la imagen oficial gana sobre la caché: se descarga la nueva y la vieja de esa ficha se borra', () async {
      await Directory('${raiz.path}/catalogo_img').create(recursive: true);
      await enCache('enfermedad_1_$uuidA.jpg').writeAsBytes(jpeg(10, 10));
      await enCache('plaga_2_$uuidA.jpg').writeAsBytes(jpeg(10, 10)); // otra ficha: no se toca
      final img = nueva();
      final ruta = await img.obtener(urlB);
      expect(ruta, enCache('enfermedad_1_$uuidB.jpg').path);
      expect(await File(ruta!).readAsBytes(), jpeg(800, 600, relleno: 22));
      expect(enCache('enfermedad_1_$uuidA.jpg').existsSync(), isFalse);
      expect(enCache('plaga_2_$uuidA.jpg').existsSync(), isTrue);
      expect(descargas, [urlB]);
      expect(img.rutaExacta(urlB), ruta);
    });

    test('si ya está en caché con el mismo nombre no se vuelve a descargar', () async {
      await Directory('${raiz.path}/catalogo_img').create(recursive: true);
      await enCache('enfermedad_1_$uuidB.jpg').writeAsBytes(jpeg(10, 10));
      final img = nueva();
      expect(await img.obtener(urlB), enCache('enfermedad_1_$uuidB.jpg').path);
      expect(descargas, isEmpty);
    });

    test('sin red se ve la copia en caché de esa ficha', () async {
      await Directory('${raiz.path}/catalogo_img').create(recursive: true);
      await enCache('enfermedad_1_$uuidA.jpg').writeAsBytes(jpeg(10, 10));
      servidor = (_) async => throw const SocketException('sin red');
      final img = nueva();
      expect(await img.obtener(urlB), enCache('enfermedad_1_$uuidA.jpg').path);
      // Sin conexión conocida ni siquiera se intenta.
      sanidadSinConexion.value = true;
      descargas.clear();
      expect(await img.obtener(urlB), enCache('enfermedad_1_$uuidA.jpg').path);
      expect(descargas, isEmpty);
    });

    test('sin imagen oficial ni caché: null (se ve el ícono del tipo)', () async {
      final img = nueva();
      expect(await img.obtener(null), isNull);
      servidor = (_) async => throw const SocketException('sin red');
      expect(await img.obtener(urlB), isNull);
    });

    test('una dirección que no es del servidor de Sanidad no se pide con la sesión', () async {
      final img = nueva();
      expect(await img.obtener('https://otro.sitio/foto.jpg'), isNull);
      expect(await img.obtener('/api/v1/catalogo/imagenes/../../secreto.jpg'), isNull);
      expect(descargas, isEmpty);
    });

    test('lo recién subido queda en caché sin descargarlo, y quitar borra la caché de la ficha', () async {
      final img = nueva();
      await img.guardarBytes(urlA, jpeg(5, 5));
      expect(img.rutaExacta(urlA), enCache('enfermedad_1_$uuidA.jpg').path);
      await img.olvidarFicha(TipoCatalogo.enfermedad, 1);
      expect(img.rutaExacta(urlA), isNull);
      expect(enCache('enfermedad_1_$uuidA.jpg').existsSync(), isFalse);
    });

    test('las fotos personales del formato viejo (<clave>~<hora>.jpg) ya no se muestran', () async {
      await Directory('${raiz.path}/catalogo_img').create(recursive: true);
      await enCache('ENFERMEDAD_ANTRACNOSIS~1700000000000.jpg').writeAsBytes(jpeg(10, 10));
      final img = nueva();
      await img.iniciar();
      servidor = (_) async => throw const SocketException('sin red');
      expect(await img.obtener(urlB), isNull);
    });
  });

  group('Compresión de la imagen de la ficha', () {
    Future<Uint8List> comprimir(Uint8List original, CompresorFalso c) async {
      final origen = File('${raiz.path}/original.bin');
      await origen.writeAsBytes(original);
      return nueva(compresor: c).comprimir(origen.path);
    }

    test('una foto horizontal de 4000×3000 queda en 1200 px de lado mayor, calidad 80', () async {
      final c = CompresorFalso();
      final m = medidasJpeg(await comprimir(jpeg(4000, 3000), c))!;
      expect([m.ancho, m.alto].reduce((a, b) => a > b ? a : b), lessThanOrEqualTo(1200));
      expect(m.ancho, 1200);
      expect(c.llamadas.every((l) => l.$2 == 80), isTrue);
    });

    test('vertical (3000×4000) también: el lado mayor es el alto', () async {
      final m = medidasJpeg(await comprimir(jpeg(3000, 4000), CompresorFalso()))!;
      expect(m.alto, lessThanOrEqualTo(1200));
    });

    test('un PNG (sin medidas legibles) se repasa sobre el JPEG hasta quedar ≤ 1200 px', () async {
      final png = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, ...List.filled(50, 1)]);
      final m = medidasJpeg(await comprimir(png, CompresorFalso()))!;
      expect([m.ancho, m.alto].reduce((a, b) => a > b ? a : b), lessThanOrEqualTo(1200));
    });

    test('una foto pequeña no se agranda', () async {
      final m = medidasJpeg(await comprimir(jpeg(640, 480), CompresorFalso()))!;
      expect((m.ancho, m.alto), (640, 480));
    });
  });

  group('CatalogoService: subir, quitar y pedir la imagen con la sesión', () {
    late List<http.Request> peticiones;
    setUp(() {
      FlutterSecureStorage.setMockInitialValues({'access_token': 'tok'});
      peticiones = [];
      ClienteHttp.instancia = MockClient((r) async {
        peticiones.add(r);
        if (r.method == 'POST') {
          return http.Response(jsonEncode({'id': 1, 'tipo': 'ENFERMEDAD', 'codigo': 'ANTRACNOSIS', 'nombreComun': 'Antracnosis', 'imagenUrl': urlA}), 201,
              headers: {'content-type': 'application/json'});
        }
        if (r.method == 'DELETE') return http.Response('', 204);
        if (r.url.path.endsWith('.jpg')) return http.Response.bytes(jpeg(3, 3), 200, headers: {'content-type': 'image/jpeg'});
        return http.Response('{"message":"no"}', 404);
      });
    });
    tearDown(ClienteHttp.cerrar);

    test('subirImagen manda multipart con el campo «archivo» y el Bearer, y devuelve la ficha', () async {
      final f = await CatalogoService.instance.subirImagen('enfermedades', 1, jpeg(10, 10));
      expect(f.imagenUrl, urlA);
      final r = peticiones.single;
      expect(r.method, 'POST');
      expect(r.url.path, endsWith('/api/v1/catalogo/enfermedades/1/imagen'));
      expect(r.headers['Authorization'] ?? r.headers['authorization'], 'Bearer tok');
      expect(r.headers['content-type'], startsWith('multipart/form-data'));
      expect(latin1.decode(r.bodyBytes), contains('name="archivo"'));
    });

    test('quitarImagen usa DELETE y acepta el 204', () async {
      await CatalogoService.instance.quitarImagen('enfermedades', 1);
      expect(peticiones.single.method, 'DELETE');
      expect(peticiones.single.url.path, endsWith('/catalogo/enfermedades/1/imagen'));
    });

    test('descargarImagen pide la ruta del servidor con el Bearer', () async {
      final b = await CatalogoService.instance.descargarImagen(urlA);
      expect(b, jpeg(3, 3));
      expect(peticiones.single.url.path, urlA);
      expect(peticiones.single.headers['Authorization'] ?? peticiones.single.headers['authorization'], 'Bearer tok');
    });

    test('un error del servidor al subir llega como mensaje claro', () async {
      ClienteHttp.instancia = MockClient((_) async => http.Response(jsonEncode({'message': 'El archivo no es una imagen JPEG, PNG o WebP'}), 415));
      expect(() => CatalogoService.instance.subirImagen('enfermedades', 1, jpeg(1, 1)),
          throwsA(isA<CatalogoException>().having((e) => e.message, 'message', contains('JPEG, PNG o WebP'))));
    });
  });

  group('Detalle de la ficha: solo el docente o el administrador ponen la imagen', () {
    setUp(() {
      FlutterSecureStorage.setMockInitialValues({'access_token': 'tok'});
      SharedPreferences.setMockInitialValues({});
      databaseFactory = databaseFactorySqflitePlugin;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('com.tekartik.sqflite'), (c) async {
        switch (c.method) {
          case 'getDatabasesPath':
            return '/tmp';
          case 'openDatabase':
            return 1;
          case 'query':
            return {'columns': <String>[], 'rows': <List<Object?>>[]};
          default:
            return null;
        }
      });
      ClienteHttp.instancia = MockClient((r) async => http.Response('[]', 200, headers: {'content-type': 'application/json'}));
      ImagenLocal.instanciaDePrueba = ImagenLocal(carpeta: () async => raiz, descargar: (_) async => throw const SocketException('sin red'));
    });
    tearDown(() {
      ClienteHttp.cerrar();
      ImagenLocal.instanciaDePrueba = ImagenLocal();
    });

    FichaCatalogo ficha({String? imagenUrl}) =>
        FichaCatalogo(id: 1, tipo: 'ENFERMEDAD', codigo: 'ANTRACNOSIS', nombreComun: 'Antracnosis', imagenUrl: imagenUrl);

    Future<void> abrir(WidgetTester t, {required bool puedeEditar, String? imagenUrl}) async {
      t.view.physicalSize = const Size(400, 800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(
        theme: buildAppTheme(),
        home: CatalogoDetalleScreen(tipo: TipoCatalogo.enfermedad, ficha: ficha(imagenUrl: imagenUrl), puedeEditar: puedeEditar),
      ));
      await t.pump(const Duration(milliseconds: 100));
    }

    testWidgets('al estudiante no se le muestra ni «Toca para agregar una foto» ni el botón de la cámara', (t) async {
      await abrir(t, puedeEditar: false);
      expect(find.textContaining('agregar'), findsNothing);
      expect(find.byIcon(Icons.add_a_photo_outlined), findsNothing);
      expect(find.byTooltip('Imagen'), findsNothing);
    });

    testWidgets('al estudiante tampoco cuando la ficha ya tiene imagen: solo la ve', (t) async {
      await abrir(t, puedeEditar: false, imagenUrl: urlA);
      expect(find.byIcon(Icons.edit_outlined), findsNothing);
      expect(find.byTooltip('Imagen'), findsNothing);
    });

    testWidgets('al docente sí: botón para agregar y menú de imagen', (t) async {
      await abrir(t, puedeEditar: true);
      expect(find.text('Toca para agregar una imagen'), findsOneWidget);
      expect(find.byIcon(Icons.add_a_photo_outlined), findsOneWidget);
      expect(find.byTooltip('Imagen'), findsOneWidget);
      await t.tap(find.byTooltip('Imagen'));
      await t.pumpAndSettle();
      expect(find.text('Agregar imagen'), findsOneWidget);
      expect(find.text('Quitar imagen'), findsNothing); // aún no tiene
    });

    testWidgets('con imagen, el docente ve «Cambiar imagen» y «Quitar imagen»', (t) async {
      await abrir(t, puedeEditar: true, imagenUrl: urlA);
      await t.tap(find.byTooltip('Imagen'));
      await t.pumpAndSettle();
      expect(find.text('Cambiar imagen'), findsOneWidget);
      expect(find.text('Quitar imagen'), findsOneWidget);
    });
  });
}
