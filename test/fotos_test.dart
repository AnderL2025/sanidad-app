import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sanidad_uleam/models/foto_evidencia.dart';
import 'package:sanidad_uleam/models/severidad.dart';
import 'package:sanidad_uleam/models/tarea.dart';
import 'package:sanidad_uleam/models/tipo_afectacion.dart';
import 'package:sanidad_uleam/services/almacenamiento_local.dart';
import 'package:sanidad_uleam/services/auth_service.dart';
import 'package:sanidad_uleam/services/cambios.dart';
import 'package:sanidad_uleam/services/cliente_http.dart';
import 'package:sanidad_uleam/services/cola_sincronizacion.dart';
import 'package:sanidad_uleam/services/erp_service.dart';
import 'package:sanidad_uleam/services/fotos_evidencia.dart';
import 'package:sanidad_uleam/services/sanidad_service.dart';
import 'package:sanidad_uleam/widgets/seccion_fotos.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Cabecera mínima de un JPEG con sus medidas (SOI, APP0, SOF0) y [relleno] bytes para simular el peso.
Uint8List jpeg(int ancho, int alto, {int relleno = 0}) => Uint8List.fromList([
      0xFF, 0xD8, //
      0xFF, 0xE0, 0x00, 0x10, ...List.filled(14, 0),
      0xFF, 0xC0, 0x00, 0x11, 0x08, alto >> 8, alto & 255, ancho >> 8, ancho & 255, 0x03, ...List.filled(9, 0),
      ...List.filled(relleno, 0),
      0xFF, 0xD9,
    ]);

/// Imita a flutter_image_compress: escala por min(ancho/minWidth, alto/minHeight), nunca agranda.
class CompresorFalso {
  final llamadas = <(int lado, int calidad)>[];
  int Function(int calidad) peso = (_) => 300 * 1024;
  Future<Uint8List?> call(String origen, int lado, int calidad) async {
    llamadas.add((lado, calidad));
    final m = medidasJpeg(await File(origen).readAsBytes())!;
    final escala = [1.0, [m.ancho / lado, m.alto / lado].reduce((a, b) => a < b ? a : b)].reduce((a, b) => a > b ? a : b);
    return jpeg((m.ancho / escala).round(), (m.alto / escala).round(), relleno: peso(calidad));
  }
}

/// Backend de Sanidad + ERP + login, falsos. Anota el orden de las peticiones.
class Servidores {
  bool conRed = true;
  int siguienteId = 500;
  final orden = <String>[];
  final fotos = <Map<String, String>>[]; // campos de cada subida al ERP
  int Function(Map<String, String> campos, String token) respuestaFoto = (_, _) => 201;
  String? mensajeFoto; // message del error del ERP (por defecto «error <código>»)
  bool cortarFotoDespuesDeGuardar = false;
  int renovaciones = 0;

  http.Response _json(dynamic d, [int c = 200]) => http.Response.bytes(utf8.encode(jsonEncode(d)), c, headers: {'content-type': 'application/json; charset=utf-8'});

  static Map<String, String> campos(http.Request r) {
    final texto = latin1.decode(r.bodyBytes);
    return {for (final m in RegExp(r'name="(\w+)"\r\n\r\n([^\r]*)\r\n').allMatches(texto)) m.group(1)!: m.group(2)!};
  }

  Future<http.Response> _atender(http.Request r) async {
    if (!conRed) throw const SocketException('sin red');
    final ruta = r.url.path;
    orden.add('${r.method} $ruta');
    if (ruta == '/auth/refresh') {
      renovaciones++;
      return _json({'access_token': 'tok2', 'refresh_token': 'r2'});
    }
    if (r.method == 'GET') return _json([]);
    if (ruta == '/agronomia/evidencias') {
      final c = campos(r);
      fotos.add(c);
      final token = (r.headers['authorization'] ?? r.headers['Authorization'] ?? '').replaceFirst('Bearer ', '');
      final codigo = respuestaFoto(c, token);
      if (cortarFotoDespuesDeGuardar) {
        cortarFotoDespuesDeGuardar = false;
        throw const SocketException('se cortó al responder');
      }
      return _json(codigo < 300 ? {'id': fotos.length, 'uuid': c['uuid']} : {'message': mensajeFoto ?? 'error $codigo'}, codigo);
    }
    final b = r.body.isEmpty ? <String, dynamic>{} : jsonDecode(r.body) as Map<String, dynamic>;
    if (ruta.endsWith('/fitosanitario/afectaciones')) {
      final id = siguienteId++;
      return _json({'id': id, 'evento': {'id': id, 'uuid': b['uuid'], 'tipo_evento': 'DETECCION'}}, 201);
    }
    final m = RegExp(r'afectaciones/(\d+)/(tratamientos|seguimientos)$').firstMatch(ruta);
    if (m != null) {
      final id = siguienteId++;
      return _json({'id': int.parse(m.group(1)!), 'evento': {'id': id, 'uuid': b['uuid'], 'tipo_evento': 'X'}}, 201);
    }
    return _json({'ok': true});
  }

