import 'dart:convert';
import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sanidad_uleam/models/registro_pendiente.dart';
import 'package:sanidad_uleam/screens/sincronizacion_screen.dart';
import 'package:sanidad_uleam/services/almacenamiento_local.dart';
import 'package:sanidad_uleam/services/cliente_http.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

RegistroPendiente paso(String id, OperacionCola op, {String? dependeDe, String estado = EstadoCola.pendiente, String? error, int? tarea}) => RegistroPendiente(
      localId: id,
      usuarioId: 12,
      loteId: 1,
      plantaId: 16,
      enfermedadId: 'PERFORADOR',
      enfermedadNombre: 'Perforador',
      codigoLote: 'T001-L1',
      codigoPlanta: 'T001-L1-F03C04',
      fechaDeteccion: '2026-11-08T17:00:00.000Z',
      observacion: '',
      creadoEn: '2026-11-08T12:00:00.000',
      operacion: op,
      dependeDe: dependeDe,
      estado: estado,
      error: error,
      tareaId: tarea,
      carga: op == OperacionCola.deteccion ? null : {'afectacion_id': 4, 'insumo_id': 5, 'dosis': 2.5, 'dosis_unidad': 'g/L', 'cantidad_usada': 0.2},
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
  });

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({'access_token': 'tok', 'usuario_sesion': jsonEncode({'id': 12, 'nombres': 'E', 'apellidos': 'N', 'rol': 'ESTUDIANTE'})});
    SharedPreferences.setMockInitialValues({});
  });

  Future<void> abrir(WidgetTester t, List<RegistroPendiente> lista, {http.Client? cliente}) async {
    t.view.physicalSize = const Size(360, 740);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.runAsync(() async {
      dir = await Directory.systemTemp.createTemp('sanidad_sync_');
      await AlmacenamientoLocal.instance.reiniciarParaPruebas('${dir.path}/local.db');
      await AlmacenamientoLocal.instance.agregarPendientes(lista);
    });
    addTearDown(() async {
      await t.runAsync(() async {
        await AlmacenamientoLocal.instance.reiniciarParaPruebas('${dir.path}/fin.db');
        await dir.delete(recursive: true);
      });
    });
    if (cliente != null) ClienteHttp.instancia = cliente;
    addTearDown(ClienteHttp.cerrar);
    await t.pumpWidget(const MaterialApp(home: SincronizacionScreen()));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await t.pumpAndSettle();
  }

  testWidgets('muestra qué es cada pendiente, su planta y su estado', (t) async {
    await abrir(t, [
      paso('a', OperacionCola.tratamiento, tarea: 56, estado: EstadoCola.error, error: 'La afectación está anulada'),
      paso('b', OperacionCola.gastoInsumo, tarea: 56, dependeDe: 'a'),
    ]);
    expect(find.text('Tratamiento · Perforador'), findsOneWidget);
    expect(find.textContaining('F3 · C4'), findsNWidgets(2));
    expect(find.text('Con problema'), findsOneWidget);
    expect(find.text('La afectación está anulada'), findsOneWidget);
    expect(find.text('Esperando el paso anterior'), findsOneWidget);
    expect(find.text('Sincronizar ahora'), findsOneWidget);
    expect(find.textContaining('TRATAMIENTO'), findsNothing);
  });

  testWidgets('descartar avisa qué más se elimina y puede cancelarse', (t) async {
    await abrir(t, [
      paso('a', OperacionCola.tratamiento, tarea: 56),
      paso('b', OperacionCola.gastoInsumo, tarea: 56, dependeDe: 'a'),
    ]);
    await t.tap(find.byTooltip('Descartar').first);
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await t.pumpAndSettle();
    expect(find.text('¿Descartar registro?'), findsOneWidget);
    expect(find.text('Tratamiento · F3 · C4\nTambién se descarta: Gasto de insumo'), findsOneWidget);
    await t.tap(find.text('Descartar'));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await t.pumpAndSettle();
    expect(find.text('Todo está sincronizado.'), findsOneWidget);
  });

  testWidgets('Sincronizar ahora envía y deja la lista vacía', (t) async {
    await abrir(t, [paso('a', OperacionCola.gastoInsumo, tarea: 56)], cliente: MockClient((_) async => http.Response('{}', 201)));
    await t.tap(find.text('Sincronizar ahora'));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await t.pumpAndSettle();
    expect(find.text('Todo está sincronizado.'), findsOneWidget);
    expect(find.text('Enviados: 1.'), findsOneWidget);
  });

  testWidgets('sin red avisa y conserva lo pendiente', (t) async {
    await abrir(t, [paso('a', OperacionCola.gastoInsumo, tarea: 56)], cliente: MockClient((_) async => throw const SocketException('sin red')));
    await t.tap(find.text('Sincronizar ahora'));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await t.pumpAndSettle();
    expect(find.text('Sin conexión con el servidor. Quedan 1 pendientes.'), findsOneWidget);
    expect(find.text('Gasto de insumo · Perforador'), findsOneWidget);
  });
}
