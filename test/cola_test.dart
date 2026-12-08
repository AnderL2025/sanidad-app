import 'dart:convert';
import 'dart:io';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sanidad_uleam/models/afectacion_enfermedad.dart';
import 'package:sanidad_uleam/models/registro_pendiente.dart';
import 'package:sanidad_uleam/models/severidad.dart';
import 'package:sanidad_uleam/models/tarea.dart';
import 'package:sanidad_uleam/models/tipo_afectacion.dart';
import 'package:sanidad_uleam/services/almacenamiento_local.dart';
import 'package:sanidad_uleam/services/api_client.dart';
import 'package:sanidad_uleam/services/auth_service.dart';
import 'package:sanidad_uleam/services/cambios.dart';
import 'package:sanidad_uleam/services/cliente_http.dart';
import 'package:sanidad_uleam/services/cola_sincronizacion.dart';
import 'package:sanidad_uleam/services/erp_service.dart';
import 'package:sanidad_uleam/services/sanidad_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Servidor falso que se comporta como el real: un mismo id_cliente no se guarda dos veces.
class Servidor {
  bool conRed = true;
  int siguienteId = 100;
  final eventos = <Map<String, dynamic>>[]; // lo que quedó guardado, en orden
  final porCliente = <String, int>{};
  http.Response? Function(http.Request r)? rechazo;
  bool cortarDespuesDeGuardar = false; // guarda y se pierde la respuesta

  http.Response _json(dynamic d, [int c = 200]) => http.Response.bytes(utf8.encode(jsonEncode(d)), c, headers: {'content-type': 'application/json; charset=utf-8'});

  Future<http.Response> _atender(http.Request r) async {
    if (!conRed) throw const SocketException('sin red');
    if (r.method == 'GET') return _json([]);
    final rechazada = rechazo?.call(r);
    if (rechazada != null) return rechazada;
    final b = r.body.isEmpty ? <String, dynamic>{} : jsonDecode(r.body) as Map<String, dynamic>;
    final ruta = r.url.path;
    final uuid = b['id_cliente'] as String?;
    if (uuid != null && porCliente.containsKey(uuid)) return _json({'id': porCliente[uuid], 'duplicado': true}, 201);

    var tipo = 'FINALIZAR';
    int? afectacion;
    if (ruta.endsWith('/fitosanitario/afectaciones')) tipo = 'DETECCION';
    final m = RegExp(r'afectaciones/(-?\d+)/(tratamientos|seguimientos)$').firstMatch(ruta);
    if (m != null) {
      tipo = m.group(2) == 'tratamientos' ? 'TRATAMIENTO' : 'SEGUIMIENTO';
      afectacion = int.parse(m.group(1)!);
    }
    if (ruta.endsWith('/insumos')) tipo = 'GASTO';

    final id = siguienteId++;
    if (uuid != null) porCliente[uuid] = id;
    eventos.add({'tipo': tipo, 'id': id, 'afectacion': afectacion, ...b});
    if (cortarDespuesDeGuardar) {
      cortarDespuesDeGuardar = false;
      throw const SocketException('se cortó al responder');
    }
    return _json({'id': id}, 201);
  }

  late final cliente = MockClient(_atender);
  List<String> get tipos => eventos.map((e) => e['tipo'] as String).toList();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late Servidor srv;
  late SanidadService sanidad;
  late ErpService erp;
  late ColaSincronizacion cola;
  final local = AlmacenamientoLocal.instance;

  final tarea39 = TareaSanidad.fromJson({'id': 39, 'lote_id': 1, 'tipo': 'Inspeccion Fitosanitaria', 'plantas': [{'id': 16}]});
  AfectacionEnfermedad enServidor(int id) => AfectacionEnfermedad.fromJson({'id': id, 'lote_id': 1, 'planta_id': 16, 'codigo_planta': 'T001-L1-F03C04', 'nombre': 'Perforador', 'tipo': 'PLAGA', 'estado': 'ABIERTA'});

  Future<void> detectar({int planta = 16, int? tarea}) => sanidad.registrarAfectacion(
        loteId: 1,
        plantaId: planta,
        catalogoId: 2,
        enfermedadId: 'PERFORADOR',
        severidad: Severidad.severa,
        fechaDeteccion: '2026-11-08T17:00:00.000Z',
        observacion: 'en campo',
        enfermedadNombre: 'Perforador',
        codigoLote: 'T001-L1',
        codigoPlanta: 'T001-L1-F03C04',
        tipo: TipoAfectacion.plaga,
        tareaId: tarea,
      );

