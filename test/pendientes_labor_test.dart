import 'dart:convert';
import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sanidad_uleam/models/registro_pendiente.dart';
import 'package:sanidad_uleam/models/tarea.dart';
import 'package:sanidad_uleam/screens/pendientes_screen.dart';
import 'package:sanidad_uleam/screens/registrar_seguimiento_screen.dart';
import 'package:sanidad_uleam/screens/tarea_inspeccion_screen.dart';
import 'package:sanidad_uleam/services/almacenamiento_local.dart';
import 'package:sanidad_uleam/services/cambios.dart';
import 'package:sanidad_uleam/services/cliente_http.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'pantallas_test.dart' show Servidor, afectacionJson, afectacionTratada;

/// MEJ-02, MEJ-03, MEJ-04, MEJ-06, MEJ-08 y DEF-29 en las pantallas, con la cola del teléfono de verdad
/// (SQLite en un archivo temporal), igual que la prueba de Sincronización.
///
/// El servidor de prueba trae en mis-tareas la labor de inspección 39 (de todo el lote 1) y la de
/// tratamiento 56 (planta 16).
RegistroPendiente reinspeccionEnCola(int afectacionId, {String estado = EstadoCola.pendiente}) => RegistroPendiente(
      localId: 'seg-$afectacionId',
      usuarioId: 12,
      loteId: 1,
      plantaId: 16,
      enfermedadId: 'PERFORADOR',
      enfermedadNombre: 'Perforador del fruto',
      codigoLote: 'T001-L1',
      codigoPlanta: 'T001-L1-F03C04',
      fechaDeteccion: '2026-12-20T17:00:00.000Z',
      observacion: '',
      creadoEn: '2026-12-20T12:00:00.000',
      operacion: OperacionCola.seguimiento,
      tareaId: 39,
      estado: estado,
      error: estado == EstadoCola.error ? 'La afectación no admite ese resultado' : null,
      carga: {'afectacion_id': afectacionId, 'resultado': 'MEJORO'},
    );

