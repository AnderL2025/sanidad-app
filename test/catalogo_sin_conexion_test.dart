import 'dart:convert';
import 'dart:io';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sanidad_uleam/models/tipo_afectacion.dart';
import 'package:sanidad_uleam/services/almacenamiento_local.dart';
import 'package:sanidad_uleam/services/api_client.dart';
import 'package:sanidad_uleam/services/cambios.dart';
import 'package:sanidad_uleam/services/catalogo_service.dart';
import 'package:sanidad_uleam/services/cliente_http.dart';
import 'package:sanidad_uleam/services/sanidad_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// DEF-24 (pruebas en teléfono del 06/12): sin red el formulario de registro no cargaba el catálogo y, como la
/// enfermedad es obligatoria, no se podía registrar nada sin conexión.
const _enfermedades = [
  {'id': 1, 'codigo': 'ANTRACNOSIS', 'nombreComun': 'Antracnosis', 'nombreCientifico': 'Colletotrichum gloeosporioides', 'nivelImportancia': 'Muy alto', 'tipo': 'ENFERMEDAD'},
  {'id': 2, 'codigo': 'PUDRICION_RAIZ', 'nombreComun': 'Pudrición de raíz', 'nombreCientifico': 'Phytophthora sp.', 'nivelImportancia': 'Alto', 'tipo': 'ENFERMEDAD'},
];
const _plagas = [
  {'id': 9, 'codigo': 'PERFORADOR_FRUTO', 'nombreComun': 'Perforador del fruto', 'nombreCientifico': 'Cerconota anonella', 'nivelImportancia': 'Muy alto', 'tipo': 'PLAGA'},
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late String ruta;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({'access_token': 'tok', 'usuario_sesion': jsonEncode({'id': 12, 'nombres': 'E', 'apellidos': 'N', 'rol': 'ESTUDIANTE'})});
    SharedPreferences.setMockInitialValues({});
    datosLocalesDesde.value = null;
    sanidadSinConexion.value = false;
    dir = await Directory.systemTemp.createTemp('sanidad_cat_');
    ruta = '${dir.path}/local.db';
    await AlmacenamientoLocal.instance.reiniciarParaPruebas(ruta);
  });

  tearDown(() async {
    await AlmacenamientoLocal.instance.reiniciarParaPruebas(ruta);
    await dir.delete(recursive: true);
  });

  http.Response json(Object o) => http.Response.bytes(utf8.encode(jsonEncode(o)), 200, headers: {'content-type': 'application/json; charset=utf-8'});

  ({SanidadService servicio, void Function(bool) red, int Function() peticiones}) armar() {
    var conRed = true;
    var n = 0;
    final s = SanidadService(cliente: ApiClient(cliente: MockClient((req) async {
      n++;
      if (!conRed) throw const SocketException('sin red');
      return json(req.url.path.endsWith('/plagas') ? _plagas : _enfermedades);
    })));
    return (servicio: s, red: (v) => conRed = v, peticiones: () => n);
  }

  group('DEF-24 · catálogo sin conexión', () {
    test('descargado una vez con red, sin red se lee de la copia local y se indica desde cuándo', () async {
      final a = armar();
      expect((await a.servicio.obtenerCatalogo(TipoAfectacion.enfermedad)).map((e) => e.nombreComun), ['Antracnosis', 'Pudrición de raíz']);
      expect(datosLocalesDesde.value, isNull);
      a.red(false);
      final local = await a.servicio.obtenerCatalogo(TipoAfectacion.enfermedad);
      expect(local.map((e) => e.catalogoId), [1, 2]);
      expect(local.first.id, 'ANTRACNOSIS');
      expect(local.first.nombreCientifico, 'Colletotrichum gloeosporioides');
      expect(local.first.nivelImportancia, 'Muy alto');
      expect(datosLocalesDesde.value, isNotNull); // «Datos del …»
    });

    test('enfermedades y plagas se guardan por separado', () async {
      final a = armar();
      await a.servicio.obtenerCatalogo(TipoAfectacion.enfermedad);
      await a.servicio.obtenerCatalogo(TipoAfectacion.plaga);
      a.red(false);
      expect((await a.servicio.obtenerCatalogo(TipoAfectacion.plaga)).single.nombreComun, 'Perforador del fruto');
      expect(await a.servicio.obtenerCatalogo(TipoAfectacion.enfermedad), hasLength(2));
    });

    test('si ya se sabe que no hay conexión, no espera al servidor', () async {
      final a = armar();
      await a.servicio.obtenerCatalogo(TipoAfectacion.enfermedad);
      sanidadSinConexion.value = true;
      final antes = a.peticiones();
      expect(await a.servicio.obtenerCatalogo(TipoAfectacion.enfermedad), hasLength(2));
      expect(a.peticiones(), antes);
    });

    test('sin copia local el mensaje pide conectarse una primera vez', () async {
      final a = armar();
      a.red(false);
      try {
        await a.servicio.obtenerCatalogo(TipoAfectacion.enfermedad);
        fail('debía fallar');
      } catch (e) {
        expect(textoErrorConsulta(e), contains('conectarte a internet una primera vez'));
      }
    });

    test('la copia del catálogo no se borra al cerrar sesión (no es un dato personal)', () async {
      final a = armar();
      await a.servicio.obtenerCatalogo(TipoAfectacion.enfermedad);
      await AlmacenamientoLocal.instance.limpiarCache();
      a.red(false);
      expect(await a.servicio.obtenerCatalogo(TipoAfectacion.enfermedad), hasLength(2));
    });

    test('lo que descargó la precarga o la Base de conocimiento sirve al formulario sin red (el caso del teléfono)', () async {
      var conRed = true;
      ClienteHttp.instancia = MockClient((req) async {
        if (!conRed) throw const SocketException('sin red');
        return json(req.url.path.endsWith('/plagas') ? _plagas : req.url.path.endsWith('/tratamientos') ? const [] : _enfermedades);
      });
      await CatalogoService.instance.conteos(); // es lo que hace la precarga al abrir la app
      conRed = false;
      final s = SanidadService(cliente: ApiClient(cliente: MockClient((_) async => throw const SocketException('sin red'))));
      expect(await s.obtenerCatalogo(TipoAfectacion.enfermedad), hasLength(2));
      expect((await s.obtenerCatalogo(TipoAfectacion.plaga)).single.catalogoId, 9);
      ClienteHttp.cerrar();
    });

    test('una descarga nueva reemplaza la anterior (una ficha retirada deja de ofrecerse)', () async {
      var lista = _enfermedades;
      var conRed = true;
      final s = SanidadService(cliente: ApiClient(cliente: MockClient((_) async {
        if (!conRed) throw const SocketException('sin red');
        return json(lista);
      })));
      await s.obtenerCatalogo(TipoAfectacion.enfermedad);
      lista = [_enfermedades.first];
      await s.obtenerCatalogo(TipoAfectacion.enfermedad);
      conRed = false;
      expect(await s.obtenerCatalogo(TipoAfectacion.enfermedad), hasLength(1));
    });
  });
}
