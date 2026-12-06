import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sanidad_uleam/screens/login_screen.dart';
import 'package:sanidad_uleam/screens/recuperar_clave_screen.dart';
import 'package:sanidad_uleam/services/cliente_http.dart';
import 'package:sanidad_uleam/utils/mensajes_error.dart';
import 'package:sanidad_uleam/utils/validaciones.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// CLAVE-01: recuperar la contraseña desde la app con el contrato de backend-login
/// (POST /auth/recuperar, GET /auth/verificar-token/:token, POST /auth/reset-password).
/// El correo trae un enlace «…/reset-password?token=<64 hex>»: el usuario lo copia y lo pega en la app.
const _token = '9f86d081884c7d659a2feaa0c55ad015a3bf4f1b2b0b822cd15d6c15b0f00a08';
const _generico = 'Si el correo está registrado, recibirás un enlace de recuperación en unos minutos.';

class _Login {
  final pedidos = <http.Request>[];
  String tokenEstado = 'valido'; // valido | invalido | expirado
  bool limite = false; // 429 del throttler
  bool caido = false;

  http.Response _json(Object o, [int c = 200]) => http.Response.bytes(utf8.encode(jsonEncode(o)), c, headers: {'content-type': 'application/json; charset=utf-8'});

  late final cliente = MockClient((r) async {
    pedidos.add(r);
    if (caido) throw http.ClientException('sin conexión');
    if (limite) return _json({'statusCode': 429, 'message': 'ThrottlerException: Too Many Requests'}, 429);
    final p = r.url.path;
    if (p == '/auth/recuperar') return _json({'success': true, 'message': _generico}, 201);
    if (p.startsWith('/auth/verificar-token/') || p == '/auth/reset-password') {
      if (tokenEstado == 'invalido') return _json({'statusCode': 400, 'message': 'Token inválido', 'error': 'Bad Request'}, 400);
      if (tokenEstado == 'expirado') {
        return _json({'statusCode': 400, 'message': p == '/auth/reset-password' ? 'El enlace ha expirado, solicita uno nuevo' : 'El enlace ha expirado', 'error': 'Bad Request'}, 400);
      }
      return p == '/auth/reset-password' ? _json({'success': true, 'message': 'Contraseña actualizada correctamente'}, 201) : _json({'valido': true});
    }
    return _json({}, 404);
  });
}

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
  });

  Future<_Login> abrir(WidgetTester t, {Widget? inicio, _Login? servidor}) async {
    t.view.physicalSize = const Size(360, 740);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final s = servidor ?? _Login();
    ClienteHttp.instancia = s.cliente;
    addTearDown(ClienteHttp.cerrar);
    await t.pumpWidget(MaterialApp(home: inicio ?? const RecuperarClaveScreen()));
    await t.pumpAndSettle();
    return s;
  }

  Future<void> escribir(WidgetTester t, String etiqueta, String texto) async {
    await t.enterText(find.widgetWithText(TextField, etiqueta), texto);
    await t.pump();
  }

  Future<void> tocar(WidgetTester t, String texto) async {
    final f = find.text(texto);
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    await t.tap(f);
    await t.pumpAndSettle();
  }

  /// Pide el enlace y pasa a la pantalla donde se pega.
  Future<void> hastaElEnlace(WidgetTester t) async {
    await escribir(t, 'Correo', 'estudiante9@demo.guanabana.test');
    await tocar(t, 'Enviar enlace');
    await tocar(t, 'Ya tengo el enlace');
  }

  group('CLAVE-01 · pedir el enlace', () {
    testWidgets('el inicio de sesión lleva a recuperar la contraseña', (t) async {
      await abrir(t, inicio: const LoginScreen());
      await tocar(t, '¿Olvidaste tu contraseña?');
      expect(find.byType(RecuperarClaveScreen), findsOneWidget);
    });

    testWidgets('correo mal escrito: lo dice y no llama al servidor', (t) async {
      final s = await abrir(t);
      await escribir(t, 'Correo', 'estudiante9@demo');
      await tocar(t, 'Enviar enlace');
      expect(find.text('Escribe un correo válido, por ejemplo nombre@uleam.edu.ec'), findsOneWidget);
      expect(s.pedidos, isEmpty);
    });

    testWidgets('correo que no existe: la misma respuesta genérica, sin revelar nada', (t) async {
      final s = await abrir(t);
      await escribir(t, 'Correo', 'nadie@uleam.edu.ec');
      await tocar(t, 'Enviar enlace');
      expect(jsonDecode(s.pedidos.single.body), {'correo': 'nadie@uleam.edu.ec'});
      expect(find.text(_generico), findsOneWidget);
      expect(find.textContaining('15 minutos'), findsOneWidget);
    });

    testWidgets('429: se intentó demasiadas veces, espera un minuto (sin «429»)', (t) async {
      await abrir(t, servidor: _Login()..limite = true);
      await escribir(t, 'Correo', 'estudiante9@demo.guanabana.test');
      await tocar(t, 'Enviar enlace');
      expect(find.text(msgDemasiadosIntentos), findsOneWidget);
      expect(find.textContaining('429'), findsNothing);
    });

    testWidgets('sin conexión: lo dice claro y no se queda esperando', (t) async {
      await abrir(t, servidor: _Login()..caido = true);
      await escribir(t, 'Correo', 'estudiante9@demo.guanabana.test');
      await tocar(t, 'Enviar enlace');
      expect(find.textContaining('necesitas internet'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('Enviar enlace'), findsOneWidget); // se puede reintentar
    });
  });

  group('CLAVE-01 · el enlace del correo', () {
    test('se saca el token del enlace completo, de un texto con el enlace o del token solo', () {
      expect(tokenDeEnlace('https://granja.ejemplo/reset-password?token=$_token'), _token);
      expect(tokenDeEnlace('  ¿El botón no funciona? Copia y pega este enlace:\nhttp://x/reset-password?token=$_token  '), _token);
      expect(tokenDeEnlace(_token), _token);
      expect(tokenDeEnlace('https://granja.ejemplo/reset-password'), isNull);
      expect(tokenDeEnlace('hola'), isNull);
    });

    testWidgets('lo comprueba ANTES de pedir la contraseña y lo manda completo', (t) async {
      final s = await abrir(t);
      await hastaElEnlace(t);
      expect(find.widgetWithText(TextField, 'Nueva contraseña'), findsNothing);
      await escribir(t, 'Enlace del correo', 'https://granja.ejemplo/reset-password?token=$_token');
      await tocar(t, 'Comprobar enlace');
      expect(s.pedidos.last.url.path, '/auth/verificar-token/$_token');
      expect(find.widgetWithText(TextField, 'Nueva contraseña'), findsOneWidget);
    });

    testWidgets('algo que no es el enlace: lo explica sin llamar al servidor', (t) async {
      final s = await abrir(t);
      await hastaElEnlace(t);
      final antes = s.pedidos.length;
      await escribir(t, 'Enlace del correo', 'no sé');
      await tocar(t, 'Comprobar enlace');
      expect(find.textContaining('Eso no parece el enlace del correo'), findsOneWidget);
      expect(s.pedidos.length, antes);
    });

    testWidgets('token inválido: lo dice en lenguaje claro y no pide la contraseña', (t) async {
      await abrir(t, servidor: _Login()..tokenEstado = 'invalido');
      await hastaElEnlace(t);
      await escribir(t, 'Enlace del correo', _token);
      await tocar(t, 'Comprobar enlace');
      expect(find.textContaining('no es válido o ya se usó'), findsOneWidget);
      expect(find.text('Token inválido'), findsNothing);
      expect(find.widgetWithText(TextField, 'Nueva contraseña'), findsNothing);
    });

    testWidgets('token caducado: dice que venció y ofrece pedir otro', (t) async {
      await abrir(t, servidor: _Login()..tokenEstado = 'expirado');
      await hastaElEnlace(t);
      await escribir(t, 'Enlace del correo', _token);
      await tocar(t, 'Comprobar enlace');
      expect(find.textContaining('venció'), findsOneWidget);
      expect(find.text('Pedir otro enlace'), findsOneWidget);
    });
  });

  group('CLAVE-01 · la contraseña nueva', () {
    test('las cuatro reglas, con el mismo carácter especial que exige el servidor', () {
      Map<String, bool> r(String c) => {for (final x in reglasDeClave(c)) x.texto: x.cumple};
      expect(r('Abcdef1!').values, everyElement(isTrue));
      expect(r('Abc1!').values.where((v) => !v).length, 1); // corta
      expect(r('Abcdefg!')['Al menos un número'], isFalse);
      expect(r('abcdef1!')['Al menos una mayúscula'], isFalse);
      expect(r('Abcdef12').values.last, isFalse); // sin especial
      expect(r('Abcdef1-').values.last, isFalse); // el guion no cuenta para el servidor
      expect(validarClaveNueva('Abcdef1!'), isNull);
    });

    Future<void> hastaLaClave(WidgetTester t, _Login s) async {
      await hastaElEnlace(t);
      await escribir(t, 'Enlace del correo', _token);
      await tocar(t, 'Comprobar enlace');
    }

    for (final caso in {
      'menos de 8 caracteres': ('Ab1!', 'Mínimo 8 caracteres'),
      'sin número': ('Abcdefg!', 'Al menos un número'),
      'sin mayúscula': ('abcdef1!', 'Al menos una mayúscula'),
      'sin carácter especial': ('Abcdefg1', 'Al menos un carácter especial'),
    }.entries) {
      testWidgets('${caso.key}: la regla se ve sin cumplir mientras escribe y no deja guardar', (t) async {
        final s = await abrir(t);
        await hastaLaClave(t, s);
        await escribir(t, 'Nueva contraseña', caso.value.$1);
        await escribir(t, 'Repite la contraseña', caso.value.$1);
        expect(find.bySemanticsLabel(RegExp('^Falta: ${caso.value.$2}')), findsOneWidget);
        final boton = t.widget<ElevatedButton>(find.widgetWithText(ElevatedButton, 'Guardar contraseña'));
        expect(boton.onPressed, isNull);
        expect(s.pedidos.where((p) => p.url.path == '/auth/reset-password'), isEmpty);
      });
    }

    testWidgets('camino completo: pide, comprueba, cambia y vuelve al inicio con el aviso', (t) async {
      final s = await abrir(t, inicio: const LoginScreen());
      await tocar(t, '¿Olvidaste tu contraseña?');
      await hastaLaClave(t, s);
      await escribir(t, 'Nueva contraseña', 'Guanabana2026!');
      await escribir(t, 'Repite la contraseña', 'Guanabana2026!');
      expect(find.bySemanticsLabel(RegExp('^Cumple')), findsNWidgets(5));
      await tocar(t, 'Guardar contraseña');
      final reset = s.pedidos.last;
      expect(reset.url.path, '/auth/reset-password');
      expect(jsonDecode(reset.body), {'token': _token, 'newPassword': 'Guanabana2026!'});
      expect(find.byType(LoginScreen), findsOneWidget);
      expect(find.byType(RecuperarClaveScreen), findsNothing);
      expect(find.text('Contraseña cambiada. Ya puedes entrar con la nueva.'), findsOneWidget);
    });

    testWidgets('360 px, letra al 200 % y teclado abierto: los tres pasos se ven sin desbordarse', (t) async {
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final s = await abrir(t);
      t.view.viewInsets = const FakeViewPadding(bottom: 300); // teclado
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      await hastaLaClave(t, s);
      await escribir(t, 'Nueva contraseña', 'Abc');
      expect(t.takeException(), isNull);
      expect(find.text('Guardar contraseña'), findsOneWidget);
      await t.ensureVisible(find.text('Guardar contraseña')); // se llega desplazando, con el teclado abierto
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    });

    testWidgets('si el enlace vence mientras escribía, vuelve a pedir el enlace', (t) async {
      final s = await abrir(t);
      await hastaLaClave(t, s);
      s.tokenEstado = 'expirado';
      await escribir(t, 'Nueva contraseña', 'Guanabana2026!');
      await escribir(t, 'Repite la contraseña', 'Guanabana2026!');
      await tocar(t, 'Guardar contraseña');
      expect(find.textContaining('venció'), findsOneWidget);
      expect(find.text('Pedir otro enlace'), findsOneWidget);
    });
  });
}