  Future<void> tratar(AfectacionEnfermedad a) => sanidad.encolarTratamiento(
        afectacion: a,
        tareaId: 56,
        insumoId: 5,
        nombreInsumo: 'Insecticida',
        dosis: 2.5,
        dosisUnidad: 'g/L',
        cantidadUsada: 0.2,
        fecha: '2026-11-08T18:00:00.000Z',
        idCliente: SanidadService.nuevoUuid(),
      );

  Future<void> reinspeccionar(AfectacionEnfermedad a) => sanidad.encolarSeguimiento(
        afectacion: a,
        tareaId: 39,
        resultado: ResultadoSeguimiento.controlada,
        fecha: '2026-11-08T19:00:00.000Z',
        idCliente: SanidadService.nuevoUuid(),
      );

  Future<List<RegistroPendiente>> cola12() => local.pendientesDe(12);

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
    dir = await Directory.systemTemp.createTemp('sanidad_cola_');
    await local.reiniciarParaPruebas('${dir.path}/local.db');
    srv = Servidor();
    ClienteHttp.instancia = srv.cliente;
    sanidad = SanidadService();
    erp = ErpService();
    cola = ColaSincronizacion(sanidad: sanidad, erp: erp);
    await sanidad.obtenerHistorialPorLote(1); // el lote quedó descargado antes de ir al campo
    srv.conRed = false;
    sanidadSinConexion.value = false; // cada prueba decide si hay red
  });

  tearDown(() async {
    await local.reiniciarParaPruebas('${dir.path}/fin.db');
    await dir.delete(recursive: true);
  });

  group('criterio de la fase: detección, tratamiento y reinspección sin red', () {
    test('al volver la red cada evento aparece exactamente una vez, con el id real', () async {
      await detectar();
      final enCola = (await sanidad.afectacionesDelLote(1)).single;
      expect(enCola.idLocal, isNotNull);
      expect(enCola.estado, 'ABIERTA');
      await tratar(enCola);
      await reinspeccionar(enCola);
      expect((await cola12()).map((r) => r.operacion.clave), ['DETECCION', 'TRATAMIENTO', 'GASTO_INSUMO', 'FINALIZAR_TAREA', 'SEGUIMIENTO']);

      srv.conRed = true;
      final r = await cola.sincronizar();

      expect(r.enviados, 5);
      expect(r.pendientes, 0);
      expect(srv.tipos, ['DETECCION', 'TRATAMIENTO', 'GASTO', 'FINALIZAR', 'SEGUIMIENTO']);
      final id = srv.eventos.first['id'];
      expect(srv.eventos[1]['afectacion'], id);
      expect(srv.eventos[4]['afectacion'], id);
      expect(srv.eventos[2]['cantidad_usada'], 0.2);
      expect(srv.eventos[3]['estado'], 'FINALIZADA');

      await cola.sincronizar();
      expect(srv.eventos, hasLength(5));
    });

    test('la fecha enviada es la del campo, no la del momento de sincronizar', () async {
      await tratar(enServidor(4));
      srv.conRed = true;
      await cola.sincronizar();
      expect(srv.eventos.first['fecha'], '2026-11-08T18:00:00.000Z');
    });
  });

  group('cortes de red', () {
    test('si la respuesta se pierde a medio envío, reintentar no duplica', () async {
      await tratar(enServidor(4));
      srv.conRed = true;
      srv.cortarDespuesDeGuardar = true;

      final r = await cola.sincronizar();
      expect(r.sinConexion, isTrue);
      expect(srv.tipos, ['TRATAMIENTO']);
      expect((await cola12()).first.estado, EstadoCola.pendiente);

      final r2 = await cola.sincronizar();
      expect(r2.pendientes, 0);
      expect(srv.tipos, ['TRATAMIENTO', 'GASTO', 'FINALIZAR']);
    });

    test('la detección perdida a medio envío conserva el id real para sus eventos', () async {
      await detectar();
      await reinspeccionar((await sanidad.afectacionesDelLote(1)).single);
      srv.conRed = true;
      srv.cortarDespuesDeGuardar = true;
      await cola.sincronizar();
      await cola.sincronizar();
      expect(srv.tipos, ['DETECCION', 'SEGUIMIENTO']);
      expect(srv.eventos[1]['afectacion'], srv.eventos[0]['id']);
    });

    test('lo que quedó enviando por cerrar la app se retoma sin duplicar', () async {
      await reinspeccionar(enServidor(4));
      final item = (await cola12()).single;
      await local.marcarEstado(item.localId, EstadoCola.enviando);
      srv.conRed = true;
      await cola.sincronizar();
      expect(srv.tipos, ['SEGUIMIENTO']);
      expect(await cola12(), isEmpty);
    });

    test('sin red nada se pierde y nada se marca como error', () async {
      await tratar(enServidor(4));
      final r = await cola.sincronizar();
      expect(r.sinConexion, isTrue);
      expect(r.enviados, 0);
      expect((await cola12()).map((x) => x.estado).toSet(), {EstadoCola.pendiente});
    });
  });

  group('errores y orden', () {
    test('si falla el gasto, finalizar espera y el error se entiende', () async {
      await tratar(enServidor(4));
      srv.conRed = true;
      srv.rechazo = (r) => r.url.path.endsWith('/insumos') ? http.Response(jsonEncode({'message': 'No hay stock suficiente'}), 400) : null;

      final r = await cola.sincronizar();
      expect(r.enviados, 1);
      expect(r.rechazados, 1);
      expect(srv.tipos, ['TRATAMIENTO']);
      final q = await cola12();
      expect(q.first.operacion, OperacionCola.gastoInsumo);
      expect(q.first.conError, isTrue);
      expect(q.first.error, 'No hay stock suficiente');
      expect(q.first.intentos, 1);
      expect(q.last.operacion, OperacionCola.finalizarTarea);
      expect(q.last.dependeDe, q.first.localId);

      srv.rechazo = null;
      await cola.sincronizar();
      expect(srv.tipos, ['TRATAMIENTO', 'GASTO', 'FINALIZAR']);
    });

    test('el envío automático salta lo rechazado; el manual lo reintenta', () async {
      await reinspeccionar(enServidor(4));
      srv.conRed = true;
      srv.rechazo = (_) => http.Response(jsonEncode({'message': 'La afectación está anulada'}), 409);
      await cola.sincronizar();
      srv.rechazo = null;
      await cola.sincronizar(reintentarErrores: false);
      expect(srv.eventos, isEmpty);
      await cola.sincronizar();
      expect(srv.tipos, ['SEGUIMIENTO']);
    });

    test('una labor detenida no bloquea a las demás', () async {
      await tratar(enServidor(4));
      await detectar(planta: 20);
      srv.conRed = true;
      srv.rechazo = (r) => r.url.path.endsWith('/tratamientos') ? http.Response(jsonEncode({'message': 'La afectación está anulada'}), 409) : null;
      await cola.sincronizar();
      expect(srv.tipos, ['DETECCION']);
    });

    test('finalizar una inspección espera lo que esa labor tiene en la cola', () async {
      await detectar(tarea: 39);
      await sanidad.encolarFinalizar(tarea39);
      srv.conRed = true;
      srv.rechazo = (r) => r.url.path.endsWith('/afectaciones') ? http.Response(jsonEncode({'message': 'Ficha inactiva'}), 400) : null;
      await cola.sincronizar();
      expect(srv.eventos, isEmpty);
      srv.rechazo = null;
      await cola.sincronizar();
      expect(srv.tipos, ['DETECCION', 'FINALIZAR']);
    });

    test('un 503 detiene el envío sin marcar error', () async {
      await tratar(enServidor(4));
      srv.conRed = true;
      srv.rechazo = (_) => http.Response('{}', 503);
      final r = await cola.sincronizar();
      expect(r.sinConexion, isTrue);
      expect((await cola12()).any((x) => x.conError), isFalse);
    });

    test('un 429 (límite de escrituras) detiene el envío sin marcar error', () async {
      await tratar(enServidor(4));
      srv.conRed = true;
      srv.rechazo = (_) => http.Response('{"message":"Demasiadas peticiones seguidas"}', 429);
      final r = await cola.sincronizar();
      expect(r.sinConexion, isTrue);
      expect((await cola12()).any((x) => x.conError), isFalse);
    });

    test('descartar se lleva lo que depende de ese evento y nada más', () async {
      await detectar();
      await detectar(planta: 20);
      final a = (await sanidad.afectacionesDelLote(1)).firstWhere((x) => x.plantaId == 16);
      await tratar(a);
      expect(await cola12(), hasLength(5));
      expect(await local.dependientesDe(a.idLocal!), hasLength(3));
      await local.eliminarConDependientes(a.idLocal!);
      final q = await cola12();
      expect(q.single.plantaId, 20);
    });

    test('cada usuario envía solo lo suyo', () async {
      await detectar();
      FlutterSecureStorage.setMockInitialValues({'access_token': 'tok', 'usuario_sesion': jsonEncode({'id': 3, 'nombres': 'D', 'apellidos': 'C', 'rol': 'DOCENTE'})});
      srv.conRed = true;
      await cola.sincronizar();
      expect(srv.eventos, isEmpty);
      expect(await cola12(), hasLength(1));
    });
  });

  group('sesión sin red', () {
    test('un token vencido sin red no cierra la sesión y se renueva al volver', () async {
      await reinspeccionar(enServidor(4));
      var tokenVigente = false;
      ClienteHttp.instancia = MockClient((r) async {
        if (r.url.path == '/auth/refresh') {
          if (!srv.conRed) throw const SocketException('sin red');
          tokenVigente = true;
          return http.Response(jsonEncode({'access_token': 'nuevo', 'refresh_token': 'r2'}), 200);
        }
        if (!tokenVigente) return http.Response('{}', 401); // el servidor que responde a la app rechaza el token viejo
        return srv._atender(r);
      });

      final r = await cola.sincronizar();
      expect(r.sinConexion, isTrue);
      expect(await AuthService.instance.obtenerToken(), 'tok');
      expect(await cola12(), hasLength(1));

      srv.conRed = true;
      final r2 = await cola.sincronizar();
      expect(r2.pendientes, 0);
      expect(await AuthService.instance.obtenerToken(), 'nuevo');
      expect(srv.tipos, ['SEGUIMIENTO']);
    });
  });

  test('una labor con finalizar en la cola ya no se ofrece', () async {
    await tratar(enServidor(4));
    expect(await sanidad.laboresEnCola(), {56});
    srv.conRed = true;
    await cola.sincronizar();
    expect(await sanidad.laboresEnCola(), isEmpty);
  });

  test('si ya se sabe que no hay conexión, registrar va directo a la cola', () async {
    srv.conRed = true;
    sanidadSinConexion.value = true;
    await detectar();
    expect(srv.eventos, isEmpty);
    expect(await cola12(), hasLength(1));
    sanidadSinConexion.value = false;
    await cola.sincronizar();
    expect(srv.tipos, ['DETECCION']);
  });

  test('un fallo del servidor al registrar guarda en la cola', () async {
    srv.conRed = true;
    srv.rechazo = (_) => http.Response('{}', 503);
    await detectar();
    expect(await cola12(), hasLength(1));
  });

  test('un rechazo de datos al registrar se muestra y no se guarda', () async {
    srv.conRed = true;
    srv.rechazo = (_) => http.Response(jsonEncode({'message': 'La ficha no existe'}), 400);
    await expectLater(detectar(), throwsA(isA<ApiException>()));
    expect(await cola12(), isEmpty);
  });

  /// DEF-28 (pruebas en teléfono del 07/12/2026): una reinspección registrada con el APK viejo sobre una
  /// afectación sin tratar la rechaza el servidor —regla del DEF-23— y, al marcar su labor como detenida,
  /// dejaba varada para siempre la reinspección válida de otra planta de la misma labor. El usuario solo veía
  /// «se enviará al volver la conexión» durante horas, teniendo conexión.
  group('DEF-28: un registro rechazado no vara a los demás de su labor', () {
    http.Response sinTratamiento() => http.Response(
          jsonEncode({'message': 'Esta afectacion todavia no tiene un tratamiento: primero registra el tratamiento.'}),
          409,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );

    test('la reinspección válida de otra planta sí se envía', () async {
      await reinspeccionar(enServidor(4)); // la que el servidor va a rechazar
      await reinspeccionar(enServidor(7)); // la válida, de otra planta de la misma labor
      srv.conRed = true;
      srv.rechazo = (r) => r.url.path.endsWith('/afectaciones/4/seguimientos') ? sinTratamiento() : null;

      final r = await cola.sincronizar();

      expect(srv.tipos, ['SEGUIMIENTO'], reason: 'la válida llegó al servidor');
      expect(srv.eventos.single['afectacion'], 7);
      expect(r.rechazados, 1);
      final pendientes = await cola12();
      expect(pendientes, hasLength(1), reason: 'solo queda la rechazada');
      expect(pendientes.single.conError, isTrue);
      expect(pendientes.single.error, contains('tratamiento'));
    });

    test('pero el cierre de la labor sigue esperando a que todo lo suyo llegue', () async {
      await reinspeccionar(enServidor(4));
      await sanidad.encolarFinalizar(tarea39);
      srv.conRed = true;
      srv.rechazo = (r) => r.url.path.endsWith('/afectaciones/4/seguimientos') ? sinTratamiento() : null;

      await cola.sincronizar();

      expect(srv.tipos, isEmpty, reason: 'no se cierra una labor con un registro suyo sin enviar');
      expect(await cola12(), hasLength(2));
    });
  });
}
