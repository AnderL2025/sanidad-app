import 'dart:convert';
import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:sanidad_uleam/models/afectacion_enfermedad.dart';
import 'package:sanidad_uleam/models/lote.dart';
import 'package:sanidad_uleam/models/planta.dart';
import 'package:sanidad_uleam/models/registro_pendiente.dart';
import 'package:sanidad_uleam/screens/enfermedad_planta_screen.dart';
import 'package:sanidad_uleam/screens/home_screen.dart';
import 'package:sanidad_uleam/screens/mis_tareas_screen.dart';
import 'package:sanidad_uleam/screens/planta_detalle_screen.dart';
import 'package:sanidad_uleam/screens/registrar_tratamiento_screen.dart';
import 'package:sanidad_uleam/widgets/barra_de_vida.dart';
import 'package:sanidad_uleam/widgets/linea_de_vida.dart';
import 'package:sanidad_uleam/widgets/linea_eventos.dart';
import 'package:sanidad_uleam/widgets/tarjeta_registro.dart';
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
      // Muchas por tratar delante, con su labor de tratamiento (la 56, de la planta 16) para que ese grupo siga
      // primero: la sección de reinspecciones queda lejos, fuera de la pantalla.
      final s = Servidor()
        ..afectaciones = [
          for (var i = 0; i < 8; i++) afectacionJson(id: 20 + i),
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
      expect(find.textContaining('aquí solo puedes cerrarla si resultó falsa alarma'), findsOneWidget);
      expect(find.text('Registrar tratamiento'), findsNothing, reason: 'la labor de tratamiento 56 es de la planta 16, no de la 9');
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

  double arriba(WidgetTester t, String texto) => t.getTopLeft(find.text(texto)).dy;

  group('Segunda vuelta · Pendientes', () {
    testWidgets('4: las reinspecciones con labor van antes que «Por tratar» si ninguna por tratar tiene labor', (t) async {
      // La 7 (planta 9) no tiene labor de tratamiento: la 56 es de la planta 16. La reinspección sí tiene la 39.
      final s = Servidor()..afectaciones = [afectacionJson(id: 7, planta: 9), afectacionTratada()];
      await abrir(t, s, const PendientesScreen());
      expect(arriba(t, 'Reinspecciones pendientes · 1'), lessThan(arriba(t, 'Por tratar · 1')));
    });

    testWidgets('4: si las dos tienen algo que hacer, se mantiene «Por tratar» primero', (t) async {
      final s = Servidor()..afectaciones = [afectacionJson(), otraTratada()]; // la 4 tiene la labor de tratamiento 56
      await abrir(t, s, const PendientesScreen());
      expect(arriba(t, 'Por tratar · 1'), lessThan(arriba(t, 'Reinspecciones pendientes · 1')));
    });

    testWidgets('4: sin ninguna labor, el orden es el de siempre', (t) async {
      final s = Servidor()
        ..tareasCaidas = true
        ..afectaciones = [afectacionJson(id: 7, planta: 9), afectacionTratada()];
      await abrir(t, s, const PendientesScreen());
      expect(arriba(t, 'Por tratar · 1'), lessThan(arriba(t, 'Reinspecciones pendientes · 1')));
    });
  });

  group('Segunda vuelta · labores', () {
    testWidgets('3: con labor de tratamiento el botón está, y si al tocarlo ya no existe lo explica sin abrirla', (t) async {
      final s = Servidor()..afectaciones = [afectacionJson()];
      await abrir(t, s, TareaInspeccionScreen(tarea: tareaInspeccionDe16()));
      expect(find.text('Registrar tratamiento'), findsOneWidget);
      expect(find.textContaining('«Registrar tratamiento» te lleva a ella.'), findsOneWidget);
      s.sinLaborDeTratamiento = true; // la cerraron mientras la pantalla estaba abierta
      await tocar(t, find.text('Registrar tratamiento'));
      expect(find.byType(RegistrarTratamientoScreen), findsNothing);
      expect(find.text('Sin labor de tratamiento'), findsOneWidget);
    });

    testWidgets('5: cada labor dice cuántas tiene por reinspeccionar y por tratar, igual que su pantalla', (t) async {
      final s = Servidor()..afectaciones = [afectacionTratada(), otraTratada(), afectacionJson(id: 7, planta: 9)];
      await abrir(t, s, const MisTareasScreen());
      // La 39 es de todo el lote; la 56 (planta 16) ya trató la 4, así que no muestra cifras.
      expect(find.text('2 por reinspeccionar'), findsOneWidget);
      expect(find.text('1 por tratar'), findsOneWidget);
      await tocar(t, find.text('Inspeccion Fitosanitaria'));
      await t.scrollUntilVisible(find.text('Finalizar labor'), 200, scrollable: find.byType(Scrollable).first);
      expect(find.text('Quedan 2 afectaciones por reinspeccionar.'), findsOneWidget);
      expect(find.text('Por tratar · 1', skipOffstage: false), findsOneWidget);
    });

    testWidgets('5: lo guardado sin enviar en la labor ya no cuenta en su tarjeta', (t) async {
      final s = Servidor()..afectaciones = [afectacionTratada(), otraTratada()];
      await abrir(t, s, const MisTareasScreen(), cola: [reinspeccionEnCola(4)]);
      expect(find.text('1 por reinspeccionar'), findsOneWidget);
    });

    testWidgets('5: sin las afectaciones la lista se muestra igual, sin cifras', (t) async {
      final s = Servidor()
        ..sanidadCaida = true
        ..afectaciones = [afectacionTratada()];
      await abrir(t, s, const MisTareasScreen());
      expect(find.text('Inspeccion Fitosanitaria'), findsOneWidget);
      expect(find.textContaining('por reinspeccionar'), findsNothing);
    });
  });

  group('Segunda vuelta · historial', () {
    // Cuatro afectaciones ya curadas en 2025 alargan la línea; la última, abierta, queda fuera de la pantalla.
    List<Map<String, dynamic>> historia() => [
          for (var i = 0; i < 4; i++)
            {
              ...afectacionJson(id: 30 + i, estado: 'RESUELTA', eventos: [
                {'id': 100 + i, 'tipo_evento': 'SEGUIMIENTO', 'tarea_id': 39, 'resultado': 'CONTROLADA', 'estado': 'REGISTRADO', 'fecha': '2025-0${2 * i + 2}-10'},
              ]),
              'nombre': 'Antracnosis',
              'tipo': 'ENFERMEDAD',
              'fecha_deteccion': '2025-0${2 * i + 2}-01',
            },
          afectacionTratada(),
        ];

    Widget ficha() => PlantaDetalleScreen(
          planta: Planta.fromJson({'id': 16, 'lote_id': 1, 'codigo_planta': 'T001-L1-F03C04', 'fecha_siembra': '2025-01-01'}),
          lote: Lote.fromJson({'id': 1, 'codigo_lote': 'T001-L1', 'nombre_lote': 'Lote 1'}),
        );

    Future<void> tocarFinalDeLaBarra(WidgetTester t) async {
      final barra = find.byKey(const ValueKey('barra-de-vida'));
      await t.ensureVisible(barra);
      await t.pumpAndSettle();
      final r = t.getRect(barra);
      await t.tapAt(Offset(r.right - 3, r.center.dy)); // hoy: la afectación abierta
    }

    final capitulo = find.text('Afectada por Perforador del fruto');

    testWidgets('6: la barra está arriba del historial, se describe en una frase y tocar un tramo baja a su capítulo', (t) async {
      final s = Servidor()..afectaciones = historia();
      await abrir(t, s, ficha());
      expect(find.byType(BarraDeVida), findsOneWidget);
      // Ronda final: sin fecha de inicio del lote, los registros empiezan con la primera detección (1 feb 2025).
      expect(find.bySemanticsLabel(RegExp(r'^Vida de la planta: de \d+ meses, 1 sin registros, \d+ sana, \d+ con afectaciones\. Hoy sigue afectada\.$')), findsOneWidget);
      Finder enLaBarra(String x) => find.descendant(of: find.byType(BarraDeVida), matching: find.text(x));
      expect(enLaBarra('5'), findsOneWidget, reason: 'cinco afectaciones');
      expect(find.text('5'), findsOneWidget, reason: 'ya no se repite en las casillas de la planta');
      expect(enLaBarra('Afectada'), findsOneWidget, reason: 'hoy no lleva días sana');
      expect(enLaBarra('Severa'), findsOneWidget);
      expect(enLaBarra('La más grave que tuvo'), findsOneWidget);
      expect(enLaBarra('Antracnosis'), findsOneWidget, reason: 'el nombre en su propia línea, no pegado a la etiqueta');
      expect(t.getTopLeft(find.byType(BarraDeVida)).dy, lessThan(t.getTopLeft(find.text('Lo que le ha pasado a esta planta, del primer registro al último. Toca un paso para ver su ficha.')).dy));
      expect(capitulo.hitTestable(), findsNothing);
      await tocarFinalDeLaBarra(t);
      await t.pumpAndSettle();
      expect(capitulo.hitTestable(), findsOneWidget);
    });

    testWidgets('6: con «reducir movimiento» baja al capítulo sin animación', (t) async {
      t.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
      final s = Servidor()..afectaciones = historia();
      await abrir(t, s, ficha());
      await tocarFinalDeLaBarra(t);
      await t.pump(); // un solo cuadro: sin animación ya tiene que estar ahí
      expect(capitulo.hitTestable(), findsOneWidget);
    });

    testWidgets('6: con la letra al doble no se desborda', (t) async {
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final s = Servidor()..afectaciones = historia();
      await abrir(t, s, ficha());
      expect(find.byType(BarraDeVida), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('7: la ficha no repite la cronología: la resume en una línea y vuelve al historial', (t) async {
      final a = AfectacionEnfermedad.fromJson({
        ...afectacionTratada(),
        'registrado_por_nombre': 'Estudiante Nueve',
        'eventos': [
          {'id': 8, 'tipo_evento': 'TRATAMIENTO', 'tarea_id': 56, 'insumo': 'Insecticida', 'estado': 'REGISTRADO', 'fecha': '2026-10-16'},
          {'id': 9, 'tipo_evento': 'SEGUIMIENTO', 'tarea_id': 39, 'resultado': 'MEJORO', 'estado': 'REGISTRADO', 'fecha': '2026-10-30'},
        ],
      });
      await abrir(
        t,
        Servidor(),
        EnfermedadPlantaScreen(
          nombre: 'Perforador del fruto',
          codigo: 'antracnosis',
          cientifico: 'Colletotrichum',
          nivel: 'Alto',
          codigoPlanta: 'T001-L1-F03C04',
          registros: [ItemHistorial.deServidor(a)],
        ),
      );
      expect(find.byType(LineaEventos), findsNothing);
      expect(find.text('Detecciones en esta planta'), findsNothing);
      expect(find.text('Detectada el 14 oct 2026.'), findsOneWidget);
      expect(find.text('Colletotrichum'), findsOneWidget);
      await t.scrollUntilVisible(find.text('Registrado por Estudiante Nueve'), 200, scrollable: find.byType(Scrollable).first);
      expect(find.text('Fotos de evidencia'), findsOneWidget);
      await t.scrollUntilVisible(find.text('Ver su evolución en el historial'), -200, scrollable: find.byType(Scrollable).first);
      await tocar(t, find.text('Ver su evolución en el historial'));
      expect(find.byType(EnfermedadPlantaScreen), findsNothing);
    });
  });

  group('Ronda final · pantallas', () {
    Widget fichaConInicio() => PlantaDetalleScreen(
          planta: Planta.fromJson({'id': 16, 'lote_id': 1, 'codigo_planta': 'T001-L1-F03C04', 'fecha_siembra': '2024-03-15'}),
          lote: Lote.fromJson({'id': 1, 'codigo_lote': 'T001-L1', 'nombre_lote': 'Lote 1', 'fecha_inicio_registro': '2026-11-24'}),
        );
    List<Map<String, dynamic>> conNombreLargo() => [
          {...afectacionTratada(), 'nombre': 'Pudriciones fungosas postcosecha del fruto', 'fecha_deteccion': '2026-12-01'},
        ];

    testWidgets('6: la barra pinta «Sin registros» y la línea dice cuándo empieza a registrar', (t) async {
      final s = Servidor()..afectaciones = conNombreLargo();
      await abrir(t, s, fichaConInicio());
      Finder enLaBarra(String x) => find.descendant(of: find.byType(BarraDeVida), matching: find.text(x));
      expect(find.bySemanticsLabel(RegExp(r'^Vida de la planta: de \d+ meses, \d+ sin registros, \d+ con afectaciones\.')), findsOneWidget);
      // Acabado: el gris es casi todo, así que la barra empieza en «Desde que hay registros»; el gris sale en «Toda la vida».
      expect(enLaBarra('Sin registros'), findsNothing);
      await tocar(t, find.text('Toda la vida'));
      expect(enLaBarra('Sin registros'), findsOneWidget, reason: 'leyenda del tramo gris');
      await tocar(t, find.text('El lote empieza a registrarse'));
      expect(find.text('El lote empieza a registrarse'), findsOneWidget);
    });

    for (final escala in [1.0, 2.0]) {
      testWidgets('11: «Pudriciones fungosas postcosecha del fruto» cabe en su cifra (letra al ${(escala * 100).round()} %)', (t) async {
        t.platformDispatcher.textScaleFactorTestValue = escala;
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        final s = Servidor()..afectaciones = conNombreLargo();
        await abrir(t, s, fichaConInicio());
        expect(t.takeException(), isNull, reason: 'sin desbordes');
        final nombre = find.descendant(of: find.byType(BarraDeVida), matching: find.text('Pudriciones fungosas postcosecha del fruto'));
        expect(nombre, findsOneWidget);
        final barra = t.getRect(find.byType(BarraDeVida));
        final r = t.getRect(nombre);
        expect(r.left >= barra.left && r.right <= barra.right, isTrue, reason: 'el nombre queda dentro de la barra de vida');
      });
    }

    testWidgets('1: sin la tabla de plazos (servidor anterior o nunca descargada), Pendientes dice «Sin plazo definido»', (t) async {
      final s = Servidor()..afectaciones = [afectacionTratada()];
      await abrir(t, s, const PendientesScreen());
      expect(find.textContaining('Sin plazo definido'), findsOneWidget);
    });

    testWidgets('1: con la tabla del servidor, la fecha sale de su severidad', (t) async {
      final s = Servidor()
        ..plazos = [
          {'severidad': 'SEVERA', 'dias': 3},
          {'severidad': 'MODERADA', 'dias': 7},
          {'severidad': 'LEVE', 'dias': 15},
        ]
        ..afectaciones = [
          {
            ...afectacionTratada(),
            'eventos': [
              {'id': 8, 'tipo_evento': 'TRATAMIENTO', 'tarea_id': 56, 'insumo_id': 5, 'estado': 'REGISTRADO', 'fecha': '2026-12-07'},
            ],
          },
        ];
      await abrir(t, s, const PendientesScreen());
      expect(find.textContaining('Sin plazo definido'), findsNothing);
      expect(find.textContaining('10 dic 2026'), findsOneWidget, reason: 'SEVERA tratada el 7 dic: 3 días después');
    });

    testWidgets('7 y 8: el inicio dice «AgroGestión» arriba y «Sanidad» abajo, con el logo a la izquierda', (t) async {
      await abrir(t, Servidor(), const HomeScreen());
      final arriba = find.text('AgroGestión');
      final abajo = find.text('Sanidad');
      expect(arriba, findsOneWidget);
      expect(abajo, findsOneWidget);
      expect(find.text('ULEAM EL CARMEN'), findsNothing);
      expect(find.textContaining('ULEAM'), findsNothing, reason: 'la institución no se usa como nombre del producto');
      expect(t.widget<Text>(abajo).style?.fontSize, 18);
      expect(t.widget<Text>(abajo).style?.fontWeight, FontWeight.w700);
      // Acabado: el símbolo claro, sin el recuadro blanco que lo hacía ver como un parche.
      final logo = find.byWidgetPredicate((w) => w is Image && w.image is AssetImage && (w.image as AssetImage).assetName == 'assets/logo_claro.png');
      expect(logo, findsOneWidget);
      expect(
        find.ancestor(of: logo, matching: find.byWidgetPredicate((w) => w is Container && w.decoration is BoxDecoration && (w.decoration as BoxDecoration).color == Colors.white)),
        findsNothing,
        reason: 'sin recuadro blanco',
      );
      expect(t.getRect(logo).right, lessThan(t.getRect(arriba).left), reason: 'el logo va a la izquierda del título');
      final centroTitulo = (t.getRect(arriba).top + t.getRect(abajo).bottom) / 2;
      expect((t.getRect(logo).center.dy - centroTitulo).abs(), lessThan(4), reason: 'alineado con el texto');
      expect(find.bySemanticsLabel('AgroGestión · Sanidad'), findsOneWidget);
    });
  });

  group('Acabado · barra de vida, título y marca', () {
    Map<String, dynamic> ev(int id, String tipo, String fecha, {String? resultado}) => {
          'id': id,
          'tipo_evento': tipo,
          'tarea_id': 39,
          if (tipo == 'TRATAMIENTO') 'insumo_id': 5,
          'resultado': ?resultado,
          'estado': 'REGISTRADO',
          'fecha': fecha,
        };

    /// Como la F1C1: sembrada en 2024, registros del lote desde el 24 nov 2026 y siete eventos.
    List<Map<String, dynamic>> historialLargo() => [
          {
            ...afectacionJson(id: 1, estado: 'RESUELTA', eventos: [
              ev(11, 'TRATAMIENTO', '2026-11-26'),
              ev(12, 'SEGUIMIENTO', '2026-11-27', resultado: 'MEJORO'),
              ev(13, 'SEGUIMIENTO', '2026-12-02', resultado: 'CONTROLADA'),
            ]),
            'nombre': 'Antracnosis',
            'tipo': 'ENFERMEDAD',
            'fecha_deteccion': '2026-11-24',
          },
          {...afectacionJson(id: 2, estado: 'EN_SEGUIMIENTO', eventos: [ev(21, 'TRATAMIENTO', '2026-12-11')]), 'fecha_deteccion': '2026-12-10'},
        ];

    Widget ficha({String codigo = 'T001-L1-F01C01', String? siembra = '2024-03-15', String? inicioRegistro = '2026-11-24'}) => PlantaDetalleScreen(
          planta: Planta.fromJson({'id': 16, 'lote_id': 1, 'codigo_planta': codigo, 'fecha_siembra': ?siembra}),
          lote: Lote.fromJson({'id': 1, 'codigo_lote': 'T001-L1', 'nombre_lote': 'Lote 1', 'fecha_inicio_registro': ?inicioRegistro}),
        );

    Finder enLaBarra(Finder f) => find.descendant(of: find.byType(BarraDeVida), matching: f);
    bool esPintorDeAnios(Widget w) => w is CustomPaint && w.painter.runtimeType.toString() == '_PintorAnios';

    /// El paso resaltado de la línea de vida (su fondo deja de ser transparente), o null.
    Finder? resaltado(WidgetTester t) {
      final todos = find.descendant(of: find.byType(LineaDeVida), matching: find.byType(AnimatedContainer));
      for (var i = 0; i < todos.evaluate().length; i++) {
        final d = t.widget<AnimatedContainer>(todos.at(i)).decoration as BoxDecoration?;
        if ((d?.color?.a ?? 0) > 0) return todos.at(i);
      }
      return null;
    }

    Future<void> tocarMarca(WidgetTester t, String etiqueta) async {
      final m = find.bySemanticsLabel(etiqueta);
      expect(m, findsOneWidget, reason: etiqueta);
      await t.ensureVisible(m);
      await t.pumpAndSettle();
      await t.tapAt(t.getCenter(m));
    }

    testWidgets('1a: con el gris casi todo, la barra empieza en «Desde que hay registros», y el control se anuncia', (t) async {
      final semantica = t.ensureSemantics();
      await abrir(t, Servidor()..afectaciones = historialLargo(), ficha());
      final registros = find.bySemanticsLabel('Desde que hay registros');
      final toda = find.bySemanticsLabel('Toda la vida');
      expect(t.getSemantics(registros), matchesSemantics(label: 'Desde que hay registros', isButton: true, isSelected: true, hasSelectedState: true, isInMutuallyExclusiveGroup: true));
      expect(t.getSemantics(toda), matchesSemantics(label: 'Toda la vida', isButton: true, hasSelectedState: true, isInMutuallyExclusiveGroup: true, hasTapAction: true));
      expect(t.getSize(registros).height, greaterThanOrEqualTo(48));
      expect(t.getSize(toda).height, greaterThanOrEqualTo(48));
      // Escala: los extremos con su fecha; el rango es de un mes, sin años.
      expect(enLaBarra(find.text('Inicio de registros · 24 nov 2026')), findsOneWidget);
      expect(enLaBarra(find.textContaining('Hoy · ')), findsOneWidget);
      expect(find.byWidgetPredicate(esPintorDeAnios), findsNothing);
      expect(enLaBarra(find.text('Sin registros')), findsNothing);

      await tocar(t, find.text('Toda la vida'));
      expect(t.getSemantics(toda), matchesSemantics(label: 'Toda la vida', isButton: true, isSelected: true, hasSelectedState: true, isInMutuallyExclusiveGroup: true));
      expect(enLaBarra(find.text('Siembra · 15 mar 2024')), findsOneWidget);
      expect(enLaBarra(find.text('Sin registros')), findsOneWidget);
      expect(find.byWidgetPredicate(esPintorDeAnios), findsOneWidget, reason: 'más de un año: marcas de año');
      semantica.dispose();
    });

    testWidgets('1b: historial largo (siete eventos): las marcas cercanas se juntan y tocar una lleva a su paso y lo resalta', (t) async {
      await abrir(t, Servidor()..afectaciones = historialLargo(), ficha());
      // Cada marca se lee sola. La reinspección que cerró la antracnosis y su resolución caen el mismo día: una sola marca.
      expect(find.bySemanticsLabel('24 nov 2026, detección de Antracnosis'), findsOneWidget);
      expect(
        find.bySemanticsLabel('2 eventos juntos: 2 dic 2026, reinspección de Antracnosis; 2 dic 2026, resolución de Antracnosis'),
        findsOneWidget,
      );
      expect(resaltado(t), isNull);
      await tocarMarca(t, '2 eventos juntos: 2 dic 2026, reinspección de Antracnosis; 2 dic 2026, resolución de Antracnosis');
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      final r = resaltado(t);
      expect(r, isNotNull, reason: 'el paso se resalta');
      expect(find.descendant(of: r!, matching: find.textContaining('Revisada')), findsOneWidget, reason: 'lleva a la primera del grupo: la reinspección');
      expect(find.descendant(of: r, matching: find.textContaining('2 dic 2026')), findsOneWidget);
      expect(r.hitTestable(), findsOneWidget, reason: 'la lista bajó hasta él');
      await t.pump(const Duration(seconds: 2));
      await t.pumpAndSettle();
      expect(resaltado(t), isNull, reason: 'el resalte dura un momento');
    });

    testWidgets('1b: con «reducir movimiento», ni desplazamiento animado ni resalte animado', (t) async {
      t.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
      await abrir(t, Servidor()..afectaciones = historialLargo(), ficha());
      await tocarMarca(t, '2 eventos juntos: 2 dic 2026, reinspección de Antracnosis; 2 dic 2026, resolución de Antracnosis');
      await t.pump(); // un solo cuadro
      final r = resaltado(t);
      expect(r, isNotNull);
      expect(t.widget<AnimatedContainer>(r!).duration, Duration.zero);
      expect(find.descendant(of: r, matching: find.textContaining('Revisada')), findsOneWidget);
      expect(r.hitTestable(), findsOneWidget);
      await t.pump(const Duration(seconds: 2));
    });

    testWidgets('1b: con el lector de pantalla, cada marca lleva a su paso (la del borde, a la detección)', (t) async {
      final semantica = t.ensureSemantics();
      await abrir(t, Servidor()..afectaciones = historialLargo(), ficha());
      final marca = find.semantics.byLabel('24 nov 2026, detección de Antracnosis');
      t.semantics.tap(marca);
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(find.descendant(of: resaltado(t)!, matching: find.text('Afectada por Antracnosis')), findsOneWidget);
      await t.pump(const Duration(seconds: 2));
      semantica.dispose();
    });

    testWidgets('1: planta con un solo evento: una marca, sin control de vistas (no hay gris)', (t) async {
      await abrir(t, Servidor()..afectaciones = [afectacionJson()], ficha(codigo: 'T001-L1-F03C04', siembra: null, inicioRegistro: null));
      expect(find.text('Toda la vida'), findsNothing);
      expect(find.text('Desde que hay registros'), findsNothing);
      await tocarMarca(t, '14 oct 2026, detección de Perforador del fruto');
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(find.descendant(of: resaltado(t)!, matching: find.text('Afectada por Perforador del fruto')), findsOneWidget);
      await t.pump(const Duration(seconds: 2));
    });

    for (final escala in [1.0, 2.0]) {
      testWidgets('1: el gris casi todo con la letra al ${(escala * 100).round()} %: sin desbordes y marcas de 48 dp', (t) async {
        t.platformDispatcher.textScaleFactorTestValue = escala;
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        await abrir(t, Servidor()..afectaciones = historialLargo(), ficha());
        expect(t.takeException(), isNull);
        final marca = find.bySemanticsLabel('24 nov 2026, detección de Antracnosis');
        expect(t.getSize(marca), const Size(48, 48));
        await tocar(t, find.text('Toda la vida'));
        expect(t.takeException(), isNull);
      });
    }

    testWidgets('3: «La más grave que tuvo»: severa, y debajo «ahora: moderada»', (t) async {
      final f3c4 = {...afectacionTratada(), 'severidad_inicial': 'SEVERA', 'severidad': 'MODERADA'};
      await abrir(t, Servidor()..afectaciones = [f3c4], ficha(codigo: 'T001-L1-F03C04'));
      expect(enLaBarra(find.text('Severa')), findsOneWidget);
      expect(enLaBarra(find.text('La más grave que tuvo')), findsOneWidget);
      expect(enLaBarra(find.text('Perforador del fruto')), findsOneWidget);
      expect(enLaBarra(find.text('ahora: moderada')), findsOneWidget);
    });

    for (final escala in [1.0, 2.0]) {
      testWidgets('4a: el título más largo («Fila 12 · Columna 12») cabe entero con la letra al ${(escala * 100).round()} %', (t) async {
        t.platformDispatcher.textScaleFactorTestValue = escala;
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        await abrir(t, Servidor()..afectaciones = [afectacionJson()], ficha(codigo: 'T001-L1-F12C12'));
        expect(t.takeException(), isNull);
        final titulo = find.descendant(of: find.byType(AppBar), matching: find.text('Fila 12 · Columna 12'));
        expect(titulo, findsOneWidget);
        final parrafo = t.renderObject<RenderParagraph>(find.descendant(of: titulo, matching: find.byType(RichText)));
        expect(parrafo.didExceedMaxLines, isFalse, reason: 'no se corta');
        final r = t.getRect(titulo);
        final barra = t.getRect(find.byType(AppBar));
        final filtro = t.getRect(find.byTooltip('Filtros'));
        expect(r.right, lessThanOrEqualTo(filtro.left), reason: 'no se mete bajo los iconos');
        expect(r.top >= barra.top && r.bottom <= barra.bottom, isTrue, reason: 'cabe en el alto de la barra');
        await expectLater(t, meetsGuideline(androidTapTargetGuideline), reason: 'los iconos conservan sus 48 dp');
      });
    }
  });

  group('Acabado 2 · 4: los tres cuadros del catálogo', () {
    for (final escala in [1.0, 2.0]) {
      testWidgets('miden exactamente lo mismo, con el número arriba y la etiqueta debajo (letra al ${(escala * 100).round()} %)', (t) async {
        t.platformDispatcher.textScaleFactorTestValue = escala;
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        await abrir(t, Servidor(), const HomeScreen());
        expect(t.takeException(), isNull);
        final etiquetas = ['Enfermedades', 'Plagas', 'Tratamientos'].map(find.text).toList();
        Finder cuadro(Finder f) => find.ancestor(of: f, matching: find.byType(Container)).first;
        final rects = [for (final e in etiquetas) t.getRect(cuadro(e))];
        for (final r in rects.skip(1)) {
          expect(r.width, moreOrLessEquals(rects.first.width, epsilon: 0.01), reason: 'mismo ancho');
          expect(r.height, moreOrLessEquals(rects.first.height, epsilon: 0.01), reason: 'misma altura');
          expect(r.top, moreOrLessEquals(rects.first.top, epsilon: 0.01), reason: 'alineados');
        }
        // Las tres etiquetas con el mismo tamaño de letra, enteras y dentro de su cuadro.
        final tamanos = <double>{};
        for (var i = 0; i < 3; i++) {
          final p = t.renderObject<RenderParagraph>(find.descendant(of: etiquetas[i], matching: find.byType(RichText)));
          expect(p.didExceedMaxLines, isFalse);
          expect(p.size.width, greaterThanOrEqualTo(p.getMaxIntrinsicWidth(double.infinity) - 0.5), reason: 'la etiqueta no se corta');
          tamanos.add(p.textScaler.scale(11));
          final r = t.getRect(etiquetas[i]);
          expect(r.right, lessThanOrEqualTo(rects[i].right + 0.01));
          // El número va arriba de la etiqueta.
          final numero = find.descendant(of: cuadro(etiquetas[i]), matching: find.byWidgetPredicate((w) => w is Text && w.style?.fontSize == 22));
          expect(t.getRect(numero).bottom, lessThanOrEqualTo(r.top + 0.01));
        }
        expect(tamanos, hasLength(1), reason: 'mismo tamaño de letra en las tres');
      });
    }
  });

}

/// Labor de inspección solo de la planta 16 (la que cubre la labor de tratamiento 56).
TareaSanidad tareaInspeccionDe16() => TareaSanidad.fromJson({
      'id': 39,
      'lote_id': 1,
      'tipo': 'Inspeccion Fitosanitaria',
      'plantas': [
        {'id': 16, 'codigo_planta': 'T001-L1-F03C04'},
      ],
    });

