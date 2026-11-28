import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sanidad_uleam/main.dart' show navegadorGlobal;
import 'package:sanidad_uleam/screens/cambiar_clave_screen.dart';
import 'package:sanidad_uleam/services/api_client.dart';
import 'package:sanidad_uleam/services/auth_service.dart';
import 'package:sanidad_uleam/services/cliente_http.dart';

/// DEF-20 (28/11/2026): con la contraseña temporal sin cambiar, TODAS las rutas del ERP responden 403 «Debes cambiar tu
/// contraseña temporal antes de usar el sistema» (`sesion.guard.ts`; `permisos.guard.ts` dice «…antes de continuar»).
/// Antes la app solo mostraba ese texto donde tocara (o, en una foto, «no puedes subir fotos a un registro de otra
/// persona»). Ahora marca el cambio pendiente y lleva a la pantalla de cambiar contraseña.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues({'access_token': 'tok'}));

  http.Response r403(String m) => http.Response.bytes(utf8.encode(jsonEncode({'message': m, 'statusCode': 403})), 403,
      headers: {'content-type': 'application/json; charset=utf-8'});

  test('reconoce los dos textos del ERP y no confunde otros 403', () {
    expect(AuthService.esClaveTemporal(403, 'Debes cambiar tu contraseña temporal antes de usar el sistema'), isTrue);
    expect(AuthService.esClaveTemporal(403, 'Debes cambiar tu contraseña antes de continuar'), isTrue);
    expect(AuthService.esClaveTemporal(403, 'Esta tarea no está asignada a ti'), isFalse);
    expect(AuthService.esClaveTemporal(401, 'Debes cambiar tu contraseña temporal antes de usar el sistema'), isFalse);
  });

  test('un 403 del ERP por contraseña temporal marca el cambio pendiente', () async {
    expect(await AuthService.instance.debeCambiarClave(), isFalse);
    final erp = ApiClient.erp(cliente: MockClient((_) async => r403('Debes cambiar tu contraseña temporal antes de usar el sistema')));
    await expectLater(erp.get('/mis-tareas', usarCache: false), throwsA(isA<ApiException>().having((e) => e.statusCode, 'código', 403)));
    expect(await AuthService.instance.debeCambiarClave(), isTrue);
  });

  testWidgets('el 403 lleva a la pantalla de cambiar contraseña (una sola vez aunque lleguen varios)', (tester) async {
    ClienteHttp.instancia = MockClient((_) async => http.Response('{"verificado":true}', 200)); // la pantalla consulta el login
    await tester.pumpWidget(MaterialApp(navigatorKey: navegadorGlobal, home: const Scaffold(body: Text('Inicio'))));
    final erp = ApiClient.erp(cliente: MockClient((_) async => r403('Debes cambiar tu contraseña temporal antes de usar el sistema')));
    await tester.runAsync(() async {
      for (final ruta in ['/mis-tareas', '/insumos']) {
        try {
          await erp.get(ruta, usarCache: false);
        } on ApiException catch (_) {}
      }
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pumpAndSettle();
    expect(find.byType(CambiarClaveScreen), findsOneWidget);
    expect(find.text('Inicio'), findsNothing);
  });

  test('otro 403 no toca la sesión', () async {
    final erp = ApiClient.erp(cliente: MockClient((_) async => r403('Esta tarea no está asignada a ti')));
    await expectLater(erp.patch('/tareas/9/estado', {}), throwsA(isA<ApiException>()));
    expect(await AuthService.instance.debeCambiarClave(), isFalse);
  });
}
