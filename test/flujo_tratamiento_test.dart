import 'dart:convert';
import 'dart:io';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sanidad_uleam/services/api_client.dart';
import 'package:sanidad_uleam/services/auth_service.dart';
import 'package:sanidad_uleam/services/cliente_http.dart';
import 'package:sanidad_uleam/services/erp_service.dart';
import 'package:sanidad_uleam/services/sanidad_service.dart';
import 'package:sanidad_uleam/utils/mensajes_error.dart';

/// Servidor falso: anota cada petición y responde lo que indique [falla].
class Servidor {
  final peticiones = <http.Request>[];
  http.Response? Function(http.Request r) falla = (_) => null;

  late final cliente = MockClient((r) async {
    peticiones.add(r);
    return falla(r) ?? http.Response('{}', 200);
  });

  List<String> get rutas => peticiones.map((r) => '${r.method} ${r.url.path}').toList();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Servidor srv;
  late FlujoTratamiento flujo;

  Future<void> ejecutar() => flujo.ejecutar(
        afectacionId: 4,
        tareaId: 56,
        insumoId: 5,
        dosis: 2.5,
        dosisUnidad: 'g/L',
        cantidadUsada: 0.2,
        fecha: '2026-11-04T17:00:00.000Z',
      );

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({'access_token': 'tok'});
    srv = Servidor();
    flujo = FlujoTratamiento(
      sanidad: SanidadService(cliente: ApiClient(cliente: srv.cliente)),
      erp: ErpService(cliente: ApiClient.erp(cliente: srv.cliente)),
    );
  });

  group('FlujoTratamiento', () {
    test('sigue el orden del contrato: tratamiento, gasto y FINALIZADA', () async {
      await ejecutar();
      expect(srv.rutas, [
        'POST /api/v1/fitosanitario/afectaciones/4/tratamientos',
        'POST /agronomia/tareas/56/insumos',
        'PATCH /agronomia/tareas/56/estado',
      ]);
      final trat = jsonDecode(srv.peticiones[0].body) as Map<String, dynamic>;
      expect(trat['tarea_id'], 56);
      expect(trat['insumo_id'], 5);
      expect(trat['dosis'], 2.5);
      expect(trat['dosis_unidad'], 'g/L');
      expect(trat.containsKey('registrado_por'), isFalse); // sale de la sesión, nunca de la app
      final gasto = jsonDecode(srv.peticiones[1].body);
      expect(gasto, {'insumo_id': 5, 'cantidad_usada': 0.2});
      expect(jsonDecode(srv.peticiones[2].body)['estado'], 'FINALIZADA');
      expect(srv.peticiones[0].headers['Authorization'], 'Bearer tok');
    });

    test('si falla el gasto, reintentar no repite el tratamiento', () async {
      srv.falla = (r) => r.url.path.endsWith('/insumos') ? http.Response(jsonEncode({'message': 'No hay stock suficiente'}), 400) : null;
      await expectLater(ejecutar(), throwsA(isA<ApiException>().having((e) => e.message, 'mensaje', 'No hay stock suficiente')));
      expect(flujo.tratamientoListo, isTrue);
      expect(flujo.gastoListo, isFalse);

      srv.falla = (_) => null;
      srv.peticiones.clear();
      await ejecutar();
      expect(srv.rutas, ['POST /agronomia/tareas/56/insumos', 'PATCH /agronomia/tareas/56/estado']);
    });

    test('si falla FINALIZADA, reintentar solo finaliza', () async {
      srv.falla = (r) => r.method == 'PATCH' ? http.Response('{}', 503) : null;
      await expectLater(ejecutar(), throwsA(isA<ApiException>()));
      srv.falla = (_) => null;
      srv.peticiones.clear();
      await ejecutar();
      expect(srv.rutas, ['PATCH /agronomia/tareas/56/estado']);
    });

    test('si se cortó la red en el tratamiento, se reenvía el mismo id_cliente', () async {
      var primera = true;
      final uuids = <String>[];
      final cliente = MockClient((r) async {
        if (r.url.path.endsWith('/tratamientos')) {
          uuids.add(jsonDecode(r.body)['id_cliente'] as String);
          if (primera) {
            primera = false;
            throw const SocketException('sin red');
          }
        }
        return http.Response('{}', 200);
      });
      flujo = FlujoTratamiento(
        sanidad: SanidadService(cliente: ApiClient(cliente: cliente)),
        erp: ErpService(cliente: ApiClient.erp(cliente: cliente)),
      );
      await expectLater(ejecutar(), throwsA(isA<SocketException>()));
      await ejecutar();
      expect(uuids, hasLength(2));
      expect(uuids[0], uuids[1]);
    });

    test('al reanudar un tratamiento ya enviado no se vuelve a registrar', () async {
      flujo.tratamientoListo = true;
      await ejecutar();
      expect(srv.rutas.any((r) => r.contains('/tratamientos')), isFalse);
    });
  });

  group('Finalizar tarea', () {
    ErpService conServidor(http.Response Function(http.Request r) responde) => ErpService(cliente: ApiClient.erp(cliente: MockClient((r) async => responde(r))));
    final rechazo = http.Response(jsonEncode({'message': 'La tarea ya está FINALIZADA: el estado solo avanza'}), 400);

    test('si el servidor la rechaza porque ya estaba finalizada, cuenta como hecho', () async {
      final erp = conServidor((r) => r.method == 'PATCH' ? rechazo : http.Response(jsonEncode({'id': 56, 'estado': 'FINALIZADA'}), 200));
      await erp.finalizarTarea(56);
    });

    test('un rechazo con la tarea aún abierta sigue siendo un error', () async {
      final erp = conServidor((r) => r.method == 'PATCH' ? http.Response(jsonEncode({'message': 'Falta el gasto'}), 400) : http.Response(jsonEncode({'id': 56, 'estado': 'PENDIENTE'}), 200));
      await expectLater(erp.finalizarTarea(56), throwsA(isA<ApiException>().having((e) => e.message, 'mensaje', 'Falta el gasto')));
    });

    test('si tampoco se puede consultar la tarea, se conserva el error original', () async {
      final erp = conServidor((r) => r.method == 'PATCH' ? rechazo : http.Response('{}', 503));
      await expectLater(erp.finalizarTarea(56), throwsA(isA<ApiException>().having((e) => e.statusCode, 'código', 400)));
    });

    test('un 503 no consulta el estado: se reintenta después', () async {
      var consultas = 0;
      final erp = conServidor((r) {
        if (r.method == 'GET') consultas++;
        return http.Response('{}', 503);
      });
      await expectLater(erp.finalizarTarea(56), throwsA(isA<ApiException>()));
      expect(consultas, 0);
    });
  });

  group('Un solo cliente HTTP', () {
    test('Sanidad, el sistema de tareas y el login usan el mismo', () async {
      final llamadas = <String>[];
      ClienteHttp.instancia = MockClient((r) async {
        llamadas.add(r.url.path);
        return http.Response(r.url.path.endsWith('login') ? jsonEncode({'access_token': 'a', 'usuario': {'id': 1, 'nombres': 'a', 'apellidos': 'b', 'rol': 'x'}}) : '[]', 200);
      });
      await ApiClient().post('/uno', {});
      await ApiClient.erp().post('/dos', {});
      await AuthService.instance.login('e@x.test', 'x');
      expect(llamadas, ['/api/v1/uno', '/agronomia/dos', '/auth/login']);
    });

    test('al cerrarlo se crea otro si algo vuelve a pedirlo', () {
      final primero = ClienteHttp.instancia;
      ClienteHttp.cerrar();
      expect(identical(ClienteHttp.instancia, primero), isFalse);
    });
  });

  group('ApiClient', () {
    test('muestra el mensaje del servidor, sea texto o lista', () async {
      final api = ApiClient(cliente: MockClient((_) async => http.Response(jsonEncode({'message': ['uno', 'dos']}), 400)));
      await expectLater(api.post('/x', {}), throwsA(isA<ApiException>().having((e) => e.message, 'mensaje', 'uno\ndos')));
    });

    test('una respuesta que no es JSON no rompe la app', () async {
      final api = ApiClient(cliente: MockClient((_) async => http.Response('<html>Bad gateway</html>', 502)));
      await expectLater(
        api.post('/x', {}),
        throwsA(isA<ApiException>().having((e) => e.statusCode, 'código', 502).having((e) => e.message, 'mensaje', msgServidorConProblemas)), // MSG-01: antes «Error del servidor (502)»
      );
    });

    test('ante un 401 renueva la sesión una vez y repite la petición', () async {
      FlutterSecureStorage.setMockInitialValues({'access_token': 'viejo', 'refresh_token': 'r1'});
      ClienteHttp.instancia = MockClient((r) async {
        expect(r.url.path, '/auth/refresh');
        return http.Response(jsonEncode({'access_token': 'nuevo', 'refresh_token': 'r2'}), 200);
      });
      final vistos = <String?>[];
      final api = ApiClient(cliente: MockClient((r) async {
        vistos.add(r.headers['Authorization']);
        return r.headers['Authorization'] == 'Bearer nuevo' ? http.Response('{"ok":true}', 200) : http.Response('{}', 401);
      }));
      expect(await api.post('/x', {}), {'ok': true});
      expect(vistos, ['Bearer viejo', 'Bearer nuevo']);
    });

    test('solo se reintenta con errores de red o de disponibilidad', () {
      expect(ApiClient.esReintentable(const SocketException('x')), isTrue);
      expect(ApiClient.esReintentable(ApiException('caído', statusCode: 503)), isTrue);
      expect(ApiClient.esReintentable(ApiException('datos', statusCode: 400)), isFalse);
      expect(ApiClient.esReintentable(ApiException('interno', statusCode: 500)), isFalse);
    });

    test('textoError no expone detalles técnicos', () {
      expect(textoError(const SocketException('Failed host lookup: x')), contains('No se pudo conectar'));
      expect(textoError(StateError('interno')), 'Ocurrió un error inesperado. Inténtalo de nuevo.');
      expect(textoError(ApiException('La tarea es de otro lote')), 'La tarea es de otro lote');
    });
  });

  group('AuthService', () {
    setUp(() => FlutterSecureStorage.setMockInitialValues({}));

    http.Response login({bool debe = false}) => http.Response(
          jsonEncode({
            'access_token': 'a',
            'refresh_token': 'r',
            'debe_cambiar_clave': debe,
            'usuario': {'id': 12, 'nombres': 'E', 'apellidos': 'N', 'rol': 'ESTUDIANTE'},
          }),
          200,
          headers: {'content-type': 'application/json'},
        );

    test('login móvil envía cliente y dispositivo, y guarda la sesión', () async {
      late Map<String, dynamic> cuerpo;
      ClienteHttp.instancia = MockClient((r) async {
        cuerpo = jsonDecode(r.body) as Map<String, dynamic>;
        return login();
      });
      final u = await AuthService.instance.login('e@x.test', 'x');
      expect(u.id, 12);
      expect(cuerpo['cliente'], 'movil');
      expect(cuerpo['dispositivo'], isNotEmpty);
      expect(await AuthService.instance.obtenerToken(), 'a');
      expect(await AuthService.instance.debeCambiarClave(), isFalse);
    });

    test('debe_cambiar_clave deja la sesión abierta y marca el cambio pendiente hasta hacerlo', () async {
      ClienteHttp.instancia = MockClient((r) async => r.url.path == '/auth/login' ? login(debe: true) : http.Response('{"success":true}', 200));
      await AuthService.instance.login('e@x.test', 'x');
      expect(await AuthService.instance.debeCambiarClave(), isTrue);
      await AuthService.instance.cambiarClave('x', 'Nueva123!', codigo: '123456');
      expect(await AuthService.instance.debeCambiarClave(), isFalse);
    });

    test('el código solo viaja si se escribió', () async {
      late Map<String, dynamic> cuerpo;
      ClienteHttp.instancia = MockClient((r) async {
        cuerpo = jsonDecode(r.body) as Map<String, dynamic>;
        return http.Response('{}', 200);
      });
      await AuthService.instance.cambiarClave('x', 'Nueva123!', codigo: '');
      expect(cuerpo.containsKey('codigo'), isFalse);
    });

    test('un correo ya verificado no pide código', () async {
      ClienteHttp.instancia = MockClient((_) async => http.Response('{"verificado":true,"correo":"e@x.test"}', 200));
      expect(await AuthService.instance.enviarCodigoVerificacion(), isNull);
      ClienteHttp.instancia = MockClient((_) async => http.Response('{"verificado":false,"correo":"e@x.test"}', 200));
      expect(await AuthService.instance.enviarCodigoVerificacion(), 'e@x.test');
    });

    test('credenciales inválidas muestran el mensaje del login', () async {
      ClienteHttp.instancia = MockClient((_) async => http.Response(jsonEncode({'message': 'Credenciales inválidas'}), 401));
      await expectLater(AuthService.instance.login('e@x.test', 'mal'), throwsA(isA<AuthException>().having((e) => e.message, 'mensaje', 'Credenciales inválidas')));
    });
  });
}