/// Otra afectación tratada, en otra planta y detectada después: su reinspección va segunda en la lista.
Map<String, dynamic> otraTratada() => {
      ...afectacionTratada(id: 5),
      'planta_id': 17,
      'codigo_planta': 'T001-L1-F05C02',
      'nombre': 'Antracnosis',
      'tipo': 'ENFERMEDAD',
      'fecha_deteccion': '2026-10-20T17:00:00.000Z',
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
  });

  setUp(() {
    sanidadSinConexion.value = false;
    datosLocalesDesde.value = null;
    FlutterSecureStorage.setMockInitialValues({'access_token': 'tok', 'usuario_sesion': jsonEncode({'id': 12, 'nombres': 'E', 'apellidos': 'N', 'rol': 'ESTUDIANTE'})});
    SharedPreferences.setMockInitialValues({});
  });

  /// Deja terminar lo que hace la base de datos (corre fuera del reloj falso) y luego los cuadros.
  /// No se usa pumpAndSettle mientras haya un indicador de carga: gira sin fin y nunca «se asienta».
  Future<void> asentar(WidgetTester t) async {
    bool cargando() => find.byWidgetPredicate((w) => w is ProgressIndicator).evaluate().isNotEmpty;
    for (var i = 0; i < 80; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
      await t.pump(const Duration(milliseconds: 50));
      if (i >= 2 && !cargando()) break;
    }
    if (!cargando()) await t.pumpAndSettle();
  }

  Future<void> abrir(WidgetTester t, Servidor s, Widget pantalla, {List<RegistroPendiente> cola = const []}) async {
    t.view.physicalSize = const Size(360, 740);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.runAsync(() async {
      dir = await Directory.systemTemp.createTemp('sanidad_pend_');
      await AlmacenamientoLocal.instance.reiniciarParaPruebas('${dir.path}/local.db');
      if (cola.isNotEmpty) await AlmacenamientoLocal.instance.agregarPendientes(cola);
    });
    addTearDown(() async {
      await t.runAsync(() async {
        await AlmacenamientoLocal.instance.reiniciarParaPruebas('${dir.path}/fin.db');
        await dir.delete(recursive: true);
      });
    });
    ClienteHttp.instancia = s.cliente;
    addTearDown(ClienteHttp.cerrar);
    await t.pumpWidget(MaterialApp(home: Builder(builder: (context) {
      return Scaffold(
        body: Center(
          child: FilledButton(
            child: const Text('abrir'),
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => pantalla)),
          ),
        ),
      );
    })));
    await t.tap(find.text('abrir'));
    await asentar(t);
  }

  Future<void> tocar(WidgetTester t, Finder f) async {
    if (f.evaluate().isEmpty) await t.scrollUntilVisible(f, 200, scrollable: find.byType(Scrollable).first);
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    await t.tap(f);
    await asentar(t);
  }

  group('Pendientes · reinspecciones', () {
    testWidgets('MEJ-02: «Registrar reinspección» abre el formulario de esa afectación, no la labor entera', (t) async {
      final s = Servidor()..afectaciones = [afectacionTratada(), otraTratada()];
      await abrir(t, s, const PendientesScreen());
      expect(find.text('Reinspecciones pendientes · 2'), findsOneWidget);
      await tocar(t, find.text('Registrar reinspección').at(1));
      expect(find.byType(TareaInspeccionScreen), findsNothing);
      final form = t.widget<RegistrarSeguimientoScreen>(find.byType(RegistrarSeguimientoScreen));
      expect(form.afectacion.registroId, 5, reason: 'la segunda tarjeta es la antracnosis de la planta 17');
      expect(form.tarea.id, 39);
    });

    testWidgets('MEJ-02: al guardar vuelve a Pendientes, la tarjeta sale y el contador baja', (t) async {
      final s = Servidor()..afectaciones = [afectacionTratada(), otraTratada()];
      // El servidor ya no la trae como activa cuando recibe la reinspección CONTROLADA.
      s.rechazo = (r) {
        if (r.url.path.endsWith('/afectaciones/4/seguimientos')) s.afectaciones = [otraTratada()];
        return null;
      };
      await abrir(t, s, const PendientesScreen());
      await tocar(t, find.text('Registrar reinspección').first);
      await tocar(t, find.text('Controlada'));
      await tocar(t, find.text('Guardar reinspección'));
      await t.tap(find.text('Cerrar'));
      await asentar(t);
      expect(find.byType(RegistrarSeguimientoScreen), findsNothing);
      expect(find.byType(PendientesScreen), findsOneWidget);
      expect(find.text('Reinspecciones pendientes · 1'), findsOneWidget);
      expect(find.text('Perforador del fruto · Severidad severa'), findsNothing);
      expect(find.text('Tienes 1 reinspección por hacer'), findsOneWidget);
    });

    testWidgets('MEJ-02: al volver sin guardar la tarjeta sigue', (t) async {
      final s = Servidor()..afectaciones = [afectacionTratada(), otraTratada()];
      await abrir(t, s, const PendientesScreen());
      await tocar(t, find.text('Registrar reinspección').first);
      await t.pageBack();
      await asentar(t);
      expect(find.text('Reinspecciones pendientes · 2'), findsOneWidget);
      expect(s.enviados, isEmpty);
    });

    testWidgets('MEJ-03: con labor asignada avisa arriba y el aviso lleva a la sección', (t) async {
      // Muchas por tratar delante: la sección de reinspecciones queda lejos, fuera de la pantalla.
      final s = Servidor()
        ..afectaciones = [
          for (var i = 0; i < 8; i++) afectacionJson(id: 20 + i, planta: 30 + i),
          afectacionTratada(),
        ];
      await abrir(t, s, const PendientesScreen());
      final aviso = find.text('Tienes 1 reinspección por hacer');
      expect(aviso, findsOneWidget);
      expect(find.text('Reinspecciones pendientes · 1').hitTestable(), findsNothing);
      await t.tap(aviso);
      await t.pumpAndSettle();
      expect(find.text('Reinspecciones pendientes · 1').hitTestable(), findsOneWidget);
    });

    testWidgets('MEJ-03/MEJ-04: sin labor asignada no avisa y lo dice una vez al pie del grupo', (t) async {
      final s = Servidor()
        ..tareasCaidas = true // sin labores: nadie le asignó la reinspección
        ..afectaciones = [afectacionTratada(), otraTratada()];
      await abrir(t, s, const PendientesScreen());
      expect(find.text('Reinspecciones pendientes · 2'), findsOneWidget);
      expect(find.textContaining('reinspecciones por hacer'), findsNothing);
      expect(find.text('Registrar reinspección'), findsNothing);
      expect(find.text('Ninguna tiene labor de reinspección asignada todavía: el docente debe planificarla.'), findsOneWidget);
    });

    testWidgets('MEJ-03: entra con animación, salvo que el teléfono pida reducir movimiento', (t) async {
      final animado = find.ancestor(of: find.text('Tienes 1 reinspección por hacer'), matching: find.byType(TweenAnimationBuilder<double>));
      await abrir(t, Servidor()..afectaciones = [afectacionTratada()], const PendientesScreen());
      expect(animado, findsOneWidget);
    });

    testWidgets('MEJ-03: con «reducir movimiento» aparece sin animación', (t) async {
      t.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
      await abrir(t, Servidor()..afectaciones = [afectacionTratada()], const PendientesScreen());
      expect(find.text('Tienes 1 reinspección por hacer'), findsOneWidget);
      expect(find.ancestor(of: find.text('Tienes 1 reinspección por hacer'), matching: find.byType(TweenAnimationBuilder<double>)), findsNothing);
    });

    testWidgets('DEF-29: lo guardado en la cola sin enviar no se vuelve a pedir', (t) async {
      final s = Servidor()..afectaciones = [afectacionTratada(), otraTratada()];
      await abrir(t, s, const PendientesScreen(), cola: [reinspeccionEnCola(4)]);
      expect(find.text('Reinspecciones pendientes · 1'), findsOneWidget);
      expect(find.text('Tienes 1 reinspección por hacer'), findsOneWidget);
    });

    testWidgets('DEF-29: una reinspección que el servidor rechazó sigue pendiente', (t) async {
      final s = Servidor()..afectaciones = [afectacionTratada(), otraTratada()];
      await abrir(t, s, const PendientesScreen(), cola: [reinspeccionEnCola(4, estado: EstadoCola.error)]);
      expect(find.text('Reinspecciones pendientes · 2'), findsOneWidget);
    });
  });

  group('Labor de inspección · grupos', () {
    TareaSanidad delLote() => TareaSanidad.fromJson({'id': 39, 'lote_id': 1, 'tipo': 'Inspeccion Fitosanitaria', 'plantas': []});

    Map<String, dynamic> revisadaEnEstaLabor() => afectacionJson(id: 8, planta: 18, estado: 'RESUELTA', eventos: [
          {'id': 9, 'tipo_evento': 'SEGUIMIENTO', 'tarea_id': 39, 'resultado': 'CONTROLADA', 'estado': 'REGISTRADO'},
        ]);

    testWidgets('MEJ-06/MEJ-08: tres grupos en orden, con su contador, y cuántas quedan antes de finalizar', (t) async {
      final s = Servidor()..afectaciones = [revisadaEnEstaLabor(), afectacionJson(id: 7, planta: 9), afectacionTratada()];
      await abrir(t, s, TareaInspeccionScreen(tarea: delLote()));
      expect(find.text('Afectaciones del lote · 3'), findsOneWidget);
      expect(find.text('Afectaciones a reinspeccionar'), findsNothing);
      final grupos = ['Por reinspeccionar · 1', 'Por tratar · 1', 'Ya revisadas · 1'];
      final ys = [for (final g in grupos) t.getTopLeft(find.text(g)).dy];
      expect(ys, orderedEquals([...ys]..sort()), reason: 'primero lo que hay que hacer, al final lo hecho');
      // MEJ-07: el porqué del grupo «Por tratar» se explica una sola vez.
      expect(find.textContaining('solo puedes cerrarlas si resultaron falsa alarma'), findsOneWidget);
      expect(find.text('Por tratar: todavía no tiene tratamiento.'), findsNothing);
      expect(find.text('Reinspeccionada: Controlada'), findsOneWidget);
      // MEJ-08: se avisa antes del botón; la regla de finalizar no cambia (labor de todo el lote: pide confirmación).
      await t.scrollUntilVisible(find.text('Finalizar labor'), 200, scrollable: find.byType(Scrollable).first);
      expect(find.text('Queda 1 afectación por reinspeccionar.'), findsOneWidget);
      // El hallazgo dentro de la labor sigue ahí.
      expect(find.text('Registrar afectación'), findsOneWidget);
    });

    testWidgets('MEJ-06: los grupos vacíos no se muestran y sin pendientes no hay aviso', (t) async {
      final s = Servidor()..afectaciones = [revisadaEnEstaLabor()];
      await abrir(t, s, TareaInspeccionScreen(tarea: delLote()));
      expect(find.text('Ya revisadas · 1'), findsOneWidget);
      expect(find.textContaining('Por reinspeccionar'), findsNothing);
      expect(find.textContaining('Por tratar'), findsNothing);
      await t.scrollUntilVisible(find.text('Finalizar labor'), 200, scrollable: find.byType(Scrollable).first);
      expect(find.textContaining('por reinspeccionar.'), findsNothing);
    });

    testWidgets('una reinspección rechazada sigue en su grupo y cuenta como pendiente', (t) async {
      final s = Servidor()..afectaciones = [afectacionTratada()];
      await abrir(t, s, TareaInspeccionScreen(tarea: delLote()), cola: [reinspeccionEnCola(4, estado: EstadoCola.error)]);
      expect(find.text('Por reinspeccionar · 1'), findsOneWidget);
      expect(find.textContaining('No se pudo guardar esta reinspección'), findsOneWidget);
    });

    testWidgets('una falsa alarma rechazada no pasa a «Ya revisadas»: sigue por tratar', (t) async {
      final s = Servidor()..afectaciones = [afectacionJson()];
      await abrir(t, s, TareaInspeccionScreen(tarea: delLote()), cola: [reinspeccionEnCola(4, estado: EstadoCola.error)]);
      expect(find.text('Por tratar · 1'), findsOneWidget);
      expect(find.textContaining('Ya revisadas'), findsNothing);
    });

    testWidgets('una reinspección guardada sin enviar pasa a «Ya revisadas»', (t) async {
      final s = Servidor()..afectaciones = [afectacionTratada()];
      await abrir(t, s, TareaInspeccionScreen(tarea: delLote()), cola: [reinspeccionEnCola(4)]);
      expect(find.text('Ya revisadas · 1'), findsOneWidget);
      expect(find.text('Reinspección guardada: se enviará al volver la conexión.'), findsOneWidget);
    });
  });
}