  late final cliente = MockClient(_atender);
  int indice(String prefijo) => orden.indexWhere((o) => o.startsWith(prefijo));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late Servidores srv;
  late SanidadService sanidad;
  late ColaSincronizacion cola;
  late CompresorFalso compresor;
  final local = AlmacenamientoLocal.instance;

  Future<FotoTomada> foto({int ancho = 4000, int alto = 3000}) async {
    final origen = File('${dir.path}/camara_${DateTime.now().microsecondsSinceEpoch}.jpg');
    await origen.writeAsBytes(jpeg(ancho, alto, relleno: 3 * 1024 * 1024));
    return FotosEvidencia.instance.prepararFoto(origen.path, tomadaEn: DateTime(2026, 11, 23, 8, 14, 5));
  }

  Future<ResultadoRegistro> detectar(String localId, {int? tarea}) => sanidad.registrarAfectacion(
        loteId: 1,
        plantaId: 16,
        catalogoId: 2,
        enfermedadId: 'PERFORADOR',
        severidad: Severidad.severa,
        fechaDeteccion: '2026-11-23T13:00:00.000Z',
        observacion: 'frutos perforados',
        enfermedadNombre: 'Perforador',
        codigoLote: 'T001-L1',
        codigoPlanta: 'T001-L1-F03C04',
        tipo: TipoAfectacion.plaga,
        tareaId: tarea,
        localId: localId,
      );

