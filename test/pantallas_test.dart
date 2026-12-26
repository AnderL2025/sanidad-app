import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sanidad_uleam/models/afectacion_enfermedad.dart';
import 'package:sanidad_uleam/models/enfermedad.dart';
import 'package:sanidad_uleam/models/lote.dart';
import 'package:sanidad_uleam/models/planta.dart';
import 'package:sanidad_uleam/models/tarea.dart';
import 'package:sanidad_uleam/screens/mis_tareas_screen.dart';
import 'package:sanidad_uleam/screens/pendientes_screen.dart';
import 'package:sanidad_uleam/screens/perfil_screen.dart';
import 'package:sanidad_uleam/screens/registrar_afectacion_screen.dart';
import 'package:sanidad_uleam/screens/registrar_seguimiento_screen.dart';
import 'package:sanidad_uleam/screens/registrar_tratamiento_screen.dart';
import 'package:sanidad_uleam/screens/tarea_inspeccion_screen.dart';
import 'package:sanidad_uleam/services/cambios.dart';
import 'package:sanidad_uleam/services/cliente_http.dart';
import 'package:sanidad_uleam/services/fotos_evidencia.dart';
import 'package:sanidad_uleam/services/sanidad_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

/// Datos como los de la base de prueba: afectación 4 (perforador, planta 16) y tarea 56.
Map<String, dynamic> afectacionJson({int id = 4, int planta = 16, String estado = 'ABIERTA', List<Map<String, dynamic>> eventos = const []}) => {
      'id': id,
      'lote_id': 1,
      'planta_id': planta,
      'codigo_planta': 'T001-L1-F03C04',
      'codigo_lote': 'T001-L1',
      'nombre_lote': 'Lote 1',
      'tipo': 'PLAGA',
      'nombre': 'Perforador del fruto',
      'fecha_deteccion': '2026-10-14T17:00:00.000Z',
      'severidad': 'SEVERA',
      'estado': estado,
      'eventos': eventos,
    };

/// DEF-23: afectación ya tratada (en la labor 56), la única que admite cualquier resultado de reinspección.
Map<String, dynamic> afectacionTratada({int id = 4}) => afectacionJson(id: id, estado: 'EN_SEGUIMIENTO', eventos: [
      {'id': 8, 'tipo_evento': 'TRATAMIENTO', 'tarea_id': 56, 'insumo_id': 5, 'estado': 'REGISTRADO'},
    ])
      ..['tratamientos'] = 1;

TareaSanidad tareaTratamiento() => TareaSanidad.fromJson({
      'id': 56,
      'lote_id': 1,
      'lote': 'Lote 1',
      'tipo': 'Tratamiento Fitosanitario',
      'estado': 'PENDIENTE',
      'plantas': [
        {'id': 16, 'codigo_planta': 'T001-L1-F03C04'},
      ],
      'insumos': [
        {'insumo_id': 5, 'nombre': 'Insecticida', 'unidad': 'L', 'cantidad_planificada': 0.2},
      ],
    });

TareaSanidad tareaInspeccion() => TareaSanidad.fromJson({
      'id': 39,
      'lote_id': 1,
      'tipo': 'Inspeccion Fitosanitaria',
      'estado': 'PENDIENTE',
      'plantas': [
        {'id': 16, 'codigo_planta': 'T001-L1-F03C04'},
      ],
    });

class Servidor {
  final enviados = <http.Request>[];
  dynamic afectaciones = [afectacionJson()];
  http.Response? Function(http.Request r)? rechazo;
  bool tareasCaidas = false; // el sistema de tareas no responde
  bool sanidadCaida = false; // el backend de Sanidad no responde
  bool sinLaborDeTratamiento = false; // DEF-23: mis-tareas sin la labor de tratamiento 56
  Map<String, dynamic>? tarea39; // GET /agronomia/tareas/39 (null = 404, como un ERP que no responde ese dato)
  List<Map<String, dynamic>>? plazos; // GET /fitosanitario/reinspeccion-dias (null = 404, servidor anterior)

  http.Response _json(dynamic d, [int c = 200]) => http.Response.bytes(utf8.encode(jsonEncode(d)), c, headers: {'content-type': 'application/json; charset=utf-8'});

