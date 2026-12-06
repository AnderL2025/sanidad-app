import 'dart:convert';
import 'dart:io';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sanidad_uleam/services/almacenamiento_local.dart';
import 'package:sanidad_uleam/services/api_client.dart';
import 'package:sanidad_uleam/services/cambios.dart';
import 'package:sanidad_uleam/services/sanidad_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Esquema tal como quedó en la versión 3, la que tienen los teléfonos con la app antigua.
Future<void> crearBaseV3(String ruta) async {
  final db = await databaseFactoryFfi.openDatabase(
    ruta,
    options: OpenDatabaseOptions(
      version: 3,
      onCreate: (db, _) async {
        await db.execute('''
          CREATE TABLE registros_pendientes (
            local_id TEXT PRIMARY KEY, usuario_id INTEGER NOT NULL, lote_id INTEGER NOT NULL, planta_id INTEGER NOT NULL,
            enfermedad_id TEXT NOT NULL, enfermedad_nombre TEXT NOT NULL, codigo_lote TEXT NOT NULL, codigo_planta TEXT NOT NULL,
            fecha_deteccion TEXT NOT NULL, observacion TEXT NOT NULL, creado_en TEXT NOT NULL, error TEXT,
            tipo TEXT NOT NULL DEFAULT 'ENFERMEDAD', severidad TEXT NOT NULL DEFAULT 'MODERADA', catalogo_id INTEGER NOT NULL DEFAULT 0
          )''');
        await db.execute('''
          CREATE TABLE registros_enfermedad (
            registro_id INTEGER PRIMARY KEY, lote_id INTEGER NOT NULL, planta_id INTEGER, fecha_deteccion TEXT,
            datos TEXT NOT NULL, tipo TEXT NOT NULL DEFAULT 'ENFERMEDAD'
          )''');
        await db.execute('CREATE INDEX ix_reg_planta ON registros_enfermedad (planta_id)');
        await db.execute('CREATE INDEX ix_reg_lote ON registros_enfermedad (lote_id)');
        await db.execute('CREATE TABLE cache_get (ruta TEXT PRIMARY KEY, cuerpo TEXT NOT NULL)');
      },
    ),
  );
  await db.insert('registros_pendientes', {
    'local_id': 'viejo-1', 'usuario_id': 12, 'lote_id': 1, 'planta_id': 16, 'enfermedad_id': 'ANTRACNOSIS',
    'enfermedad_nombre': 'Antracnosis', 'codigo_lote': 'T001-L1', 'codigo_planta': 'T001-L1-F03C04',
    'fecha_deteccion': '2026-10-20T17:00:00.000Z', 'observacion': 'hallazgo sin enviar', 'creado_en': '2026-10-20T17:00:00.000Z',
    'tipo': 'ENFERMEDAD', 'severidad': 'SEVERA', 'catalogo_id': 1,
  });
  await db.insert('cache_get', {'ruta': '/lotes', 'cuerpo': '[]'});
  await db.close();
}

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
    dir = await Directory.systemTemp.createTemp('sanidad_');
    ruta = '${dir.path}/local.db';
    await AlmacenamientoLocal.instance.reiniciarParaPruebas(ruta);
  });

  tearDown(() async {
    await AlmacenamientoLocal.instance.reiniciarParaPruebas(ruta);
    await dir.delete(recursive: true);
  });

  group('migración desde la versión 3', () {
    test('conserva el pendiente sin enviar y la caché, y agrega las columnas nuevas', () async {
      await crearBaseV3(ruta);
      final p = await AlmacenamientoLocal.instance.pendientesDe(12);
      expect(p, hasLength(1));
      expect(p.single.localId, 'viejo-1');
      expect(p.single.observacion, 'hallazgo sin enviar');
      expect(p.single.severidad, 'SEVERA');
      expect(p.single.tareaId, isNull);
      expect(await AlmacenamientoLocal.instance.leerCache('/lotes'), '[]');
      expect((await AlmacenamientoLocal.instance.leerCacheConFecha('/lotes'))!.fecha, isNull);

      final db = await databaseFactoryFfi.openDatabase(ruta, options: OpenDatabaseOptions(readOnly: true));
      expect(await db.getVersion(), AlmacenamientoLocal.versionBase);
      await db.close();
    });

    test('una base nueva queda igual que una migrada', () async {
      Future<Map<String, List<String>>> columnas(String r) async {
        final db = await databaseFactoryFfi.openDatabase(r, options: OpenDatabaseOptions(readOnly: true));
        final o = <String, List<String>>{};
        for (final t in ['registros_pendientes', 'registros_enfermedad', 'cache_get', 'fotos_pendientes', 'catalogo_local']) {
          o[t] = (await db.rawQuery('PRAGMA table_info($t)')).map((c) => c['name'] as String).toList()..sort();
        }
        await db.close();
        return o;
      }

      await AlmacenamientoLocal.instance.contarPendientes(12);
      final nueva = await columnas(ruta);
      await AlmacenamientoLocal.instance.reiniciarParaPruebas('$ruta.v3');
      await crearBaseV3('$ruta.v3');
      await AlmacenamientoLocal.instance.contarPendientes(12);
      expect(await columnas('$ruta.v3'), nueva);
    });
  });

  group('datos sin conexión', () {
    test('sin red se lee lo guardado y se indica desde cuándo', () async {
      var conRed = true;
      final api = ApiClient(cliente: MockClient((_) async {
        if (!conRed) throw const SocketException('sin red');
        return http.Response('[{"id":1}]', 200);
      }));
      expect(await api.get('/lotes'), [{'id': 1}]);
      expect(datosLocalesDesde.value, isNull);
      conRed = false;
      expect(await api.get('/lotes'), [{'id': 1}]);
      expect(datosLocalesDesde.value, isNotNull);
      conRed = true;
      await api.alcanzable(); // la revisión periódica del inicio detecta que volvió
      await api.get('/lotes');
      expect(datosLocalesDesde.value, isNull);
    });

    test('si ya se sabe que no hay conexión no espera al servidor, y se recupera solo', () async {
      var peticiones = 0;
      var conRed = true;
      final api = ApiClient(cliente: MockClient((_) async {
        peticiones++;
        if (!conRed) throw const SocketException('sin red');
        return http.Response('[1]', 200);
      }));
      await api.get('/lotes');
      conRed = false;
      await api.get('/lotes'); // falla, cae a lo guardado y anota que no hay conexión
      expect(sanidadSinConexion.value, isTrue);
      final antes = peticiones;
      expect(await api.get('/lotes'), [1]);
      expect(peticiones, antes); // directo a lo guardado
      conRed = true;
      expect(await api.alcanzable(), isTrue); // la revisión periódica del inicio
      expect(sanidadSinConexion.value, isFalse);
      await api.get('/lotes');
      expect(peticiones, antes + 2);
      expect(datosLocalesDesde.value, isNull);
    });

    test('las lecturas esperan como máximo 5 segundos; los envíos, 15', () {
      expect(ApiClient.esperaLectura, const Duration(seconds: 5));
      expect(ApiClient.esperaEnvio, const Duration(seconds: 15));
    });

    test('el sistema de tareas caído no marca a Sanidad sin conexión', () async {
      final erp = ApiClient.erp(cliente: MockClient((_) async => throw const SocketException('sin red')));
      await expectLater(erp.get('/mis-tareas', usarCache: false), throwsA(isA<SocketException>()));
      expect(sanidadSinConexion.value, isFalse);
    });

    test('un 503 también usa lo guardado', () async {
      var codigo = 200;
      final api = ApiClient(cliente: MockClient((_) async => http.Response('[]', codigo)));
      await api.get('/x');
      codigo = 503;
      expect(await api.get('/x'), isEmpty);
    });

    test('sin red y sin nada guardado el error es entendible', () async {
      final api = ApiClient(cliente: MockClient((_) async => throw const SocketException('Failed host lookup')));
      try {
        await api.get('/nunca');
        fail('debía fallar');
      } catch (e) {
        expect(textoErrorConsulta(e), contains('aún no está guardada'));
      }
    });

    test('el historial de un lote visitado se abre sin red, con sus eventos', () async {
      var conRed = true;
      final servicio = SanidadService(cliente: ApiClient(cliente: MockClient((_) async {
        if (!conRed) throw const SocketException('sin red');
        return http.Response.bytes(utf8.encode(jsonEncode([
          {
            'id': 4, 'lote_id': 1, 'planta_id': 16, 'tipo': 'PLAGA', 'nombre': 'Perforador', 'estado': 'EN_SEGUIMIENTO', 'fecha_deteccion': '2026-10-14T17:00:00.000Z',
            'eventos': [
              {'id': 7, 'tipo_evento': 'TRATAMIENTO', 'tarea_id': 56, 'insumo': 'Insecticida', 'dosis': 2.5, 'dosis_unidad': 'g/L', 'fecha': '2026-10-20T17:00:00.000Z'},
            ],
          },
        ])), 200, headers: {'content-type': 'application/json; charset=utf-8'});
      })));
      await servicio.obtenerHistorialPorLote(1);
      conRed = false;
      final r = await servicio.obtenerHistorialPorLote(1);
      expect(r.single.enfermedad, 'Perforador');
      expect(r.single.estado, 'EN_SEGUIMIENTO');
      expect(r.single.eventos.single.insumo, 'Insecticida');
      expect(r.single.eventoDeTarea(56, tipo: 'TRATAMIENTO'), isNotNull);
      expect((await servicio.obtenerHistorialPorPlanta(16, loteId: 1)).single.registroId, 4);
      expect(await servicio.obtenerHistorialPorPlanta(20, loteId: 1), isEmpty); // planta sin registros del lote descargado
      expect(datosLocalesDesde.value, isNotNull);
      await expectLater(servicio.obtenerHistorialPorPlanta(99, loteId: 7), throwsA(isA<SocketException>())); // lote nunca visto
    });
  });
}
