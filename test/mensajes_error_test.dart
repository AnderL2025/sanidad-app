import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sanidad_uleam/services/api_client.dart';
import 'package:sanidad_uleam/services/auth_service.dart';
import 'package:sanidad_uleam/services/cambios.dart';
import 'package:sanidad_uleam/services/catalogo_service.dart';
import 'package:sanidad_uleam/services/cliente_http.dart';
import 'package:sanidad_uleam/services/fotos_evidencia.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// MSG-01 (pruebas en teléfono del 06/12): los mensajes de error estaban escritos para el desarrollador
/// («El servidor de login no responde (http://192.168.1.16:3001)… la IP correcta de tu PC»). Ningún mensaje que vea el
/// usuario puede llevar direcciones, puertos, IP, nombres de archivo ni códigos de estado.
final _tecnico = RegExp(r'https?://|\b\d{1,3}(\.\d{1,3}){3}\b|:\d{2,5}\b|\bIP\b|\bPC\b|\bERP\b|\bv13\b|\b[1-5]\d\d\b|\w+\.(dart|ts|js|env)\b|Exception|_id\b');

void sinDetalleTecnico(String m) => expect(_tecnico.hasMatch(m), isFalse, reason: 'mensaje técnico: «$m»');

http.Response _json(Object o, int c) => http.Response.bytes(utf8.encode(jsonEncode(o)), c, headers: {'content-type': 'application/json; charset=utf-8'});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    sanidadSinConexion.value = false;
    datosLocalesDesde.value = null;
    FlutterSecureStorage.setMockInitialValues({'access_token': 'tok'});
    SharedPreferences.setMockInitialValues({});
  });
  tearDown(ClienteHttp.cerrar);

  Future<String> errorDeLogin(Object Function() falla) async {
    ClienteHttp.instancia = MockClient((_) async {
      final r = falla();
      if (r is http.Response) return r;
      throw r;
    });
    try {
      await AuthService.instance.login('estudiante9@demo.guanabana.test', 'x');
      fail('debía fallar');
    } catch (e) {
      return textoError(e);
    }
  }

  group('MSG-01 · inicio de sesión', () {
    test('el servidor no responde: sin dirección ni IP, dice qué hacer', () async {
      final m = await errorDeLogin(() => TimeoutException('lento'));
      sinDetalleTecnico(m);
      expect(m, contains('Revisa tu conexión'));
    });
    test('sin red', () async {
      final m = await errorDeLogin(() => const SocketException('Failed host lookup'));
      sinDetalleTecnico(m);
      expect(m, contains('No se pudo conectar'));
    });
    test('credenciales inválidas: se respeta el mensaje del servidor', () async {
      expect(await errorDeLogin(() => _json({'message': 'Credenciales inválidas', 'statusCode': 401}, 401)), 'Credenciales inválidas');
    });
    test('429: demasiados intentos, esperar un minuto', () async {
      final m = await errorDeLogin(() => _json({'message': 'ThrottlerException: Too Many Requests', 'statusCode': 429}, 429));
      sinDetalleTecnico(m);
      expect(m, allOf(contains('demasiadas veces'), contains('un minuto')));
    });
    test('500 sin mensaje: sin el código', () async {
      sinDetalleTecnico(await errorDeLogin(() => http.Response('Internal Server Error', 500)));
    });
  });

  group('MSG-01 · servidor de Sanidad y sistema de tareas', () {
    Future<String> errorDe(int codigo, Object cuerpo) async {
      final api = ApiClient(cliente: MockClient((_) async => _json(cuerpo, codigo)));
      try {
        await api.post('/fitosanitario/afectaciones', {});
        fail('debía fallar');
      } catch (e) {
        return textoError(e);
      }
    }

    test('un 502 sin mensaje no muestra el código', () async => sinDetalleTecnico(await errorDe(502, {})));
    test('validación en inglés con nombres de campos: mensaje en español', () async {
      final m = await errorDe(400, {'message': ['planta_id must be an integer number', 'fecha must be a valid ISO 8601 date string']});
      sinDetalleTecnico(m);
      expect(m, contains('Revisa'));
    });
    test('un mensaje del servidor ya escrito para el usuario se conserva', () async {
      expect(await errorDe(409, {'message': 'La planta no pertenece a ese lote.'}), 'La planta no pertenece a ese lote.');
    });
    test('429 en un envío', () async => expect(await errorDe(429, {'message': 'Too Many Requests'}), contains('un minuto')));
    test('error de base de datos filtrado', () async {
      sinDetalleTecnico(await errorDe(500, {'message': 'null value in column "lote_id" of relation "fito_afectaciones" violates not-null constraint'}));
    });
    test('un error inesperado de programación no se muestra tal cual', () {
      sinDetalleTecnico(textoError(const FormatException('Unexpected character at offset 3')));
      sinDetalleTecnico(textoError(StateError('Bad state: No element')));
    });
    test('el 403 de contraseña temporal se sigue reconociendo', () async {
      final api = ApiClient(cliente: MockClient((_) async => _json({'message': 'Debes cambiar tu contraseña temporal antes de usar el sistema'}, 403)));
      await expectLater(api.get('/x', usarCache: false), throwsA(isA<ApiException>().having((e) => AuthService.esClaveTemporal(e.statusCode, e.message), 'temporal', isTrue)));
    });
  });

  group('MSG-01 · catálogo y fotos', () {
    test('un error del catálogo sin mensaje no muestra «Error 500»', () async {
      ClienteHttp.instancia = MockClient((_) async => http.Response('', 500));
      try {
        await CatalogoService.instance.crear('enfermedades', {});
        fail('debía fallar');
      } catch (e) {
        sinDetalleTecnico(textoError(e));
      }
    });
    test('fotos: rechazo desconocido y reintentos sin código ni «ERP»', () {
      sinDetalleTecnico(mensajeRechazoFoto(418));
      sinDetalleTecnico(avisoReintentoFoto(503)!);
      sinDetalleTecnico(avisoReintentoFoto(500)!);
      expect(avisoReintentoFoto(500), contains('espera guardada en el teléfono'));
    });
  });
}