  late final cliente = MockClient((r) async {
    final ruta = r.url.path;
    if (tareasCaidas && ruta.startsWith('/agronomia')) throw http.ClientException('sin conexión');
    if (sanidadCaida && ruta.startsWith('/api')) throw http.ClientException('sin conexión');
    if (r.method != 'GET') {
      enviados.add(r);
      return rechazo?.call(r) ?? _json({});
    }
    if (ruta.endsWith('/fitosanitario/afectaciones')) return _json(afectaciones);
    if (ruta.endsWith('/fitosanitario/afectaciones-abiertas')) return _json(afectaciones);
    if (ruta.endsWith('/insumos')) {
      return _json([
        {'id': 5, 'nombre': 'Insecticida (perforador del fruto)', 'unidad': 'L', 'stock_actual': 1.5, 'estado': 'ACTIVO'},
        {'id': 4, 'nombre': 'Fungicida cúprico', 'unidad': 'L', 'stock_actual': 9.5, 'estado': 'ACTIVO'},
      ]);
    }
    if (ruta.endsWith('/mis-tareas')) {
      return _json([
        if (!sinLaborDeTratamiento)
          {'id': 56, 'lote_id': 1, 'lote': 'Lote 1', 'tipo': 'Tratamiento Fitosanitario', 'app_registro': 'SANIDAD', 'estado': 'PENDIENTE', 'observacion': 'Tratamiento del perforador', 'fecha_fin': '2026-10-28', 'plantas': [{'id': 16, 'codigo_planta': 'T001-L1-F03C04'}]},
        {'id': 39, 'lote_id': 1, 'tipo': 'Inspeccion Fitosanitaria', 'app_registro': 'SANIDAD', 'estado': 'PENDIENTE', 'plantas': []},
        {'id': 70, 'lote_id': 1, 'tipo': 'Riego', 'app_registro': 'PRODUCCION', 'estado': 'PENDIENTE'},
      ]);
    }
    if (ruta.endsWith('/lotes')) {
      return _json([
        {'id': 1, 'codigo_lote': 'T001-L1', 'nombre_lote': 'Lote 1'},
      ]);
    }
    if (ruta.endsWith('/plantas')) {
      return _json([
        {'id': 16, 'lote_id': 1, 'codigo_planta': 'T001-L1-F03C04'},
      ]);
    }
    if (ruta.endsWith('/tareas/39') && tarea39 != null) return _json(tarea39);
    if (ruta.endsWith('/resumen')) return _json({'lotes': [], 'plantas': []});
    if (ruta.endsWith('/fitosanitario/reinspeccion-dias') && plazos != null) return _json(plazos);
    if (ruta.endsWith('/catalogo/enfermedades')) {
      return _json([
        {'id': 1, 'codigo': 'antracnosis', 'nombreComun': 'Antracnosis', 'nombreCientifico': 'Colletotrichum', 'nivelImportancia': 'Alto'},
      ]);
    }
    return _json({}, 404);
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    sanidadSinConexion.value = false;
    datosLocalesDesde.value = null;
    FlutterSecureStorage.setMockInitialValues({'access_token': 'tok', 'usuario_sesion': jsonEncode({'id': 12, 'nombres': 'E', 'apellidos': 'N', 'rol': 'ESTUDIANTE'})});
    SharedPreferences.setMockInitialValues({});
    // SQLite no existe en las pruebas: la caché y los pendientes responden vacío.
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

  /// Abre la pantalla en un teléfono pequeño (360 × 740): si algo se desborda, la prueba falla.
  Future<void> abrir(WidgetTester t, Servidor s, Widget Function() pantalla) async {
    t.view.physicalSize = const Size(360, 740);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    ClienteHttp.instancia = s.cliente;
    addTearDown(ClienteHttp.cerrar);
    await t.pumpWidget(MaterialApp(home: Builder(builder: (context) {
        return Scaffold(
          body: Center(
            child: FilledButton(
              child: const Text('abrir'),
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => pantalla())),
            ),
          ),
        );
      })));
    await t.tap(find.text('abrir'));
    await t.pumpAndSettle();
  }

  Future<void> tocar(WidgetTester t, Finder f) async {
    // Las listas se construyen a medida que se ve: si aún no existe, se desplaza hasta encontrarlo.
    if (f.evaluate().isEmpty) await t.scrollUntilVisible(f, 200, scrollable: find.byType(Scrollable).first);
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    await t.tap(f);
    await t.pumpAndSettle();
  }

