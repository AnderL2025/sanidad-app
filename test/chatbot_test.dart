import 'dart:async';
import 'dart:convert';
import 'package:material_ui/material_ui.dart';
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
import 'package:sanidad_uleam/services/voz_service.dart';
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
  int fallasDeRed = 0; // las próximas N peticiones fallan por red (para probar el reintento automático)
  http.Response Function(Map<String, dynamic> cuerpo) responder = (c) => _json(respuesta('Respuesta a: ${c['mensaje']}'));

  /// Sugerencias de la portada (GET /chatbot/sugerencias); null = el servidor falla y la app usa las fijas.
  List<Map<String, String>>? sugerenciasInicio = [
    {'texto': '¿Qué labores tengo hoy?', 'pregunta': '¿Qué labores tengo pendientes?'},
    {'texto': '¿Qué plantas están graves?', 'pregunta': '¿Qué plantas están graves?'},
  ];
  final pedidasSugerencias = <String>[];
  /// Avisos del «Resumen de hoy» (GET /chatbot/avisos).
  List<Map<String, dynamic>> avisosHoy = const [];

  late final cliente = MockClient((r) async {
    if (sinRed) throw http.ClientException('sin conexión');
    if (fallasDeRed > 0 && r.method == 'POST') {
      fallasDeRed--;
      throw http.ClientException('sin conexión');
    }
    if (r.method == 'GET' && r.url.path == '/api/v1/chatbot/sugerencias') {
      pedidasSugerencias.add(r.url.query);
      if (sugerenciasInicio == null) return http.Response('error', 500);
      return _json({'sugerencias': sugerenciasInicio});
    }
    if (r.method == 'GET' && r.url.path == '/api/v1/chatbot/avisos') return _json({'avisos': avisosHoy});
    final cuerpo = jsonDecode(r.body) as Map<String, dynamic>;
    // Sin expect aquí: puede correr durante un pumpAndSettle (p. ej. un envío lanzado por el micrófono).
    if (r.url.path != '/api/v1/chatbot/preguntas') throw StateError('ruta inesperada: ${r.url.path}');
    if (r.headers['Authorization'] != 'Bearer tok') throw StateError('falta el token');
    peticiones.add(cuerpo);
    if (retener != null) await retener!.future;
    return responder(cuerpo);
  });
}

/// Abre el chat. Por defecto con «reducir animaciones» (Anona quieta) para poder usar pumpAndSettle en la bienvenida;
/// las animaciones de Anona se prueban en anona_mascota_test.dart.
Future<ServidorChat> abrir(WidgetTester t, {List<Lote> lotes = const [], ReconocedorVoz? voz, bool? envioAutomatico}) async {
  final s = ServidorChat();
  await t.pumpWidget(
    MaterialApp(
      builder: (c, child) => MediaQuery(data: MediaQuery.of(c).copyWith(disableAnimations: true), child: child!),
      home: ChatbotScreen(
        servicio: ChatbotService(api: ApiClient(cliente: s.cliente)),
        cargarLotes: () async => lotes,
        reconocedor: voz,
        envioAutomatico: envioAutomatico,
      ),
    ),
  );
  await t.pumpAndSettle();
  return s;
}

/// Reconocedor de voz simulado: sin micrófono real; la prueba dicta el texto parcial y el final.
class VozFalsa implements ReconocedorVoz {
  bool disponible = true;
  List<String> locales = const ['en_US', 'es_ES', 'es_EC'];
  String? idiomaUsado;
  void Function(String, bool)? _cb;
  bool _escuchando = false;
  int cancelaciones = 0;
  int detenciones = 0;

  void decir(String texto, {bool fin = false}) {
    _cb?.call(texto, fin);
    if (fin) _escuchando = false;
  }

  @override
  Future<bool> inicializar() async => disponible;
  @override
  Future<List<String>> idiomas() async => locales;
  @override
  Future<void> escuchar({required String idioma, required void Function(String, bool) alTexto, Duration silencio = const Duration(seconds: 3)}) async {
    idiomaUsado = idioma;
    _cb = alTexto;
    _escuchando = true;
  }

  @override
  Future<void> detener() async {
    detenciones++;
    _escuchando = false;
  }

