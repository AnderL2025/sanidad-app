import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sanidad_uleam/models/lote.dart';
import 'package:sanidad_uleam/models/mensaje_chat.dart';
import 'package:sanidad_uleam/screens/chatbot_screen.dart';
import 'package:sanidad_uleam/services/api_client.dart';
import 'package:sanidad_uleam/services/cambios.dart';
import 'package:sanidad_uleam/services/chatbot_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

http.Response _json(dynamic d, [int c = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(d)), c, headers: {'content-type': 'application/json; charset=utf-8'});

Map<String, dynamic> respuesta(
  String texto, {
  List<String> sugerencias = const [],
  List<String> advertencias = const [],
  bool menu = false,
  List<Map<String, String>>? fuentes,
}) => {
  'respuesta': texto,
  'intencion': 'consulta_tecnica',
  'fuentes':
      fuentes ??
      [
        {'tipo': 'conocimiento', 'titulo': 'Base de conocimientos › Enfermedades › Antracnosis › Síntomas', 'archivo': '02_ENFERMEDADES.md'},
      ],
  'sugerencias': sugerencias,
  'advertencias': advertencias,
  'datos_usados': {'menu': menu},
};

/// Servidor falso: guarda cada petición y responde según [responder].
class ServidorChat {
  final peticiones = <Map<String, dynamic>>[];
  Completer<void>? retener; // para ver el indicador de escritura
  bool sinRed = false;
  http.Response Function(Map<String, dynamic> cuerpo) responder = (c) => _json(respuesta('Respuesta a: ${c['mensaje']}'));

  /// Sugerencias de la portada (GET /chatbot/sugerencias); null = el servidor falla y la app usa las fijas.
  List<Map<String, String>>? sugerenciasInicio = [
    {'texto': '¿Qué labores tengo hoy?', 'pregunta': '¿Qué labores tengo pendientes?'},
    {'texto': '¿Qué plantas están graves?', 'pregunta': '¿Qué plantas están graves?'},
  ];
  final pedidasSugerencias = <String>[];

  late final cliente = MockClient((r) async {
    if (sinRed) throw http.ClientException('sin conexión');
    if (r.method == 'GET' && r.url.path == '/api/v1/chatbot/sugerencias') {
      pedidasSugerencias.add(r.url.query);
      if (sugerenciasInicio == null) return http.Response('error', 500);
      return _json({'sugerencias': sugerenciasInicio});
    }
    final cuerpo = jsonDecode(r.body) as Map<String, dynamic>;
    expect(r.url.path, '/api/v1/chatbot/preguntas');
    expect(r.headers['Authorization'], 'Bearer tok');
    peticiones.add(cuerpo);
    if (retener != null) await retener!.future;
    return responder(cuerpo);
  });
}

/// Abre el chat. Por defecto con «reducir animaciones» (Anona quieta) para poder usar pumpAndSettle en la bienvenida;
/// las animaciones de Anona se prueban en anona_mascota_test.dart.
Future<ServidorChat> abrir(WidgetTester t, {List<Lote> lotes = const []}) async {
  final s = ServidorChat();
  await t.pumpWidget(
    MaterialApp(
      builder: (c, child) => MediaQuery(data: MediaQuery.of(c).copyWith(disableAnimations: true), child: child!),
      home: ChatbotScreen(
        servicio: ChatbotService(api: ApiClient(cliente: s.cliente)),
        cargarLotes: () async => lotes,
      ),
    ),
  );
  await t.pumpAndSettle();
  return s;
}

Future<void> escribir(WidgetTester t, String texto) async {
  await t.enterText(find.byKey(const Key('entrada_chat')), texto);
  await t.tap(find.byKey(const Key('enviar_chat')));
}