  group('Labores fitosanitarias', () {
    testWidgets('lista solo las de Sanidad', (t) async {
      await abrir(t, Servidor(), () => const MisTareasScreen());
      expect(find.text('Tratamiento Fitosanitario'), findsOneWidget);
      expect(find.text('Inspeccion Fitosanitaria'), findsOneWidget);
      expect(find.text('Riego'), findsNothing);
      expect(find.text('Lote 1 · F3 · C4'), findsOneWidget);
    });

    testWidgets('si el sistema de tareas no responde lo explica y permite reintentar', (t) async {
      final s = Servidor()..tareasCaidas = true;
      await abrir(t, s, () => const MisTareasScreen());
      expect(find.text('Labores fitosanitarias'), findsOneWidget);
      expect(find.text('No se pudieron cargar las labores asignadas. Tus registros siguen funcionando.'), findsOneWidget);
      expect(find.textContaining('No se pudo conectar'), findsNothing);

      s.tareasCaidas = false;
      await tocar(t, find.text('Reintentar'));
      expect(find.text('Tratamiento Fitosanitario'), findsOneWidget);
    });
  });

  group('Pendientes', () {
    testWidgets('lleva directo a la labor si existe y explica cuando no', (t) async {
      final s = Servidor()
        ..afectaciones = [
          afectacionJson(),
          afectacionJson(id: 7, planta: 9, estado: 'ABIERTA'),
        ];
      await abrir(t, s, () => const PendientesScreen());
      expect(find.text('Por tratar · 2'), findsOneWidget);
      expect(find.text('Registrar tratamiento'), findsOneWidget); // la tarea 56 cubre la planta 16
      // MEJ-04: el aviso ya no va en cada tarjeta sino una vez al pie del grupo, con cuántas les falta.
      expect(find.text('Sin labor asignada: el docente debe planificarla.'), findsNothing);
      expect(find.text('1 sin labor de tratamiento asignada todavía: el docente debe planificarla.'), findsOneWidget);
    });

    testWidgets('sin el sistema de tareas la lista igual se muestra', (t) async {
      final s = Servidor()..tareasCaidas = true;
      await abrir(t, s, () => const PendientesScreen());
      expect(find.text('Por tratar · 1'), findsOneWidget);
    });

    testWidgets('sin pendientes lo dice', (t) async {
      await abrir(t, Servidor()..afectaciones = [], () => const PendientesScreen());
      expect(find.text('No hay pendientes'), findsOneWidget);
    });
  });

  testWidgets('Perfil muestra el rol legible y pide confirmación para salir', (t) async {
    await abrir(t, Servidor(), () => const PerfilScreen());
    expect(find.text('Estudiante'), findsOneWidget);
    expect(find.text('ESTUDIANTE'), findsNothing);
    await tocar(t, find.text('Cerrar sesión'));
    expect(find.text('¿Cerrar sesión?'), findsOneWidget);
    await t.tap(find.text('Cancelar'));
    await t.pumpAndSettle();
    expect(find.text('¿Cerrar sesión?'), findsNothing);
  });

