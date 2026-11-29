import 'dart:convert';
import 'dart:io';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sanidad_uleam/models/foto_evidencia.dart';
import 'package:sanidad_uleam/models/tarea.dart';
import 'package:sanidad_uleam/services/almacenamiento_local.dart';
import 'package:sanidad_uleam/services/api_client.dart';
import 'package:sanidad_uleam/services/cambios.dart';
import 'package:sanidad_uleam/services/cliente_http.dart';
import 'package:sanidad_uleam/services/cola_sincronizacion.dart';
import 'package:sanidad_uleam/services/erp_service.dart';
import 'package:sanidad_uleam/services/fotos_evidencia.dart';
import 'package:sanidad_uleam/services/sanidad_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// DEF-22 (28/11/2026): contrato de fotos actualizado por Jenner el 28/11 — «Inspección sin hallazgos: si todas las
/// plantas están sanas no se registra ningún evento. En ese caso la app sube la foto del lote con `tarea_id` (sin
/// `afectacion_evento_id`) y con ella la inspección se puede finalizar». La app no tenía forma de subir una foto con
/// `tarea_id`: siempre mandaba `afectacion_evento_id`, y la cola dejaba esperando toda foto sin evento.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('reglas', () {
    FotoPendiente foto({String evento = 'ev-1', int? eventoId = 7, int? tarea = 39}) =>
        FotoPendiente(uuid: 'u-1', usuarioId: 12, ruta: 'x.jpg', eventoLocalId: evento, eventoId: eventoId, tomadaEn: '2026-11-28T08:00:00-05:00', tareaId: tarea);

    test('la foto del lote va con tarea_id y SIN afectacion_evento_id; la de un evento, al revés (nunca los dos)', () {
      final lote = foto(evento: eventoLocalDeLabor(39), eventoId: null);
      expect(lote.esDeLabor, isTrue);
      expect(camposDeSubida(lote), {'uuid': 'u-1', 'tarea_id': '39', 'tomada_en': '2026-11-28T08:00:00-05:00'});
      final ev = foto();
      expect(ev.esDeLabor, isFalse);
      expect(camposDeSubida(ev), {'uuid': 'u-1', 'afectacion_evento_id': '7', 'tomada_en': '2026-11-28T08:00:00-05:00'});
    });

    test('se pide la foto del lote solo si la labor no tiene eventos y al ERP le falta', () {
      expect(necesitaFotoDelLote(eventos: 0, faltantesErp: 1, fotosLoteEnCola: 0), isTrue);
      expect(necesitaFotoDelLote(eventos: 2, faltantesErp: 1, fotosLoteEnCola: 0), isFalse, reason: 'con eventos el mínimo se cumple con sus fotos');
      expect(necesitaFotoDelLote(eventos: 0, faltantesErp: 0, fotosLoteEnCola: 0), isFalse, reason: 'ya se subió');
      expect(necesitaFotoDelLote(eventos: 0, faltantesErp: 1, fotosLoteEnCola: 1), isFalse, reason: 'ya está en camino');
      expect(necesitaFotoDelLote(eventos: 0, faltantesErp: null, fotosLoteEnCola: 0), isTrue, reason: 'sin conexión se pide igual');
      expect(necesitaFotoDelLote(eventos: 0, faltantesErp: null, fotosLoteEnCola: 1), isFalse);
    });

    test('403 y 422 de una foto del lote se explican como de la labor', () {
      expect(mensajeRechazoFoto(403, deLabor: true), 'Solo el estudiante asignado a esta labor puede subir la foto del lote.');
      expect(mensajeRechazoFoto(422, deLabor: true), 'Esta labor ya tiene $maximoFotosPorEvento fotos, que es el máximo por labor.');
      expect(mensajeRechazoFoto(403), 'No puedes subir fotos a un registro de otra persona.', reason: 'las de evento no cambian');
    });
  });

  group('cola', () {
    late Directory dir;
    late List<http.Request> peticiones;
    late int Function(Map<String, String> campos) respuestaFoto;
    final local = AlmacenamientoLocal.instance;
    final tarea39 = TareaSanidad.fromJson({'id': 39, 'lote_id': 1, 'tipo': 'Inspeccion Fitosanitaria'});

    Map<String, String> campos(http.Request r) {
      final m = <String, String>{};
      for (final p in RegExp(r'name="([^"]+)"\r\n\r\n([^\r]*)\r\n').allMatches(latin1.decode(r.bodyBytes))) {
        m[p.group(1)!] = p.group(2)!;
      }
      return m;
    }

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
      dir = await Directory.systemTemp.createTemp('sanidad_lote_');
      await local.reiniciarParaPruebas('${dir.path}/local.db');
      peticiones = [];
      respuestaFoto = (_) => 201;
      final cliente = MockClient((r) async {
        peticiones.add(r);
        if (r.url.path.endsWith('/evidencias')) {
          final c = respuestaFoto(campos(r));
          return http.Response(jsonEncode(c < 300 ? {'id': 1} : {'message': 'error $c'}), c);
        }
        return http.Response(jsonEncode({'id': 39, 'estado': 'FINALIZADA'}), 200);
      });
      ClienteHttp.instancia = cliente;
      FotosEvidencia.instanciaDePrueba = FotosEvidencia(erp: ApiClient.erp(cliente: cliente), carpeta: () async => dir);
    });

    tearDown(() async {
      await local.reiniciarParaPruebas('${dir.path}/fin.db');
      await dir.delete(recursive: true);
    });

    Future<void> encolarFotoDelLote() async {
      final archivo = File('${dir.path}/lote.jpg')..writeAsBytesSync([0xFF, 0xD8, 0xFF, 0xD9]);
      await FotosEvidencia.instance.encolar(
        [FotoTomada(uuid: SanidadService.nuevoUuid(), ruta: archivo.path, tomadaEn: '2026-11-28T08:00:00-05:00')],
        eventoLocalId: eventoLocalDeLabor(39),
        tareaId: 39,
        descripcion: 'Foto del lote',
      );
    }

    test('no espera un evento que nunca va a existir: sube enseguida con tarea_id', () async {
      await encolarFotoDelLote();
      final r = await FotosEvidencia.instance.subir();
      expect(r.subidas, 1);
      final subida = peticiones.where((p) => p.url.path.endsWith('/evidencias')).single;
      expect(campos(subida)['tarea_id'], '39');
      expect(campos(subida).containsKey('afectacion_evento_id'), isFalse);
      expect(await local.fotosDe(12), isEmpty);
    });

    test('sin conexión: al volver, la foto del lote sube ANTES de finalizar la labor', () async {
      await encolarFotoDelLote();
      await SanidadService().encolarFinalizar(tarea39);
      final r = await ColaSincronizacion(sanidad: SanidadService(), erp: ErpService()).sincronizar();
      expect(r.enviados, 1);
      final rutas = peticiones.map((p) => '${p.method} ${p.url.path}').toList();
      expect(rutas.indexOf('POST /agronomia/evidencias'), lessThan(rutas.indexOf('PATCH /agronomia/tareas/39/estado')), reason: rutas.join('\n'));
    });

    for (final c in [403, 422]) {
      test('$c: no se reintenta y se explica como foto de la labor', () async {
        respuestaFoto = (_) => c;
        await encolarFotoDelLote();
        await FotosEvidencia.instance.subir();
        final f = (await local.fotosDe(12)).single;
        expect(f.estado, EstadoFoto.rechazada);
        expect(f.error, mensajeRechazoFoto(c, deLabor: true));
        await FotosEvidencia.instance.subir(forzar: true);
        expect(peticiones.where((p) => p.url.path.endsWith('/evidencias')), hasLength(1));
      });
    }

    test('cuenta para «la labor se cerrará cuando suba la foto» (DEF-18)', () async {
      await encolarFotoDelLote();
      expect(await FotosEvidencia.instance.porSubirDeLabor(39), 1);
    });
  });
}