  @override
  Future<void> cancelar() async {
    cancelaciones++;
    _escuchando = false;
  }

  @override
  bool get escuchando => _escuchando;
}

/// Toca el micrófono y, si sale la explicación del permiso (primera vez), continúa.
Future<void> tocarMicrofono(WidgetTester t) async {
  await t.tap(find.byKey(const Key('microfono_chat')));
  await t.pumpAndSettle();
  if (find.text('Continuar').evaluate().isNotEmpty) {
    await t.tap(find.text('Continuar'));
    await t.pumpAndSettle();
  }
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

  testWidgets('sugerencias largas: saltan de línea en vez de cortarse y se pueden tocar', (t) async {
    final s = await abrir(t);
    const larga = '¿Existe riesgo de enfermedades en el Lote 1 (T001-L1) durante esta semana?';
    s.responder = (c) => _json(respuesta('Hola', sugerencias: [larga]));
    await escribir(t, 'hola');
    await t.pumpAndSettle();
    final texto = t.widget<Text>(find.text(larga));
    expect(texto.maxLines, isNull, reason: 'acabado: crece a las líneas que hagan falta');
    expect(texto.softWrap, isTrue);
    expect(t.getSize(find.ancestor(of: find.text(larga), matching: find.byType(InkWell)).first).width,
        lessThanOrEqualTo(t.view.physicalSize.width / t.view.devicePixelRatio));
    await t.tap(find.text(larga));
    await t.pumpAndSettle();
    expect(s.peticiones.last['mensaje'], larga);
  });

  testWidgets('hallazgo nuevo: muestra «Copiar reporte» y «Registrar afectación»; copiar avisa', (t) async {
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
    expect(find.text('Registrar afectación'), findsOneWidget);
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

  testWidgets('«Resumen de hoy»: cada aviso lanza su pregunta; sin avisos no se muestra la tarjeta', (t) async {
    final s0 = await abrir(t);
    expect(find.byKey(const Key('resumen_hoy')), findsNothing);
    expect(s0.peticiones, isEmpty);
    final s = ServidorChat()
      ..avisosHoy = [
        {'tipo': 'labor_atrasada', 'texto': 'Tratamiento del perforador: atrasada 18 días', 'pregunta': '¿Qué labores tengo pendientes?', 'lote_id': 1},
      ];
    await t.pumpWidget(MaterialApp(
      builder: (c, child) => MediaQuery(data: MediaQuery.of(c).copyWith(disableAnimations: true), child: child!),
      home: ChatbotScreen(key: UniqueKey(), servicio: ChatbotService(api: ApiClient(cliente: s.cliente)), cargarLotes: () async => const []),
    ));
    await t.pumpAndSettle();
    expect(find.text('Resumen de hoy'), findsOneWidget);
    await t.tap(find.text('Tratamiento del perforador: atrasada 18 días'));
    await t.pumpAndSettle();
    expect(s.peticiones.single['mensaje'], '¿Qué labores tengo pendientes?');
  });

  testWidgets('un error de red se reintenta solo una vez', (t) async {
    final s = await abrir(t);
    s.fallasDeRed = 1;
    await escribir(t, 'hola');
    await t.pump();
    await t.pump(const Duration(seconds: 2));
    await t.pumpAndSettle();
    expect(find.text('Respuesta a: hola'), findsOneWidget);
    expect(find.byKey(const Key('error_chat')), findsNothing);
  });

  testWidgets('a los 20 s ofrece reintentar; la respuesta vieja se descarta', (t) async {
    final s = await abrir(t);
    final vieja = s.retener = Completer<void>();
    await escribir(t, 'hola');
    await t.pump(const Duration(seconds: 21));
    expect(find.byKey(const Key('aviso_lento')), findsOneWidget);
    s.retener = null;
    await t.tap(find.text('Reintentar'));
    await t.pumpAndSettle();
    vieja.complete(); // llega tarde: se descarta
    await t.pumpAndSettle();
    expect(s.peticiones.length, 2);
    expect(find.text('Respuesta a: hola'), findsOneWidget); // una sola respuesta, no dos
  });

  testWidgets('doble toque en enviar: una sola petición', (t) async {
    final s = await abrir(t);
    s.retener = Completer<void>();
    await t.enterText(find.byKey(const Key('entrada_chat')), 'hola');
    await t.tap(find.byKey(const Key('enviar_chat')));
    await t.tap(find.byKey(const Key('enviar_chat')), warnIfMissed: false);
    await t.pump();
    s.retener!.complete();
    s.retener = null;
    await t.pumpAndSettle();
    expect(s.peticiones.length, 1);
  });

  group('micrófono', () {
    test('idioma: es_EC, luego es_419, luego es_ES', () {
      expect(elegirIdioma(['en_US', 'es_ES', 'es_EC']), 'es_EC');
      expect(elegirIdioma(['es_ES', 'es-419']), 'es-419');
      expect(elegirIdioma(['en_US', 'es_ES']), 'es_ES');
      expect(elegirIdioma(['es_MX']), 'es_MX');
      expect(elegirIdioma(['en_US']), '');
    });

    testWidgets('primera vez explica el permiso; el texto parcial va al campo; no envía nada hasta que la persona envía', (t) async {
      final voz = VozFalsa();
      final s = await abrir(t, voz: voz);
      await t.tap(find.byKey(const Key('microfono_chat')));
      await t.pumpAndSettle();
      expect(find.text('Dictar tu pregunta'), findsOneWidget);
      await t.tap(find.text('Continuar'));
      await t.pumpAndSettle();
      expect(voz.idiomaUsado, 'es_EC');
      expect(find.byKey(const Key('microfono_escuchando')), findsOneWidget);
      voz.decir('qué es la');
      await t.pump();
      expect(find.text('qué es la'), findsOneWidget);
      voz.decir('qué es la antracnosis', fin: true);
      await t.pump();
      expect(find.text('qué es la antracnosis'), findsOneWidget);
      expect(s.peticiones, isEmpty, reason: 'los parciales nunca se envían; el envío automático está apagado');
      await t.tap(find.byKey(const Key('microfono_chat')));
      await t.pumpAndSettle();
      expect(find.text('Dictar tu pregunta'), findsNothing, reason: 'la explicación solo sale la primera vez');
    });

    testWidgets('sin permiso o sin reconocedor: mensaje claro y el teclado sigue funcionando', (t) async {
      final voz = VozFalsa()..disponible = false;
      final s = await abrir(t, voz: voz);
      await tocarMicrofono(t);
      expect(find.textContaining('No pude usar el micrófono'), findsOneWidget);
      ScaffoldMessenger.of(t.element(find.byType(Scaffold).first)).hideCurrentSnackBar();
      await t.pumpAndSettle();
      await escribir(t, 'hola');
      await t.pumpAndSettle();
      expect(s.peticiones.single['mensaje'], 'hola');
    });

    testWidgets('envío automático encendido: una sola petición al terminar de hablar', (t) async {
      final voz = VozFalsa();
      final s = await abrir(t, voz: voz, envioAutomatico: true);
      await tocarMicrofono(t);
      voz.decir('cómo están');
      await t.pump();
      voz.decir('cómo están los sensores', fin: true);
      await t.pump();
      await t.pump(const Duration(milliseconds: 50));
      await t.pumpAndSettle();
      expect(s.peticiones.length, 1);
      expect(s.peticiones.single['mensaje'], 'cómo están los sensores');
    });

    testWidgets('no queda escuchando al salir de la pantalla ni al pasar a segundo plano', (t) async {
      final voz = VozFalsa();
      await abrir(t, voz: voz);
      await tocarMicrofono(t);
      expect(voz.escuchando, isTrue);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await t.pump();
      expect(voz.escuchando, isFalse);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.tap(find.byKey(const Key('microfono_chat')));
      await t.pumpAndSettle();
      expect(voz.escuchando, isTrue);
      await t.pumpWidget(const MaterialApp(home: SizedBox()));
      expect(voz.escuchando, isFalse);
      expect(voz.cancelaciones, greaterThanOrEqualTo(2));
    });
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
    await t.pump();
    await t.pump(const Duration(seconds: 2)); // el reintento automático (1 s) también falla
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