  group('Registrar tratamiento', () {
    testWidgets('trae el insumo planificado y la única afectación, y valida los campos', (t) async {
      final s = Servidor();
      await abrir(t, s, () => RegistrarTratamientoScreen(tarea: tareaTratamiento()));
      expect(find.textContaining('Perforador del fruto'), findsOneWidget);
      expect(find.textContaining('Stock disponible: 1,5 L'), findsOneWidget);
      expect(find.textContaining('Planificado: 0,2 L'), findsOneWidget);

      await tocar(t, find.text('Registrar y finalizar labor'));
      expect(find.text('Obligatorio'), findsNWidgets(2));
      expect(s.enviados, isEmpty);
    });

    testWidgets('no deja gastar más que el stock', (t) async {
      final s = Servidor();
      await abrir(t, s, () => RegistrarTratamientoScreen(tarea: tareaTratamiento()));
      final campos = find.byType(TextFormField);
      await t.enterText(campos.at(0), '2,5');
      await t.enterText(campos.at(1), '2');
      await tocar(t, find.text('Registrar y finalizar labor'));
      expect(find.text('Supera el stock disponible'), findsOneWidget);
      expect(s.enviados, isEmpty);
    });

    testWidgets('registra tratamiento, gasto y finaliza la tarea', (t) async {
      final s = Servidor();
      await abrir(t, s, () => RegistrarTratamientoScreen(tarea: tareaTratamiento()));
      final campos = find.byType(TextFormField);
      await t.enterText(campos.at(0), '2,5');
      await t.enterText(campos.at(1), '0,2');
      await tocar(t, find.text('Registrar y finalizar labor'));
      expect(find.text('¿Registrar tratamiento?'), findsOneWidget);
      expect(find.text('F3 · C4 · Insecticida (perforador del fruto) · 2,5 g/L\nGasto: 0,2 L'), findsOneWidget);
      await t.tap(find.text('Registrar'));
      await t.pumpAndSettle();
      expect(s.enviados.map((r) => r.url.path), [
        '/api/v1/fitosanitario/afectaciones/4/tratamientos',
        '/agronomia/tareas/56/insumos',
        '/agronomia/tareas/56/estado',
      ]);
      expect(jsonDecode(s.enviados[0].body)['dosis'], 2.5);
      expect(find.text('abrir'), findsOneWidget); // volvió a la lista
    });

    testWidgets('si el gasto falla avisa qué falta y la pantalla sigue abierta', (t) async {
      final s = Servidor()..rechazo = (r) => r.url.path.endsWith('/insumos') ? http.Response(jsonEncode({'message': 'No hay stock'}), 400, headers: {'content-type': 'application/json; charset=utf-8'}) : null;
      await abrir(t, s, () => RegistrarTratamientoScreen(tarea: tareaTratamiento()));
      final campos = find.byType(TextFormField);
      await t.enterText(campos.at(0), '2,5');
      await t.enterText(campos.at(1), '0,2');
      await tocar(t, find.text('Registrar y finalizar labor'));
      await t.tap(find.text('Registrar'));
      await t.pumpAndSettle();
      expect(find.textContaining('falta el gasto de insumo'), findsOneWidget);
      expect(find.text('Registrar gasto y finalizar'), findsOneWidget);
      expect(s.enviados.where((r) => r.method == 'PATCH'), isEmpty);
    });

    testWidgets('al volver a una tarea con el tratamiento enviado continúa sin duplicarlo', (t) async {
      final s = Servidor()
        ..afectaciones = [
          afectacionJson(estado: 'EN_SEGUIMIENTO', eventos: [
            {'id': 8, 'tipo_evento': 'TRATAMIENTO', 'tarea_id': 56, 'insumo_id': 5, 'dosis': 2.5, 'dosis_unidad': 'g/L', 'estado': 'REGISTRADO'},
          ]),
        ];
      await abrir(t, s, () => RegistrarTratamientoScreen(tarea: tareaTratamiento()));
      expect(find.textContaining('ya está registrado'), findsOneWidget);
      expect(find.text('Registrar gasto y finalizar'), findsOneWidget);
    });

    testWidgets('sin afectaciones activas lo explica en vez de mostrar el formulario', (t) async {
      final s = Servidor()..afectaciones = [];
      await abrir(t, s, () => RegistrarTratamientoScreen(tarea: tareaTratamiento()));
      expect(find.textContaining('no tiene afectaciones activas'), findsOneWidget);
    });
  });

  group('Sin conexión en las labores', () {
    testWidgets('si se corta tras el tratamiento, lo demás queda en la cola y no se muestra error', (t) async {
      final s = Servidor();
      await abrir(t, s, () => RegistrarTratamientoScreen(tarea: tareaTratamiento()));
      final campos = find.byType(TextFormField);
      await t.enterText(campos.at(0), '2,5');
      await t.enterText(campos.at(1), '0,2');
      await tocar(t, find.text('Registrar y finalizar labor'));
      s.tareasCaidas = true;
      await t.tap(find.text('Registrar'));
      await t.pump();
      await t.pumpAndSettle();
      expect(find.text('Guardado en el teléfono. Se enviará cuando haya conexión.'), findsOneWidget);
      await t.tap(find.text('Entendido'));
      await t.pumpAndSettle();
      expect(find.text('abrir'), findsOneWidget);
      expect(s.enviados.single.url.path, '/api/v1/fitosanitario/afectaciones/4/tratamientos');
    });

    testWidgets('la reinspección sin red se guarda en el dispositivo', (t) async {
      final s = Servidor()..sanidadCaida = true;
      await abrir(t, s, () => RegistrarSeguimientoScreen(afectacion: AfectacionEnfermedad.fromJson(afectacionTratada()), tarea: tareaInspeccion()));
      await tocar(t, find.text('Mejoró'));
      await tocar(t, find.text('Guardar reinspección'));
      expect(s.enviados, isEmpty); // con el servidor caído no se pierde nada
      expect(find.text('Guardado en el teléfono. Se enviará cuando haya conexión.'), findsOneWidget);
    });

    testWidgets('finalizar una inspección sin red queda en la cola', (t) async {
      final s = Servidor()
        ..afectaciones = [
          afectacionJson(estado: 'RESUELTA', eventos: [
            {'id': 9, 'tipo_evento': 'SEGUIMIENTO', 'tarea_id': 39, 'resultado': 'CONTROLADA', 'estado': 'REGISTRADO'},
          ]),
        ];
      await abrir(t, s, () => TareaInspeccionScreen(tarea: tareaInspeccion()));
      await tocar(t, find.text('Finalizar labor'));
      s.tareasCaidas = true;
      await t.tap(find.text('Finalizar'));
      await t.pump();
      await t.pumpAndSettle();
      expect(find.text('Guardado en el teléfono. Se enviará cuando haya conexión.'), findsOneWidget);
    });
  });

