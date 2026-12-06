import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sanidad_uleam/models/afectacion_enfermedad.dart';
import 'package:sanidad_uleam/models/lote.dart';
import 'package:sanidad_uleam/models/planta.dart';
import 'package:sanidad_uleam/screens/cambiar_clave_screen.dart';
import 'package:sanidad_uleam/screens/catalogo_fitosanitario_screen.dart';
import 'package:sanidad_uleam/screens/catalogo_form_screen.dart';
import 'package:sanidad_uleam/screens/catalogo_items_screen.dart';
import 'package:sanidad_uleam/screens/chatbot_screen.dart';
import 'package:sanidad_uleam/screens/historial_lote_screen.dart';
import 'package:sanidad_uleam/screens/home_screen.dart';
import 'package:sanidad_uleam/screens/planta_detalle_screen.dart';
import 'package:sanidad_uleam/screens/seleccionar_lote_screen.dart';
import 'package:sanidad_uleam/screens/seleccionar_planta_screen.dart';
import 'package:sanidad_uleam/screens/login_screen.dart';
import 'package:sanidad_uleam/screens/mis_tareas_screen.dart';
import 'package:sanidad_uleam/screens/pendientes_screen.dart';
import 'package:sanidad_uleam/screens/recuperar_clave_screen.dart';
import 'package:sanidad_uleam/screens/perfil_screen.dart';
import 'package:sanidad_uleam/screens/registrar_afectacion_screen.dart';
import 'package:sanidad_uleam/screens/registrar_seguimiento_screen.dart';
import 'package:sanidad_uleam/screens/registrar_tratamiento_screen.dart';
import 'package:sanidad_uleam/screens/sincronizacion_screen.dart';
import 'package:sanidad_uleam/screens/tarea_inspeccion_screen.dart';
import 'package:sanidad_uleam/services/cambios.dart';
import 'package:sanidad_uleam/services/cliente_http.dart';
import 'package:sanidad_uleam/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

import 'pantallas_test.dart' show Servidor, afectacionJson, tareaInspeccion, tareaTratamiento;

/// Accesibilidad comprobable con pruebas de widget (certificación final, Fase 5):
/// - zonas tocables de al menos 48 × 48 (androidTapTargetGuideline);
/// - todo lo tocable tiene una etiqueta para el lector de pantalla (labeledTapTargetGuideline);
/// - contraste de texto de 4,5 a 1 (textContrastGuideline);
/// - con la letra del sistema al 200 % nada se desborda.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    sanidadSinConexion.value = false;
    datosLocalesDesde.value = null;
    FlutterSecureStorage.setMockInitialValues({'access_token': 'tok', 'usuario_sesion': jsonEncode({'id': 12, 'nombres': 'Estudiante', 'apellidos': 'Nueve', 'rol': 'ESTUDIANTE'})});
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

  Lote lote() => Lote.fromJson({'id': 1, 'codigo_lote': 'T001-L1', 'nombre_lote': 'Lote 1'});
  Planta planta() => Planta.fromJson({'id': 16, 'lote_id': 1, 'codigo_planta': 'T001-L1-F03C04'});

  final pantallas = <String, Widget Function()>{
    'Inicio de sesión': () => const LoginScreen(),
    'Labores fitosanitarias': () => const MisTareasScreen(),
    'Pendientes': () => const PendientesScreen(),
    'Perfil': () => const PerfilScreen(),
    'Sincronización': () => const SincronizacionScreen(),
    'Catálogo': () => const CatalogoFitosanitarioScreen(),
    'Registrar afectación': () => RegistrarAfectacionScreen(lote: lote(), planta: planta()),
    'Registrar tratamiento': () => RegistrarTratamientoScreen(tarea: tareaTratamiento()),
    'Reinspección': () => RegistrarSeguimientoScreen(afectacion: AfectacionEnfermedad.fromJson(afectacionJson()), tarea: tareaInspeccion()),
    'Labor de inspección': () => TareaInspeccionScreen(tarea: tareaInspeccion()),
    'Inicio': () => const HomeScreen(),
    'Cambiar contraseña': () => const CambiarClaveScreen(),
    'Elegir lote': () => const SeleccionarLoteScreen(modo: ModoSeleccionLote.registrar),
    'Elegir planta': () => SeleccionarPlantaScreen(lote: lote()),
    'Historial del lote': () => HistorialLoteScreen(lote: lote()),
    'Detalle de la planta': () => PlantaDetalleScreen(planta: planta(), lote: lote()),
    'Lista del catálogo': () => CatalogoItemsScreen(tipo: TipoCatalogo.values.first, puedeEditar: true),
    'Formulario del catálogo': () => CatalogoFormScreen(tipo: TipoCatalogo.values.first),
    'Anona (chat)': () => const ChatbotScreen(),
    'Recuperar contraseña': () => const RecuperarClaveScreen(), // CLAVE-01
  };

  Future<void> abrir(WidgetTester t, Widget Function() pantalla, {double escala = 1}) async {
    t.view.physicalSize = const Size(360, 740);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    ClienteHttp.instancia = Servidor().cliente;
    addTearDown(ClienteHttp.cerrar);
    final w = pantalla();
    // La mascota de Anona se mueve sin parar: con «reducir animaciones» queda quieta y la pantalla se puede medir.
    final quieta = w is ChatbotScreen;
    await t.pumpWidget(MaterialApp(
      theme: buildAppTheme(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(escala), disableAnimations: quieta),
        child: child!,
      ),
      home: w,
    ));
    await t.pumpAndSettle();
  }

  for (final e in pantallas.entries) {
    group(e.key, () {
      testWidgets('zonas tocables de 48 × 48 como mínimo', (t) async {
        final h = t.ensureSemantics();
        await abrir(t, e.value);
        await expectLater(t, meetsGuideline(androidTapTargetGuideline));
        h.dispose();
      });
      testWidgets('todo lo tocable tiene etiqueta para el lector de pantalla', (t) async {
        final h = t.ensureSemantics();
        await abrir(t, e.value);
        await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
        h.dispose();
      });
      testWidgets('contraste de texto 4,5:1', (t) async {
        final h = t.ensureSemantics();
        await abrir(t, e.value);
        await expectLater(t, meetsGuideline(textContrastGuideline));
        h.dispose();
      });
      testWidgets('letra al 200 %: nada se desborda', (t) async {
        await abrir(t, e.value, escala: 2);
        expect(t.takeException(), isNull);
      });
    });
  }
}