  Future<List<FotoPendiente>> enCola() => local.fotosDe(12);

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({
      'access_token': 'tok',
      'refresh_token': 'r1',
      'usuario_sesion': jsonEncode({'id': 12, 'nombres': 'E', 'apellidos': 'N', 'rol': 'ESTUDIANTE'}),
    });
    SharedPreferences.setMockInitialValues({});
    sanidadSinConexion.value = false;
    dir = await Directory.systemTemp.createTemp('sanidad_fotos_');
    await local.reiniciarParaPruebas('${dir.path}/local.db');
    srv = Servidores();
    ClienteHttp.instancia = srv.cliente;
    compresor = CompresorFalso();
    FotosEvidencia.instanciaDePrueba = FotosEvidencia(compresor: compresor.call, carpeta: () async => dir);
    sanidad = SanidadService();
    cola = ColaSincronizacion(sanidad: sanidad, erp: ErpService());
  });

  group('Reglas del contrato', () {
    test('medidas de un JPEG desde su cabecera', () {
      expect(medidasJpeg(jpeg(4000, 3000)), (ancho: 4000, alto: 3000));
      expect(medidasJpeg(Uint8List.fromList(utf8.encode('no soy una imagen'))), isNull);
    });

    test('el lado mayor queda en 1600 px, vertical u horizontal', () {
      for (final (w, h) in [(4000, 3000), (3000, 4000), (4032, 1960), (1600, 1200), (800, 600)]) {
        final lado = ladoParaComprimir(w, h);
        final escala = [1.0, [w / lado, h / lado].reduce((a, b) => a < b ? a : b)].reduce((a, b) => a > b ? a : b);
        final mayor = ((w > h ? w : h) / escala).round();
        expect(mayor, lessThanOrEqualTo(1600), reason: '$w×$h');
        if ((w > h ? w : h) > 1600) expect(mayor, greaterThan(1590), reason: '$w×$h no debe achicarse de más');
      }
    });

    test('tomada_en en ISO 8601 con la zona', () {
      expect(isoConZona(DateTime(2026, 11, 23, 8, 14, 5)), matches(RegExp(r'^2026-11-23T08:14:05[+-]\d{2}:\d{2}$')));
    });

    test('qué se hace con cada respuesta del ERP', () {
      for (final c in [200, 201]) {
        expect(accionPara(c), AccionFoto.subida);
      }
      for (final c in [404, 429, 401, 500, 502, 503]) {
        expect(accionPara(c), AccionFoto.reintentar, reason: '$c');
      }
      for (final c in [400, 403, 409, 413, 415, 422]) {
        expect(accionPara(c), AccionFoto.rechazada, reason: '$c');
        expect(mensajeRechazoFoto(c), isNot(contains('error $c')), reason: 'mensaje propio en español para $c');
      }
    });

    test('espera creciente: 30 s, 2 min y luego 10 min', () {
      expect(esperaTras(1), const Duration(seconds: 30));
      expect(esperaTras(2), const Duration(minutes: 2));
      expect(esperaTras(3), const Duration(minutes: 10));
      expect(esperaTras(9), const Duration(minutes: 10));
    });

    test('fotos que pide cada evento', () {
      expect(fotosMinimasDelEvento(esDeteccion: true), 1); // toda detección pide al menos una
      expect(fotosMinimasDelEvento(esDeteccion: true, fotosMinimasDeLaLabor: 0), 1);
      expect(fotosMinimasDelEvento(esDeteccion: true, fotosMinimasDeLaLabor: 2), 2);
      expect(fotosMinimasDelEvento(esDeteccion: false), 0); // sin labor son opcionales
      expect(fotosMinimasDelEvento(esDeteccion: false, fotosMinimasDeLaLabor: 1), 1);
    });

    test('la labor trae fotos_minimas de mis-tareas', () {
      expect(TareaSanidad.fromJson({'id': 56, 'lote_id': 1, 'tipo': 'Tratamiento Fitosanitario', 'fotos_minimas': 1}).fotosMinimas, 1);
      expect(TareaSanidad.fromJson({'id': 56, 'lote_id': 1, 'tipo': {'nombre_tarea': 'Tratamiento', 'fotos_minimas': 2}}).fotosMinimas, 2);
      expect(TareaSanidad.fromJson({'id': 56, 'lote_id': 1, 'tipo': 'Tratamiento'}).fotosMinimas, 0);
    });

    // DEF-13 (ronda ERP real): con labor, la app dejaba «Guardar igual» un evento sin la foto mínima; el ERP real no lo
    // frena (solo exige fotos_minimas en Producción). Contrato: no dejar cerrar el evento sin cumplir el mínimo.
    test('DEF-13: con labor y sin el mínimo no se guarda; sin labor solo se avisa', () {
      expect(bloqueoPorFotos(tiene: 0, minimo: 1, conLabor: true), contains('toma 1 foto'));
      expect(bloqueoPorFotos(tiene: 1, minimo: 2, conLabor: true), contains('falta 1'));
      expect(bloqueoPorFotos(tiene: 1, minimo: 1, conLabor: true), isNull);
      expect(bloqueoPorFotos(tiene: 0, minimo: 0, conLabor: true), isNull);
      expect(bloqueoPorFotos(tiene: 0, minimo: 1, conLabor: false), isNull); // fuera de labor: recomendado
      expect(avisoFaltanFotos(tiene: 0, minimo: 1), contains('Puedes guardarlo igual'));
      // La inspección del ERP real llega con fotos_minimas 0: la detección de la labor igual pide 1.
      expect(bloqueoPorFotos(tiene: 0, minimo: fotosMinimasDelEvento(esDeteccion: true, fotosMinimasDeLaLabor: 0), conLabor: true), isNotNull);
    });

    test('id del evento en la respuesta del backend', () {
      expect(idDelEvento({'id': 4, 'evento': {'id': 9}}, uuid: 'u', esDeteccion: false), 9);
      expect(idDelEvento({'id': 4, 'eventos': [{'id': 7, 'uuid': 'otro'}, {'id': 8, 'uuid': 'u'}]}, uuid: 'u', esDeteccion: false), 8);
      expect(idDelEvento({'id': 4}, uuid: 'u', esDeteccion: true), 4); // backend anterior: la detección es su afectación
      expect(idDelEvento({'id': 4}, uuid: 'u', esDeteccion: false), isNull);
    });
  });

  group('Al tomar la foto', () {
    test('comprime a 1600 px y JPEG 80, sin pasar de 600 KB, con su uuid v4', () async {
      final f = await foto();
      expect(compresor.llamadas.first, (1200, 80)); // lado menor para que el mayor quede en 1600
      expect(f.ancho, 1600);
      expect(f.alto, 1200);
      expect(f.bytes, lessThan(600 * 1024));
      expect(f.uuid, matches(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')));
      expect(File(f.ruta).existsSync(), isTrue);
      expect(f.ruta, endsWith('${f.uuid}.jpg'));
    });

    test('si a calidad 80 pesa más de 600 KB, baja la calidad', () async {
      compresor.peso = (c) => c >= 80 ? 700 * 1024 : 400 * 1024;
      final f = await foto();
      expect(compresor.llamadas.map((l) => l.$2), [80, 70]);
      expect(f.bytes, lessThan(600 * 1024));
    });
  });

  group('Cola de fotos', () {
    test('la cola es persistente: sobrevive a cerrar la app', () async {
      final f = await foto();
      await FotosEvidencia.instance.encolar([f], eventoLocalId: SanidadService.nuevoUuid(), descripcion: 'Detección');
      await local.reiniciarParaPruebas('${dir.path}/local.db'); // como abrir la app otra vez
      final l = await enCola();
      expect(l.single.uuid, f.uuid);
      expect(File(l.single.ruta).existsSync(), isTrue);
    });

    test('sin conexión: al reconectar llegan primero el evento y después las 2 fotos', () async {
      final id = SanidadService.nuevoUuid();
      final f1 = await foto();
      final f2 = await foto(ancho: 3000, alto: 4000);
      await FotosEvidencia.instance.encolar([f1, f2], eventoLocalId: id, descripcion: 'Detección');
      srv.conRed = false;
      await detectar(id);
      expect((await enCola()).every((f) => f.eventoId == null), isTrue); // esperan a su evento

      srv.conRed = true;
      await cola.sincronizar();
      final det = srv.indice('POST /api/v1/fitosanitario/afectaciones');
      final subidas = [for (var i = 0; i < srv.orden.length; i++) if (srv.orden[i] == 'POST /agronomia/evidencias') i];
      expect(det, greaterThanOrEqualTo(0));
      expect(subidas.length, 2);
      expect(subidas.every((i) => i > det), isTrue, reason: srv.orden.join('\n'));
      expect(srv.fotos.map((c) => c['afectacion_evento_id']).toSet(), {'500'});
      expect(srv.fotos.map((c) => c['uuid']).toList(), [f1.uuid, f2.uuid]);
      expect(srv.fotos.every((c) => RegExp(r'[+-]\d{2}:\d{2}$').hasMatch(c['tomada_en']!)), isTrue);
      expect(await enCola(), isEmpty); // 201: se borran del teléfono
      expect(File(f1.ruta).existsSync() || File(f2.ruta).existsSync(), isFalse);
    });

    test('con conexión: la detección se guarda y su foto sube después, con el id del evento', () async {
      final id = SanidadService.nuevoUuid();
      final f = await foto();
      await FotosEvidencia.instance.encolar([f], eventoLocalId: id);
      final r = await detectar(id);
      expect(r, ResultadoRegistro.enviado);
      await FotosEvidencia.instance.enSegundoPlano;
      expect(srv.indice('POST /api/v1/fitosanitario/afectaciones'), lessThan(srv.indice('POST /agronomia/evidencias')));
      expect(srv.fotos.single['afectacion_evento_id'], '500');
      expect(await enCola(), isEmpty);
    });

    test('ERP apagado o sin la v13 (503): la detección se registra igual y la foto queda en cola', () async {
      srv.respuestaFoto = (_, _) => 503;
      final id = SanidadService.nuevoUuid();
      await FotosEvidencia.instance.encolar([await foto()], eventoLocalId: id);
      expect(await detectar(id), ResultadoRegistro.enviado);
      await FotosEvidencia.instance.enSegundoPlano;
      final f = (await enCola()).single;
      expect(f.estado, EstadoFoto.pendiente);
      expect(f.eventoId, 500);
      expect(File(f.ruta).existsSync(), isTrue);
      // DEF-14: el contrato pide AVISAR el 503 (no es error del estudiante); antes solo se reintentaba en silencio.
      expect(f.error, contains('todavía no recibe fotos')); // MSG-01: antes nombraba la «versión de fotos (v13)» del ERP
    });

    test('404 (el evento aún no llega al ERP): queda en cola, espera 30 s y se reintenta', () async {
      srv.respuestaFoto = (_, _) => 404;
      final id = SanidadService.nuevoUuid();
      await FotosEvidencia.instance.encolar([await foto()], eventoLocalId: id);
      await local.asignarEventoAFotos(id, 77);
      await FotosEvidencia.instance.subir();
      var f = (await enCola()).single;
      expect(f.estado, EstadoFoto.pendiente);
      expect(f.proximoIntento!.difference(DateTime.now()).inSeconds, inInclusiveRange(25, 31));

      await FotosEvidencia.instance.subir(); // antes de tiempo: no se intenta
      expect(srv.fotos.length, 1);

      srv.respuestaFoto = (_, _) => 201;
      await FotosEvidencia.instance.subir(forzar: true); // al volver la conexión
      expect(srv.fotos.length, 2);
      expect(srv.fotos[0]['uuid'], srv.fotos[1]['uuid']); // el mismo uuid: el ERP no la duplica
      expect(await enCola(), isEmpty);
    });

    test('429: espera y reintenta, con la espera creciente', () async {
      srv.respuestaFoto = (_, _) => 429;
      final id = SanidadService.nuevoUuid();
      await FotosEvidencia.instance.encolar([await foto()], eventoLocalId: id);
      await local.asignarEventoAFotos(id, 77);
      await FotosEvidencia.instance.subir();
      await FotosEvidencia.instance.subir(forzar: true);
      final f = (await enCola()).single;
      expect(f.intentos, 2);
      expect(f.proximoIntento!.difference(DateTime.now()).inSeconds, inInclusiveRange(110, 121)); // 2 min
    });

    test('DEF-20: 403 por contraseña temporal no es «registro de otra persona»: la foto espera y se pide cambiarla', () async {
      srv.respuestaFoto = (_, _) => 403;
      srv.mensajeFoto = 'Debes cambiar tu contraseña temporal antes de usar el sistema';
      final id = SanidadService.nuevoUuid();
      await FotosEvidencia.instance.encolar([await foto()], eventoLocalId: id, descripcion: 'Detección');
      await local.asignarEventoAFotos(id, 77);
      await FotosEvidencia.instance.subir();
      final f = (await enCola()).single;
      expect(f.estado, EstadoFoto.pendiente, reason: 'cuando cambie la contraseña tiene que subir');
      expect(await AuthService.instance.debeCambiarClave(), isTrue);
    });

    for (final codigo in [400, 403, 409, 413, 415, 422]) {
      test('$codigo: no se reintenta, se avisa en español y sale de la cola (el archivo no se borra)', () async {
        srv.respuestaFoto = (_, _) => codigo;
        final id = SanidadService.nuevoUuid();
        await FotosEvidencia.instance.encolar([await foto()], eventoLocalId: id, descripcion: 'Detección · F3 · C4');
        await local.asignarEventoAFotos(id, 77);
        await FotosEvidencia.instance.subir();
        final f = (await enCola()).single;
        expect(f.estado, EstadoFoto.rechazada);
        expect(f.error, mensajeRechazoFoto(codigo));
        expect(FotosEvidencia.instance.ultimoRechazo.value, contains('Detección · F3 · C4'));
        expect(File(f.ruta).existsSync(), isTrue); // solo con 200 o 201 se borra
        await FotosEvidencia.instance.subir(forzar: true);
        expect(srv.fotos.length, 1, reason: 'no se reintenta');
        expect(await local.contarFotos(12), 0, reason: 'ya no está por subir');
      });
    }

    test('401: renueva la sesión con el refresh y reintenta una sola vez', () async {
      srv.respuestaFoto = (_, token) => token == 'tok2' ? 201 : 401;
      final id = SanidadService.nuevoUuid();
      await FotosEvidencia.instance.encolar([await foto()], eventoLocalId: id);
      await local.asignarEventoAFotos(id, 77);
      await FotosEvidencia.instance.subir();
      expect(srv.renovaciones, 1);
      expect(srv.fotos.length, 2);
      expect(await enCola(), isEmpty);
    });

    test('se cortó la respuesta: al reintentar va el mismo uuid y con el 200 se borra', () async {
      final id = SanidadService.nuevoUuid();
      await FotosEvidencia.instance.encolar([await foto()], eventoLocalId: id);
      await local.asignarEventoAFotos(id, 77);
      srv.cortarFotoDespuesDeGuardar = true;
      await FotosEvidencia.instance.subir();
      expect((await enCola()).single.estado, EstadoFoto.pendiente);
      srv.respuestaFoto = (_, _) => 200; // el ERP ya la tenía
      await FotosEvidencia.instance.subir(forzar: true);
      expect(srv.fotos[0]['uuid'], srv.fotos[1]['uuid']);
      expect(await enCola(), isEmpty);
    });

    test('finalizar una labor: primero el evento, después sus fotos y al final finalizar', () async {
      final tarea = TareaSanidad.fromJson({'id': 39, 'lote_id': 1, 'tipo': 'Inspeccion Fitosanitaria', 'fotos_minimas': 1});
      final id = SanidadService.nuevoUuid();
      await FotosEvidencia.instance.encolar([await foto()], eventoLocalId: id, tareaId: 39);
      srv.conRed = false;
      await detectar(id, tarea: 39);
      await sanidad.encolarFinalizar(tarea);
      srv.conRed = true;
      await cola.sincronizar();
      final det = srv.indice('POST /api/v1/fitosanitario/afectaciones');
      final subida = srv.indice('POST /agronomia/evidencias');
      final fin = srv.indice('PATCH /agronomia/tareas/39/estado');
      expect(det < subida && subida < fin, isTrue, reason: srv.orden.join('\n'));
    });

    test('descartar un evento de la cola borra sus fotos del teléfono', () async {
      final id = SanidadService.nuevoUuid();
      final f = await foto();
      await FotosEvidencia.instance.encolar([f], eventoLocalId: id);
      await FotosEvidencia.instance.quitarDeEventos([id]);
      expect(await enCola(), isEmpty);
      expect(File(f.ruta).existsSync(), isFalse);
    });

    test('el evento rechazado por el servidor devuelve sus fotos al formulario', () async {
      final control = FotosFormulario();
      final id = SanidadService.nuevoUuid();
      control.fotos.add(await foto());
      await control.encolar(eventoLocalId: id);
      expect((await enCola()).length, 1);
      await control.devolver();
      expect(await enCola(), isEmpty);
      expect(File(control.fotos.single.ruta).existsSync(), isTrue); // sigue en el formulario
    });
  });

  group('Sección de fotos (accesibilidad)', () {
    testWidgets('botón de cámara, contador y miniaturas con etiqueta; zonas de 48 × 48', (t) async {
      final servicio = _FotosFalsas(dir);
      final control = FotosFormulario(servicio: servicio);
      final semantica = t.ensureSemantics();
      await t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: SeccionFotos(control: control, minimo: 1)))));
      expect(find.text('Fotos: 0 de 1'), findsOneWidget);
      expect(find.bySemanticsLabel('Fotos de evidencia: 0 de 1, falta 1'), findsOneWidget);
      expect(find.bySemanticsLabel('Tomar foto de evidencia con la cámara'), findsOneWidget);
      expect(t.getSize(find.byType(OutlinedButton)).height, greaterThanOrEqualTo(48));

      await t.runAsync(() => control.tomar());
      await t.pumpAndSettle();
      expect(find.text('Fotos: 1 de 1'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp(r'^Foto 1 de la evidencia')), findsOneWidget);
      final quitar = find.bySemanticsLabel('Quitar la foto 1');
      expect(quitar, findsOneWidget);
      final b = t.getSize(find.byType(IconButton));
      expect(b.width >= 48 && b.height >= 48, isTrue);

      await t.tap(find.byType(IconButton));
      await t.pumpAndSettle();
      expect(find.text('Fotos: 0 de 1'), findsOneWidget);
      semantica.dispose();
    });

    testWidgets('sin labor y fuera de una detección las fotos son opcionales', (t) async {
      await t.pumpWidget(MaterialApp(home: Scaffold(body: SeccionFotos(control: FotosFormulario(servicio: _FotosFalsas(dir)), minimo: 0))));
      expect(find.text('Fotos: 0 (opcionales)'), findsOneWidget);
    });
  });
}

/// Cámara falsa: devuelve una foto ya comprimida sin abrir nada.
class _FotosFalsas extends FotosEvidencia {
  _FotosFalsas(this.dir) : super(carpeta: () async => dir);
  final Directory dir;
  @override
  Future<FotoTomada?> tomarFoto() async {
    final uuid = SanidadService.nuevoUuid();
    final f = File('${dir.path}/$uuid.jpg')..writeAsBytesSync(jpeg(1600, 1200, relleno: 1000));
    return FotoTomada(uuid: uuid, ruta: f.path, tomadaEn: isoConZona(DateTime.now()), bytes: f.lengthSync());
  }

  @override
  Future<void> descartarTomada(FotoTomada f) async {}
}