  group('Registrar afectación', () {
    Lote lote() => Lote.fromJson({'id': 1, 'codigo_lote': 'T001-L1', 'nombre_lote': 'Lote 1'});
    Planta planta() => Planta.fromJson({'id': 16, 'lote_id': 1, 'codigo_planta': 'T001-L1-F03C04'});

    Future<void> llenar(WidgetTester t) async {
      await tocar(t, find.byType(DropdownButtonFormField<Enfermedad>));
      await t.tap(find.textContaining('Antracnosis').last);
      await t.pumpAndSettle();
      await tocar(t, find.text('Severa'));
      await t.enterText(find.byType(TextFormField), 'Manchas en hojas');
      await tocar(t, find.text('Guardar Registro'));
      expect(find.text('¿Guardar registro?'), findsOneWidget);
      expect(find.textContaining('Antracnosis · F3 · C4 · Severa'), findsOneWidget);
      // v13: toda detección pide al menos una foto de evidencia; sin ella se avisa en la misma confirmación.
      expect(find.textContaining('pide 1 foto de evidencia y no tomaste ninguna'), findsOneWidget);
      await t.tap(find.text('Guardar'));
      await t.pump();
      await t.pumpAndSettle();
    }

    testWidgets('exige ficha, severidad y observación', (t) async {
      final s = Servidor();
      await abrir(t, s, () => RegistrarAfectacionScreen(lote: lote(), planta: planta()));
      await tocar(t, find.text('Guardar Registro'));
      expect(find.text('Selecciona una enfermedad del catálogo.'), findsOneWidget);
      expect(s.enviados, isEmpty);
    });

    testWidgets('registra la detección con planta, ficha y severidad', (t) async {
      final s = Servidor();
      await abrir(t, s, () => RegistrarAfectacionScreen(lote: lote(), planta: planta()));
      await llenar(t);
      expect(find.text('Registro guardado'), findsOneWidget);
      final b = jsonDecode(s.enviados.single.body) as Map<String, dynamic>;
      expect(b['planta_id'], 16);
      expect(b['catalogo_id'], 1);
      expect(b['severidad'], 'SEVERA');
      expect(b.containsKey('tarea_id'), isFalse); // hallazgo fuera de una labor
    });

    // DEF-13: dentro de una labor la foto mínima es obligatoria (antes se podía «Guardar igual»).
    testWidgets('DEF-13: dentro de una labor sin foto no se guarda', (t) async {
      final s = Servidor();
      await abrir(t, s, () => RegistrarAfectacionScreen(lote: lote(), planta: planta(), tareaId: 39));
      await tocar(t, find.byType(DropdownButtonFormField<Enfermedad>));
      await t.tap(find.textContaining('Antracnosis').last);
      await t.pumpAndSettle();
      await tocar(t, find.text('Severa'));
      await t.enterText(find.byType(TextFormField), 'Manchas en hojas');
      await tocar(t, find.text('Guardar Registro'));
      expect(find.text('¿Guardar registro?'), findsNothing);
      expect(find.textContaining('Esta labor pide 1 foto de evidencia: toma 1 foto antes de guardar.'), findsOneWidget);
      expect(s.enviados, isEmpty);
    });

    testWidgets('dentro de una labor, con su foto, lleva su tarea_id', (t) async {
      final anterior = FotosEvidencia.instance;
      FotosEvidencia.instanciaDePrueba = _CamaraFalsa();
      addTearDown(() => FotosEvidencia.instanciaDePrueba = anterior);
      final s = Servidor();
      await abrir(t, s, () => RegistrarAfectacionScreen(lote: lote(), planta: planta(), tareaId: 39));
      await tocar(t, find.text('Tomar foto'));
      expect(find.text('Fotos: 1 de 1'), findsOneWidget);
      await tocar(t, find.byType(DropdownButtonFormField<Enfermedad>));
      await t.tap(find.textContaining('Antracnosis').last);
      await t.pumpAndSettle();
      await tocar(t, find.text('Severa'));
      await t.enterText(find.byType(TextFormField), 'Manchas en hojas');
      await tocar(t, find.text('Guardar Registro'));
      expect(find.textContaining('Antracnosis · F3 · C4 · Severa · 1 foto'), findsOneWidget);
      await t.tap(find.text('Guardar'));
      await t.pump();
      await t.pumpAndSettle();
      expect(jsonDecode(s.enviados.single.body)['tarea_id'], 39);
      expect(find.text('Volver a la labor'), findsOneWidget);
    });

    testWidgets('sin red se guarda en el dispositivo', (t) async {
      final s = Servidor();
      await abrir(t, s, () => RegistrarAfectacionScreen(lote: lote(), planta: planta()));
      s.sanidadCaida = true;
      await llenar(t);
      expect(find.text('Guardado en el teléfono. Se enviará cuando haya conexión.'), findsOneWidget);
      expect(find.text('Entendido'), findsOneWidget);
    });
  });

