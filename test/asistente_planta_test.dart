import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:sanidad_uleam/models/lote.dart';
import 'package:sanidad_uleam/models/planta.dart';
import 'package:sanidad_uleam/screens/chatbot_screen.dart';
import 'package:sanidad_uleam/screens/planta_detalle_screen.dart';
import 'package:sanidad_uleam/services/cambios.dart';
import 'package:sanidad_uleam/services/cliente_http.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

import 'pantallas_test.dart' show Servidor;

/// DEF-25 (pruebas en teléfono del 06/12): la ficha de la planta mostraba el asistente como «Próximamente» aunque
/// Anona ya existe. Las preguntas sugeridas deben abrir el chat y enviarse tal cual, con el lote de la planta.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    sanidadSinConexion.value = false;
    datosLocalesDesde.value = null;
    FlutterSecureStorage.setMockInitialValues({'access_token': 'tok', 'usuario_sesion': jsonEncode({'id': 12, 'nombres': 'E', 'apellidos': 'N', 'rol': 'ESTUDIANTE'})});
    SharedPreferences.setMockInitialValues({});
    databaseFactory = databaseFactorySqflitePlugin;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('com.tekartik.sqflite'), (c) async {
      switch (c.method) {
        case 'getDatabasesPath':
          return '/tmp';
        case 'openDatabase':
          return 1;
        case 'query':
          return {'columns': <String>[], 'rows': <List<Object?>>[]};
        case 'insert':
          return 1;
        case 'batch':
          return <Object?>[];
        default:
          return null;
      }
    });
  });

  Future<Servidor> abrirPlanta(WidgetTester t) async {
    t.view.physicalSize = const Size(360, 740);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final s = Servidor()
      ..rechazo = (r) => r.url.path.endsWith('/chatbot/preguntas')
          ? http.Response.bytes(utf8.encode(jsonEncode({'respuesta': 'Respuesta de Anona', 'intencion': 'consulta_tecnica', 'fuentes': [], 'sugerencias': [], 'advertencias': [], 'datos_usados': {}})), 200,
              headers: {'content-type': 'application/json; charset=utf-8'})
          : null;
    ClienteHttp.instancia = s.cliente;
    addTearDown(ClienteHttp.cerrar);
    await t.pumpWidget(MaterialApp(
      builder: (c, child) => MediaQuery(data: MediaQuery.of(c).copyWith(disableAnimations: true), child: child!),
      home: PlantaDetalleScreen(
        planta: Planta.fromJson({'id': 16, 'lote_id': 1, 'codigo_planta': 'T001-L1-F03C04'}),
        lote: Lote.fromJson({'id': 1, 'codigo_lote': 'T001-L1', 'nombre_lote': 'Lote 1'}),
      ),
    ));
    await t.pumpAndSettle();
    return s;
  }

  group('DEF-25 · asistente en la ficha de la planta', () {
    testWidgets('ya no dice «Próximamente»', (t) async {
      await abrirPlanta(t);
      expect(find.text('¿Cómo manejo Perforador del fruto?'), findsOneWidget);
      expect(find.textContaining('róximamente'), findsNothing);
    });

    testWidgets('tocar una pregunta abre Anona y la envía tal cual, con el lote de la planta', (t) async {
      final s = await abrirPlanta(t);
      final chip = find.text('¿Cómo manejo Perforador del fruto?');
      await t.ensureVisible(chip);
      await t.pumpAndSettle();
      await t.tap(chip);
      await t.pumpAndSettle();
      expect(find.byType(ChatbotScreen), findsOneWidget);
      final preguntas = s.enviados.where((r) => r.url.path.endsWith('/chatbot/preguntas')).toList();
      expect(preguntas, hasLength(1));
      final cuerpo = jsonDecode(preguntas.single.body) as Map<String, dynamic>;
      expect(cuerpo['mensaje'], '¿Cómo manejo Perforador del fruto?');
      expect(cuerpo['lote_id'], 1);
      expect(find.text('Respuesta de Anona'), findsOneWidget);
      expect(find.text('Lote 1 (T001-L1)'), findsOneWidget); // el selector muestra el lote de la planta
    });
  });
}
