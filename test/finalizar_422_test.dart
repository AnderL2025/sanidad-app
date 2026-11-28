import 'dart:convert';
import 'dart:io';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sanidad_uleam/models/afectacion_enfermedad.dart';
import 'package:sanidad_uleam/models/foto_evidencia.dart';
import 'package:sanidad_uleam/models/registro_pendiente.dart';
import 'package:sanidad_uleam/models/tarea.dart';
import 'package:sanidad_uleam/services/almacenamiento_local.dart';
import 'package:sanidad_uleam/services/api_client.dart';
import 'package:sanidad_uleam/services/cambios.dart';
import 'package:sanidad_uleam/services/cliente_http.dart';
import 'package:sanidad_uleam/services/cola_sincronizacion.dart';
import 'package:sanidad_uleam/services/erp_service.dart';
import 'package:sanidad_uleam/services/sanidad_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// DEF-18 (28/11/2026): el ERP `cadbc2f` no deja finalizar una labor de Sanidad sin las fotos mínimas de su tipo y
/// responde 422 `{message, tarea_id, tiene, minimo}`. Antes la app relanzaba el 422 y el estudiante veía un error sin
/// explicación. DEF-19: la app no leía `fotos_faltantes` de la tarea.
http.Response faltanFotos({int tiene = 0, int minimo = 1}) => http.Response.bytes(
      utf8.encode(jsonEncode({'message': 'Faltan fotos de evidencia', 'tarea_id': 56, 'tiene': tiene, 'minimo': minimo})),
      422,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('DEF-18: 422 al finalizar (servicio)', () {
    setUp(() => FlutterSecureStorage.setMockInitialValues({'access_token': 'tok'}));
    ErpService conServidor(http.Response Function(http.Request r) responde, {int enCola = 0, List<String>? rutas}) => ErpService(
          cliente: ApiClient.erp(cliente: MockClient((r) async {
            rutas?.add('${r.method} ${r.url.path}');
            return responde(r);
          })),
          fotosPorSubirDeLabor: (_) async => enCola,
        );

    test('con la foto todavía en la cola: no es un error del estudiante, la labor se cierra después', () async {
      final rutas = <String>[];
      final erp = conServidor((r) => faltanFotos(), enCola: 1, rutas: rutas);
      await expectLater(
        erp.finalizarTarea(56),
        throwsA(isA<FinalizarEsperaFotos>()
            .having((e) => e.message, 'mensaje', 'La labor se cerrará cuando termine de enviarse la foto.')
            .having((e) => e.fotosEnCola, 'en cola', 1)),
      );
      expect(rutas, ['PATCH /agronomia/tareas/56/estado'], reason: 'un 422 no es «ya estaba finalizada»: no se consulta el estado');
    });

    test('con varias fotos en la cola el aviso va en plural', () async {
      final erp = conServidor((r) => faltanFotos(minimo: 2), enCola: 2);
      await expectLater(erp.finalizarTarea(56),
          throwsA(isA<FinalizarEsperaFotos>().having((e) => e.message, 'mensaje', 'La labor se cerrará cuando terminen de enviarse las 2 fotos.')));
    });

    test('sin fotos en la cola: faltan de verdad y se dice cuántas (tiene y minimo de la respuesta)', () async {
      final erp = conServidor((r) => faltanFotos(tiene: 0, minimo: 1));
      await expectLater(
        erp.finalizarTarea(56),
        throwsA(isA<FaltanFotosLabor>()
            .having((e) => e.faltan, 'faltan', 1)
            .having((e) => e.statusCode, 'código', 422)
            .having((e) => e.message, 'mensaje', 'Falta 1 foto de evidencia para cerrar esta labor.')),
      );
      final erp3 = conServidor((r) => faltanFotos(tiene: 1, minimo: 3));
      await expectLater(erp3.finalizarTarea(56),
          throwsA(isA<FaltanFotosLabor>().having((e) => e.message, 'mensaje', 'Faltan 2 fotos de evidencia para cerrar esta labor.')));
    });

    test('un 422 sin tiene/minimo igual explica qué falta', () async {
      final erp = conServidor((r) => http.Response(jsonEncode({'message': 'Faltan fotos de evidencia'}), 422));
      await expectLater(erp.finalizarTarea(56),
          throwsA(isA<FaltanFotosLabor>().having((e) => e.message, 'mensaje', 'Faltan fotos de evidencia para cerrar esta labor.')));
    });

    test('el mensaje que ve el estudiante dentro de una labor es el de las fotos, no uno genérico', () {
      expect(textoErrorEnvioLabor(FaltanFotosLabor(tiene: 0, minimo: 1)), 'Falta 1 foto de evidencia para cerrar esta labor.');
      expect(ApiClient.esReintentable(FinalizarEsperaFotos(1)), isFalse, reason: 'se trata aparte: va a la cola sin marcar error');
    });
  });

  group('DEF-19: fotos_faltantes de la tarea', () {
    setUp(() => FlutterSecureStorage.setMockInitialValues({'access_token': 'tok'}));
    test('se lee de mis-tareas y de GET /tareas/:id', () {
      final t = TareaSanidad.fromJson({'id': 56, 'lote_id': 1, 'tipo': 'Tratamiento Fitosanitario', 'fotos_minimas': 1, 'fotos_faltantes': 1});
      expect(t.fotosFaltantes, 1);
      expect(TareaSanidad.fromJson({'id': 56, 'lote_id': 1, 'tipo': 'x'}).fotosFaltantes, isNull, reason: 'un ERP anterior no lo manda');
    });

    test('las fotos que esperan en el teléfono cuentan como en camino', () {
      expect(fotosQueFaltanParaCerrar(faltantesErp: 1, enCola: 0), 1);
      expect(fotosQueFaltanParaCerrar(faltantesErp: 1, enCola: 1), 0);
      expect(fotosQueFaltanParaCerrar(faltantesErp: 2, enCola: 1), 1);
      expect(fotosQueFaltanParaCerrar(faltantesErp: null, enCola: 0), 0, reason: 'sin el dato no se bloquea: decide el ERP');
    });

    test('aviso antes de ofrecer Finalizar', () {
      expect(avisoFotosLabor(0), isNull);
      expect(avisoFotosLabor(1), 'Falta 1 foto de evidencia para cerrar esta labor.');
      expect(avisoFotosLabor(3), 'Faltan 3 fotos de evidencia para cerrar esta labor.');
    });

    test('ErpService.fotosFaltantes pide la tarea sin caché y lee el campo', () async {
      final erp = ErpService(
        cliente: ApiClient.erp(cliente: MockClient((r) async => http.Response(jsonEncode({'id': 56, 'estado': 'EN_PROCESO', 'fotos_faltantes': 1}), 200))),
        fotosPorSubirDeLabor: (_) async => 0,
      );
      expect(await erp.fotosFaltantes(56), 1);
    });
  });

  group('DEF-18: 422 en la cola y en el flujo del tratamiento', () {
    late Directory dir;
    late http.Response Function(http.Request r) responde;
    final local = AlmacenamientoLocal.instance;
    final tarea56 = TareaSanidad.fromJson({'id': 56, 'lote_id': 1, 'tipo': 'Tratamiento Fitosanitario', 'plantas': [{'id': 16}]});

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
      dir = await Directory.systemTemp.createTemp('sanidad_422_');
      await local.reiniciarParaPruebas('${dir.path}/local.db');
      responde = (r) => faltanFotos();
      ClienteHttp.instancia = MockClient((r) async {
        if (r.url.path.endsWith('/evidencias')) return http.Response('{}', 503); // el ERP aún no recibe la foto
        if (r.method == 'PATCH') return responde(r);
        return http.Response(jsonEncode({'id': 900, 'evento': {'id': 900}}), 201);
      });
    });

    tearDown(() async {
      await local.reiniciarParaPruebas('${dir.path}/fin.db');
      await dir.delete(recursive: true);
    });

    Future<void> fotoEnCola({int tareaId = 56}) async {
      final archivo = File('${dir.path}/f.jpg')..writeAsBytesSync([0xFF, 0xD8, 0xFF, 0xD9]);
      await local.agregarFotos([
        FotoPendiente(uuid: SanidadService.nuevoUuid(), usuarioId: 12, ruta: archivo.path, eventoLocalId: 'ev-1', eventoId: 900, tomadaEn: '2026-11-28T08:00:00-05:00', tareaId: tareaId),
      ]);
    }

    test('cola: con la foto aún sin subir, finalizar queda pendiente (no «con problema») con el aviso', () async {
      final sanidad = SanidadService();
      await sanidad.encolarFinalizar(tarea56);
      await fotoEnCola();
      final r = await ColaSincronizacion(sanidad: sanidad, erp: ErpService()).sincronizar();
      expect(r.rechazados, 0);
      final item = (await local.pendientesDe(12)).single;
      expect(item.operacion, OperacionCola.finalizarTarea);
      expect(item.estado, EstadoCola.pendiente);
      expect(item.error, 'La labor se cerrará cuando termine de enviarse la foto.');
      expect(await sanidad.laboresEnCola(), {56}, reason: 'para el estudiante la labor ya está hecha');

      // La foto sube y el ERP acepta: en la siguiente vuelta la labor se cierra.
      for (final f in await local.fotosDe(12)) {
        await local.quitarFoto(f.uuid);
      }
      responde = (r) => http.Response(jsonEncode({'id': 56, 'estado': 'FINALIZADA'}), 200);
      final r2 = await ColaSincronizacion(sanidad: sanidad, erp: ErpService()).sincronizar(reintentarErrores: false);
      expect(r2.enviados, 1);
      expect(await local.pendientesDe(12), isEmpty);
    });

    test('cola: sin fotos en la cola, finalizar queda con el motivo y la labor vuelve a la lista (sigue EN_PROCESO)', () async {
      final sanidad = SanidadService();
      await sanidad.encolarFinalizar(tarea56);
      final r = await ColaSincronizacion(sanidad: sanidad, erp: ErpService()).sincronizar();
      expect(r.rechazados, 1);
      final item = (await local.pendientesDe(12)).single;
      expect(item.conError, isTrue);
      expect(item.error, 'Falta 1 foto de evidencia para cerrar esta labor.');
      expect(await sanidad.laboresEnCola(), isEmpty, reason: 'el estudiante tiene que poder volver a la labor y tomar la foto');
    });

    test('tratamiento: el 422 con la foto en camino deja solo «finalizar» en la cola', () async {
      final sanidad = SanidadService();
      final flujo = FlujoTratamiento(sanidad: sanidad, erp: ErpService());
      await fotoEnCola();
      await expectLater(
        flujo.ejecutar(afectacionId: 4, tareaId: 56, insumoId: 5, dosis: 2.5, dosisUnidad: 'g/L', cantidadUsada: 0.2, fecha: '2026-11-28T13:00:00.000Z'),
        throwsA(isA<FinalizarEsperaFotos>()),
      );
      expect(flujo.tratamientoListo, isTrue);
      expect(flujo.gastoListo, isTrue);
      await flujo.encolarRestante(
        afectacion: AfectacionEnfermedad.fromJson({'id': 4, 'lote_id': 1, 'planta_id': 16, 'codigo_planta': 'T001-L1-F03C04', 'nombre': 'Perforador', 'tipo': 'PLAGA', 'estado': 'ABIERTA'}),
        tareaId: 56, insumoId: 5, nombreInsumo: 'Insecticida', dosis: 2.5, dosisUnidad: 'g/L', cantidadUsada: 0.2, fecha: '2026-11-28T13:00:00.000Z',
      );
      expect((await local.pendientesDe(12)).map((p) => p.operacion), [OperacionCola.finalizarTarea]);
    });
  });
}