  group('Reinspección', () {
    AfectacionEnfermedad a() => AfectacionEnfermedad.fromJson(afectacionTratada());

    testWidgets('DEF-23: sin tratamiento solo se puede cerrar como falsa alarma', (t) async {
      final s = Servidor();
      await abrir(t, s, () => RegistrarSeguimientoScreen(afectacion: AfectacionEnfermedad.fromJson(afectacionJson()), tarea: tareaInspeccion()));
      for (final r in ['Mejoró', 'Sin cambios', 'Empeoró', 'Controlada']) {
        expect(find.text(r), findsNothing, reason: r);
      }
      expect(find.text('Descartada (falsa alarma)'), findsOneWidget);
      expect(find.textContaining('todavía no tiene tratamiento'), findsOneWidget);
      await tocar(t, find.text('Descartada (falsa alarma)'));
      await tocar(t, find.text('Guardar reinspección'));
      await t.tap(find.text('Cerrar'));
      await t.pumpAndSettle();
      expect(jsonDecode(s.enviados.single.body)['resultado'], 'DESCARTADA');
    });

    testWidgets('exige resultado', (t) async {
      final s = Servidor();
      await abrir(t, s, () => RegistrarSeguimientoScreen(afectacion: a(), tarea: tareaInspeccion()));
      await tocar(t, find.text('Guardar reinspección'));
      expect(find.text('Indica el resultado de la reinspección.'), findsOneWidget);
      expect(s.enviados, isEmpty);
    });

    testWidgets('CONTROLADA pide confirmación y envía el resultado sin severidad', (t) async {
      final s = Servidor();
      await abrir(t, s, () => RegistrarSeguimientoScreen(afectacion: a(), tarea: tareaInspeccion()));
      await tocar(t, find.text('Controlada'));
      await tocar(t, find.text('Guardar reinspección'));
      expect(find.text('¿Cerrar afectación?'), findsOneWidget);
      expect(find.text('Perforador del fruto · F3 · C4 · Controlada'), findsOneWidget);
      await t.tap(find.text('Cerrar'));
      await t.pumpAndSettle();
      final b = jsonDecode(s.enviados.single.body) as Map<String, dynamic>;
      expect(s.enviados.single.url.path, '/api/v1/fitosanitario/afectaciones/4/seguimientos');
      expect(b['resultado'], 'CONTROLADA');
      expect(b['tarea_id'], 39);
      expect(b.containsKey('severidad'), isFalse);
    });
  });