void main() {
  setUp(() {
    sanidadSinConexion.value = false;
    FlutterSecureStorage.setMockInitialValues({'access_token': 'tok'});
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('envía la pregunta, muestra el indicador de escritura y luego la respuesta', (t) async {
    final s = await abrir(t);
    s.retener = Completer();
    await escribir(t, '¿Qué es la antracnosis?');
    await t.pump();
    expect(find.text('¿Qué es la antracnosis?'), findsOneWidget);
    expect(find.byKey(const Key('escribiendo')), findsOneWidget);
    s.retener!.complete();
    await t.pumpAndSettle();
    expect(find.byKey(const Key('escribiendo')), findsNothing);
    expect(find.text('Respuesta a: ¿Qué es la antracnosis?'), findsOneWidget);
    expect(s.peticiones.single, {'mensaje': '¿Qué es la antracnosis?'});
  });

  testWidgets('no muestra de dónde sale la información (fuentes)', (t) async {
    await abrir(t);
    await escribir(t, 'síntomas de antracnosis');
    await t.pumpAndSettle();
    expect(find.text('Respuesta a: síntomas de antracnosis'), findsOneWidget);
    expect(find.textContaining('Fuentes'), findsNothing);
    expect(find.textContaining('Antracnosis › Síntomas'), findsNothing);
    expect(find.byKey(const Key('fuentes')), findsNothing);
  });

  testWidgets('las sugerencias se tocan y se envían con el historial', (t) async {
    final s = await abrir(t);
    s.responder = (c) => _json(respuesta('Primera', sugerencias: ['Prevención de Antracnosis']));
    await escribir(t, 'antracnosis');
    await t.pumpAndSettle();
    s.responder = (c) => _json(respuesta('Segunda'));
    await t.tap(find.text('Prevención de Antracnosis'));
    await t.pumpAndSettle();
    expect(s.peticiones.last['mensaje'], 'Prevención de Antracnosis');
    expect(s.peticiones.last['historial'], [
      {'rol': 'usuario', 'texto': 'antracnosis'},
      {
        'rol': 'asistente',
        'texto': 'Primera',
        'sugerencias': ['Prevención de Antracnosis'],
      },
    ]);
    expect(find.text('Segunda'), findsOneWidget);
  });

  testWidgets('menú numerado: muestra los números y acepta que el usuario escriba «2»', (t) async {
    final s = await abrir(t);
    final ops = ['Síntomas de Alternariosis', 'Tratamiento de Alternariosis', 'Prevención de Alternariosis'];
    s.responder = (c) => _json(respuesta('¿Qué necesita saber?\n\n1. ${ops[0]}\n2. ${ops[1]}\n3. ${ops[2]}', sugerencias: ops, menu: true));
    await escribir(t, 'alternaria');
    await t.pumpAndSettle();
    expect(find.text('2. Tratamiento de Alternariosis'), findsOneWidget);
    await escribir(t, '2');
    await t.pumpAndSettle();
    expect(s.peticiones.last['mensaje'], '2');
    expect((s.peticiones.last['historial'] as List).last['sugerencias'], ops);
  });

  testWidgets('sugerencias largas: saltan de línea (máximo 2) en vez de cortarse y se pueden tocar', (t) async {
    final s = await abrir(t);
    const larga = '¿Existe riesgo de enfermedades en el Lote 1 (T001-L1) durante esta semana?';
    s.responder = (c) => _json(respuesta('Hola', sugerencias: [larga]));
    await escribir(t, 'hola');
    await t.pumpAndSettle();
    final texto = t.widget<Text>(find.text(larga));
    expect(texto.maxLines, 2);
    expect(texto.softWrap, isTrue);
    expect(t.getSize(find.ancestor(of: find.text(larga), matching: find.byType(ActionChip))).width,
        lessThanOrEqualTo(t.view.physicalSize.width / t.view.devicePixelRatio));
    await t.tap(find.text(larga));
    await t.pumpAndSettle();
    expect(s.peticiones.last['mensaje'], larga);
  });

  testWidgets('hallazgo nuevo: muestra «Copiar reporte» y «Registrar detección»; copiar avisa', (t) async {
    final s = await abrir(t);
    s.responder = (c) => _json({
          ...respuesta('Lo más parecido que tengo registrado es…'),
          'reporte': 'Reporte de hallazgo – 15/11/2026\nLote: Lote 1 (T001-L1)',
          'acciones': [
            {'tipo': 'registrar_deteccion', 'lote_id': 1, 'codigo_planta': 'T001-L1-F03C04'},
          ],
        });
    await escribir(t, 'Encontré un bicho que no conozco');
    await t.pumpAndSettle();
    expect(find.text('Copiar reporte'), findsOneWidget);
    expect(find.text('Registrar detección'), findsOneWidget);
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async => null);
    await t.tap(find.text('Copiar reporte'));
    await t.pumpAndSettle();
    expect(find.textContaining('Reporte copiado'), findsOneWidget);
  });

  test('el modelo lee el reporte y la acción de registrar', () {
    final r = RespuestaChat.fromJson({
      ...respuesta('x'),
      'reporte': 'r',
      'acciones': [
        {'tipo': 'registrar_deteccion', 'lote_id': 5, 'codigo_planta': null},
      ],
    });
    expect(r.reporte, 'r');
    expect(r.registrar?.loteId, 5);
    expect(r.registrar?.codigoPlanta, isNull);
  });

  for (final tam in const [Size(320, 560), Size(390, 780), Size(430, 1000)]) {
    testWidgets('portada en ${tam.width.toInt()}x${tam.height.toInt()}: sin desbordes, mascota completa y sugerencias del servidor', (t) async {
      t.view.physicalSize = tam * t.view.devicePixelRatio;
      addTearDown(t.view.resetPhysicalSize);
      await abrir(t);
      expect(t.takeException(), isNull);
      final selector = t.getRect(find.byKey(const Key('selector_lote')));
      final mascota = t.getRect(find.byKey(const Key('anona_transformacion')));
      expect(mascota.top, greaterThanOrEqualTo(selector.bottom), reason: 'la cabeza no debe quedar bajo el selector de lote');
      expect(find.text('¿Qué plantas están graves?'), findsOneWidget);
    });
  }

  testWidgets('portada: si el endpoint falla, muestra las sugerencias fijas; con un lote pide las de ese lote', (t) async {
    final s = ServidorChat()..sugerenciasInicio = null;
    await t.pumpWidget(MaterialApp(
      builder: (c, child) => MediaQuery(data: MediaQuery.of(c).copyWith(disableAnimations: true), child: child!),
      home: ChatbotScreen(servicio: ChatbotService(api: ApiClient(cliente: s.cliente)), cargarLotes: () async => [Lote.fromJson({'id': 1, 'codigo_lote': 'T001-L1', 'nombre_lote': 'Lote 1', 'estado': 'ACTIVO'})]),
    ));
    await t.pumpAndSettle();
    expect(find.text('Mi planta está mal'), findsOneWidget);
    await t.tap(find.byKey(const Key('selector_lote')));
    await t.pumpAndSettle();
    await t.tap(find.text('Lote 1 (T001-L1)').last);
    await t.pumpAndSettle();
    expect(s.pedidasSugerencias.last, 'lote_id=1');
  });

  testWidgets('conversación corta: pegada abajo; respuesta larga: se ve su inicio', (t) async {
    t.view.physicalSize = const Size(390, 700) * t.view.devicePixelRatio;
    addTearDown(t.view.resetPhysicalSize);
    final s = await abrir(t);
    await escribir(t, 'hola');
    await t.pumpAndSettle();
    final entrada = t.getRect(find.byKey(const Key('entrada_chat')));
    final ultima = t.getRect(find.text('Respuesta a: hola'));
    expect(entrada.top - ultima.bottom, lessThan(120), reason: 'no debe quedar un gran espacio en blanco debajo');
    final larga = 'INICIO de la respuesta. ${'Texto de relleno para una respuesta muy larga. ' * 60}FIN.';
    s.responder = (c) => _json(respuesta(larga));
    await escribir(t, 'dime algo largo');
    await t.pumpAndSettle();
    final inicio = t.getRect(find.textContaining('INICIO de la respuesta'));
    final lista = t.getRect(find.byKey(const Key('lista_chat')));
    expect(inicio.top, greaterThanOrEqualTo(lista.top - 1), reason: 'el inicio de la respuesta debe quedar visible');
    expect(inicio.top, lessThan(lista.top + 80));
  });

  testWidgets('el selector de lote es opcional y se envía como lote_id', (t) async {
    final s = await abrir(
      t,
      lotes: [Lote(id: 4, codigoLote: 'T001-L4', nombreLote: 'Lote 4', ubicacion: null, estado: 'ACTIVO')],
    );
    expect(find.text('Todos los lotes'), findsOneWidget);
    await t.tap(find.byKey(const Key('selector_lote')));
    await t.pumpAndSettle();
    await t.tap(find.text('Lote 4 (T001-L4)').last);
    await t.pumpAndSettle();
    await escribir(t, 'estado del lote');
    await t.pumpAndSettle();
    expect(s.peticiones.last['lote_id'], 4);
  });

  testWidgets('no muestra la caja de avisos técnicos (el aviso ya viene dentro del texto)', (t) async {
    final s = await abrir(t);
    s.responder = (c) => _json(respuesta('Las lecturas son del 26/10, así que no reflejan las condiciones de hoy.', advertencias: ['El modelo de lenguaje no está disponible']));
    await escribir(t, 'estado');
    await t.pumpAndSettle();
    expect(find.text('Las lecturas son del 26/10, así que no reflejan las condiciones de hoy.'), findsOneWidget);
    expect(find.byKey(const Key('advertencias')), findsNothing);
    expect(find.textContaining('modelo de lenguaje'), findsNothing);
  });

  testWidgets('sin conexión: mensaje claro, no queda enviado y se puede reintentar', (t) async {
    final s = await abrir(t);
    s.sinRed = true;
    await escribir(t, '¿Qué es la fumagina?');
    await t.pumpAndSettle();
    expect(find.byKey(const Key('error_chat')), findsOneWidget);
    expect(find.textContaining('necesita conexión'), findsOneWidget);
    expect(find.text('¿Qué es la fumagina?'), findsNothing); // no se encola ni se muestra como enviado
    expect(s.peticiones, isEmpty);
    s.sinRed = false;
    await t.tap(find.text('Reintentar'));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('error_chat')), findsNothing);
    expect(find.text('Respuesta a: ¿Qué es la fumagina?'), findsOneWidget);
  });

  testWidgets('error del servidor: muestra su mensaje', (t) async {
    final s = await abrir(t);
    s.responder = (c) => _json({'statusCode': 429, 'message': 'Demasiadas preguntas seguidas. Intente de nuevo en 30 segundos.'}, 429);
    await escribir(t, 'hola');
    await t.pumpAndSettle();
    expect(find.textContaining('Demasiadas preguntas seguidas'), findsOneWidget);
  });

  test('el modelo lee el contrato de la API', () {
    final r = RespuestaChat.fromJson(respuesta('x', sugerencias: ['a'], advertencias: ['b'], menu: true));
    expect(r.fuentes.single.tipo, 'conocimiento');
    expect(r.menu, isTrue);
    expect(MensajeChat.asistente(r).aTurno(), {
      'rol': 'asistente',
      'texto': 'x',
      'sugerencias': ['a'],
    });
  });
}
