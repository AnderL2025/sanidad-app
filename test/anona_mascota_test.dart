import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sanidad_uleam/config/asistente.dart';
import 'package:sanidad_uleam/screens/chatbot_screen.dart';
import 'package:sanidad_uleam/services/api_client.dart';
import 'package:sanidad_uleam/services/cambios.dart';
import 'package:sanidad_uleam/services/chatbot_service.dart';
import 'package:sanidad_uleam/widgets/anona_mascota.dart';
import 'package:shared_preferences/shared_preferences.dart';

ChatbotService servicio() => ChatbotService(
  api: ApiClient(
    cliente: MockClient(
      (r) async => http.Response.bytes(
        utf8.encode(jsonEncode({
          'respuesta': 'La antracnosis es una enfermedad causada por un hongo. ¿Desea conocer su prevención?',
          'intencion': 'consulta_tecnica',
          'fuentes': [],
          'sugerencias': [],
          'advertencias': [],
          'datos_usados': {'menu': false},
        })),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      ),
    ),
  ),
);

Widget chat({bool reducir = false}) => MaterialApp(
  builder: (c, child) => MediaQuery(data: MediaQuery.of(c).copyWith(disableAnimations: reducir), child: child!),
  home: ChatbotScreen(servicio: servicio(), cargarLotes: () async => const []),
);

AnonaMascotaState mascota(WidgetTester t) => t.state<AnonaMascotaState>(find.byType(AnonaMascota));

/// Avanza unos cuadros sin esperar a que todo se quede quieto (Anona flota en bucle).
Future<void> cuadros(WidgetTester t, [int ms = 600]) async {
  await t.pump();
  await t.pump(Duration(milliseconds: ms));
}

void main() {
  setUp(() {
    sanidadSinConexion.value = false;
    FlutterSecureStorage.setMockInitialValues({'access_token': 'tok'});
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('la bienvenida muestra a Anona grande con su saludo y el avatar en la cabecera', (t) async {
    await t.pumpWidget(chat());
    await cuadros(t, 1600);
    expect(find.byType(AnonaMascota), findsOneWidget);
    expect(find.text('¡Hola! Soy ${AsistenteConfig.nombre}. ¿En qué le ayudo?'), findsOneWidget);
    expect(find.descendant(of: find.byType(AppBar), matching: find.byType(AnonaAvatar)), findsOneWidget);
    expect(mascota(t).animando, isTrue); // flota y respira
  });

  testWidgets('se inclina según el dedo y vuelve sola a su posición', (t) async {
    await t.pumpWidget(chat());
    await cuadros(t, 1600);
    final zona = t.getRect(find.byKey(const Key('anona_mascota')));
    final g = await t.startGesture(zona.centerRight - const Offset(10, 0));
    await t.pump();
    await g.moveTo(zona.topRight + const Offset(-10, 10));
    await t.pump();
    final inc = mascota(t).inclinacion;
    expect(inc.dx, greaterThan(0.5));
    expect(inc.dy, lessThan(-0.5));
    await g.up();
    await t.pump();
    for (var i = 0; i < 30; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(mascota(t).inclinacion.distance, lessThan(0.02));
  });

  testWidgets('en el resto del chat Anona es un avatar estático: al salir de la bienvenida no queda ninguna animación', (t) async {
    await t.pumpWidget(chat());
    await cuadros(t);
    expect(mascota(t).animando, isTrue);
    await t.enterText(find.byKey(const Key('entrada_chat')), '¿Qué es la antracnosis?');
    await t.tap(find.byKey(const Key('enviar_chat')));
    // Si quedara una animación activa, pumpAndSettle no terminaría (falla por tiempo).
    await t.pumpAndSettle();
    expect(find.byType(AnonaMascota), findsNothing);
    expect(find.byType(AnonaAvatar), findsNWidgets(2)); // cabecera + junto a la respuesta
    expect(t.binding.transientCallbackCount, 0);
  });

  testWidgets('al salir de la pantalla no quedan animaciones activas', (t) async {
    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) => TextButton(
            onPressed: () => Navigator.of(c).push(MaterialPageRoute<void>(builder: (_) => ChatbotScreen(servicio: servicio(), cargarLotes: () async => const []))),
            child: const Text('abrir'),
          ),
        ),
      ),
    );
    await t.tap(find.text('abrir'));
    await cuadros(t, 800);
    expect(mascota(t).animando, isTrue);
    t.state<NavigatorState>(find.byType(Navigator)).pop();
    await t.pumpAndSettle();
    expect(find.byType(AnonaMascota), findsNothing);
    expect(t.binding.transientCallbackCount, 0);
  });

  testWidgets('se detiene con la app en segundo plano y sigue al volver', (t) async {
    await t.pumpWidget(chat());
    await cuadros(t);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await t.pump();
    expect(mascota(t).animando, isFalse);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pump();
    expect(mascota(t).animando, isTrue);
  });

  testWidgets('respeta «reducir animaciones»: quieta, sin inclinarse y con el saludo visible', (t) async {
    await t.pumpWidget(chat(reducir: true));
    await t.pumpAndSettle(); // termina: no hay animaciones en bucle
    expect(mascota(t).animando, isFalse);
    expect(find.text('¡Hola! Soy ${AsistenteConfig.nombre}. ¿En qué le ayudo?'), findsOneWidget);
    await t.drag(find.byKey(const Key('anona_mascota')), const Offset(60, -40));
    await t.pump();
    expect(mascota(t).inclinacion, Offset.zero);
  });

  test('las imágenes de Anona son WebP con canal alfa y livianas (≤ 60 KB c/u, < 300 KB en total)', () {
    var total = 0;
    for (final ruta in [AsistenteConfig.imagen, AsistenteConfig.avatar]) {
      final b = File(ruta).readAsBytesSync();
      total += b.length;
      expect(String.fromCharCodes(b.sublist(0, 4)), 'RIFF');
      expect(String.fromCharCodes(b.sublist(8, 12)), 'WEBP');
      // VP8X con la bandera de alfa (bit 4 del byte 20) = transparencia real.
      expect(String.fromCharCodes(b.sublist(12, 16)), 'VP8X');
      expect(b[20] & 0x10, 0x10, reason: '$ruta debe tener canal alfa');
      expect(b.length, lessThanOrEqualTo(60 * 1024));
    }
    expect(total, lessThan(300 * 1024));
  });
}