  group('Tarea de inspección', () {
    testWidgets('no finaliza mientras falte reinspeccionar una afectación de sus plantas', (t) async {
      final s = Servidor()..afectaciones = [afectacionTratada()];
      await abrir(t, s, () => TareaInspeccionScreen(tarea: tareaInspeccion()));
      await tocar(t, find.text('Finalizar labor'));
      expect(find.text('Falta reinspeccionar 1 afectación activa.'), findsOneWidget);
      expect(s.enviados, isEmpty);
    });

    testWidgets('DEF-23: una afectación ABIERTA ofrece «Registrar tratamiento», no la reinspección, y abre la labor de tratamiento', (t) async {
      final s = Servidor(); // afectación 4 ABIERTA, sin tratamiento; mis-tareas trae el tratamiento 56 de la planta 16
      await abrir(t, s, () => TareaInspeccionScreen(tarea: tareaInspeccion()));
      expect(find.text('Registrar reinspección'), findsNothing);
      expect(find.text('Fue falsa alarma'), findsOneWidget);
      await tocar(t, find.text('Registrar tratamiento'));
      expect(find.byType(RegistrarTratamientoScreen), findsOneWidget);
    });

    testWidgets('DEF-23: sin labor de tratamiento asignada no ofrece el botón y lo explica una vez', (t) async {
      // Segunda vuelta (22/12): antes el botón salía y al tocarlo avisaba que no había labor. Ahora no se muestra.
      final s = Servidor()..sinLaborDeTratamiento = true;
      await abrir(t, s, () => TareaInspeccionScreen(tarea: tareaInspeccion()));
      expect(find.text('Registrar tratamiento'), findsNothing);
      expect(find.text('Fue falsa alarma'), findsOneWidget);
      expect(find.textContaining('No tiene una asignada todavía: aquí solo puedes cerrarla si resultó falsa alarma.'), findsOneWidget);
    });

    testWidgets('DEF-23: una afectación por tratar no impide finalizar la inspección', (t) async {
      final s = Servidor()
        ..afectaciones = [afectacionJson()]
        ..tarea39 = {'id': 39, 'estado': 'PENDIENTE', 'fotos_minimas': 1, 'fotos_faltantes': 0};
      await abrir(t, s, () => TareaInspeccionScreen(tarea: tareaInspeccion()));
      await tocar(t, find.text('Finalizar labor'));
      expect(find.textContaining('Falta reinspeccionar'), findsNothing);
      expect(find.text('¿Finalizar labor?'), findsOneWidget);
    });

    testWidgets('caso del simulador: la afectación que detectó esta misma labor y luego se trató sí exige reinspección', (t) async {
      // Lo que sirve el simulador con SIM_REINSPECCION=39:16: la labor 39 trae la planta 16, y la
      // afectación 4 se detectó en la labor 39 y después se trató en la 56.
      final s = Servidor()
        ..afectaciones = [
          {
            ...afectacionJson(estado: 'EN_SEGUIMIENTO', eventos: [
              {'id': 8, 'tipo_evento': 'TRATAMIENTO', 'tarea_id': 56, 'insumo_id': 5, 'estado': 'REGISTRADO'},
            ]),
            'tarea_id': 39,
          },
        ];
      await abrir(t, s, () => TareaInspeccionScreen(tarea: tareaInspeccion()));
      expect(find.text('Registrar reinspección'), findsOneWidget);
      await tocar(t, find.text('Finalizar labor'));
      expect(find.text('Falta reinspeccionar 1 afectación activa.'), findsOneWidget);
      expect(s.enviados, isEmpty);
    });

    testWidgets('labor de todo el lote: pide confirmación explícita si quedan afectaciones sin reinspeccionar', (t) async {
      // DEF-22: sin ningún evento en la labor, después de confirmar se pide la foto del lote (contrato del 28/11).
      final anterior = FotosEvidencia.instance;
      FotosEvidencia.instanciaDePrueba = _CamaraFalsa();
      addTearDown(() => FotosEvidencia.instanciaDePrueba = anterior);
      final s = Servidor()..afectaciones = [afectacionTratada()];
      await abrir(t, s, () => TareaInspeccionScreen(tarea: TareaSanidad.fromJson({'id': 39, 'lote_id': 1, 'tipo': 'Inspeccion Fitosanitaria', 'plantas': []})));
      expect(find.text('Labor de todo el lote: reinspecciona las activas antes de finalizar.'), findsOneWidget);
      await tocar(t, find.text('Finalizar labor'));
      expect(find.text('¿Finalizar sin reinspeccionar todo?'), findsOneWidget);
      expect(find.text('Quedan 1 afectación activa del lote sin reinspeccionar.'), findsOneWidget);
      await t.tap(find.text('Cancelar'));
      await t.pumpAndSettle();
      expect(s.enviados, isEmpty);
      await tocar(t, find.text('Finalizar labor'));
      await t.tap(find.text('Finalizar igual'));
      await t.pumpAndSettle();
      expect(find.text('Inspección sin hallazgos'), findsOneWidget);
      await tocar(t, find.text('Tomar foto'));
      await t.tap(find.widgetWithText(ElevatedButton, 'Guardar foto y finalizar'));
      await t.pumpAndSettle();
      expect(s.enviados.single.url.path, '/agronomia/tareas/39/estado');
    });

    // DEF-22: contrato del 28/11 — inspección sin hallazgos: foto del lote con tarea_id antes de finalizar.
    testWidgets('sin hallazgos: antes de finalizar pide la foto del lote y, con ella, finaliza', (t) async {
      final anterior = FotosEvidencia.instance;
      FotosEvidencia.instanciaDePrueba = _CamaraFalsa();
      addTearDown(() => FotosEvidencia.instanciaDePrueba = anterior);
      final s = Servidor()
        ..afectaciones = []
        ..tarea39 = {'id': 39, 'estado': 'PENDIENTE', 'fotos_minimas': 1, 'fotos_faltantes': 1};
      await abrir(t, s, () => TareaInspeccionScreen(tarea: tareaInspeccion()));
      expect(find.text('Sin hallazgos: al finalizar se pide una foto del lote como constancia de la revisión.'), findsOneWidget);
      await tocar(t, find.text('Finalizar labor'));
      expect(find.text('Inspección sin hallazgos'), findsOneWidget);
      final guardar = find.widgetWithText(ElevatedButton, 'Guardar foto y finalizar');
      expect(t.widget<ElevatedButton>(guardar).onPressed, isNull, reason: 'sin foto no se puede');
      expect(s.enviados, isEmpty);
      await tocar(t, find.text('Tomar foto'));
      expect(find.text('Fotos: 1 de 1'), findsOneWidget);
      await t.tap(guardar);
      await t.pumpAndSettle();
      expect(s.enviados.map((r) => '${r.method} ${r.url.path}'), ['PATCH /agronomia/tareas/39/estado']);
    });

    testWidgets('sin hallazgos y la foto del lote ya subida (fotos_faltantes 0): no la vuelve a pedir', (t) async {
      final s = Servidor()
        ..afectaciones = []
        ..tarea39 = {'id': 39, 'estado': 'PENDIENTE', 'fotos_minimas': 1, 'fotos_faltantes': 0};
      await abrir(t, s, () => TareaInspeccionScreen(tarea: tareaInspeccion()));
      await tocar(t, find.text('Finalizar labor'));
      expect(find.text('Inspección sin hallazgos'), findsNothing);
      expect(find.text('Sin hallazgos: las plantas quedan como sanas.'), findsOneWidget);
    });

    testWidgets('con eventos en la labor no pide la foto del lote', (t) async {
      final s = Servidor()
        ..afectaciones = [
          afectacionJson(estado: 'RESUELTA', eventos: [
            {'id': 9, 'tipo_evento': 'SEGUIMIENTO', 'tarea_id': 39, 'resultado': 'CONTROLADA', 'estado': 'REGISTRADO'},
          ]),
        ]
        ..tarea39 = {'id': 39, 'estado': 'PENDIENTE', 'fotos_minimas': 1, 'fotos_faltantes': 0};
      await abrir(t, s, () => TareaInspeccionScreen(tarea: tareaInspeccion()));
      await tocar(t, find.text('Finalizar labor'));
      expect(find.text('Inspección sin hallazgos'), findsNothing);
    });

    testWidgets('con la reinspección hecha sí finaliza', (t) async {
      final s = Servidor()
        ..afectaciones = [
          afectacionJson(estado: 'RESUELTA', eventos: [
            {'id': 9, 'tipo_evento': 'SEGUIMIENTO', 'tarea_id': 39, 'resultado': 'CONTROLADA', 'estado': 'REGISTRADO'},
          ]),
        ];
      await abrir(t, s, () => TareaInspeccionScreen(tarea: tareaInspeccion()));
      expect(find.text('Reinspeccionada: Controlada'), findsOneWidget);
      await tocar(t, find.text('Finalizar labor'));
      await t.tap(find.text('Finalizar'));
      await t.pumpAndSettle();
      expect(s.enviados.single.url.path, '/agronomia/tareas/39/estado');
    });
  });
}

/// Cámara falsa para las pantallas: entrega una foto sin abrir nada y no escribe en la cola (SQLite no existe aquí).
class _CamaraFalsa extends FotosEvidencia {
  @override
  Future<FotoTomada?> tomarFoto() async =>
      FotoTomada(uuid: SanidadService.nuevoUuid(), ruta: 'foto-falsa.jpg', tomadaEn: isoConZona(DateTime.now()), bytes: 300 * 1024);

  @override
  Future<void> encolar(List<FotoTomada> fotos, {required String eventoLocalId, int? tareaId, String descripcion = ''}) async {}

  @override
  Future<void> descartarTomada(FotoTomada f) async {}
}
