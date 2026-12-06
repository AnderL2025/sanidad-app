import 'dart:convert';
import 'dart:io';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sanidad_uleam/models/lote.dart';
import 'package:sanidad_uleam/models/planta.dart';
import 'package:sanidad_uleam/screens/historial_lote_screen.dart';
import 'package:sanidad_uleam/screens/mis_tareas_screen.dart';
import 'package:sanidad_uleam/screens/pendientes_screen.dart';
import 'package:sanidad_uleam/screens/planta_detalle_screen.dart';
import 'package:sanidad_uleam/screens/seleccionar_lote_screen.dart';
import 'package:sanidad_uleam/screens/seleccionar_planta_screen.dart';
import 'package:sanidad_uleam/screens/tarea_inspeccion_screen.dart';
import 'package:sanidad_uleam/services/almacenamiento_local.dart';
import 'package:sanidad_uleam/services/cambios.dart';
import 'package:sanidad_uleam/services/cliente_http.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'pantallas_test.dart' show Servidor, afectacionJson, afectacionTratada, tareaInspeccion;

/// LENT-01 (pruebas en teléfono del 06/12): «con internet es todo muy lento y se queda cargando». Cada llamada tarda
/// [latencia] (red móvil hasta el servidor). Se mide, en tiempo simulado, cuándo deja de verse la rueda de carga
/// (algo útil en pantalla) y cuándo termina de completarse, la primera vez y con los datos ya guardados en el teléfono.
const latencia = Duration(milliseconds: 400);

class _Medida {
  int primeraVista = -1; // ms hasta que se ve contenido
  int completa = -1; // ms hasta que no queda nada cargando
  int llamadas = 0;
  int maxEnParalelo = 0;
  final rutas = <String>[];
  @override
  String toString() => 'útil ${primeraVista.toString().padLeft(5)} ms · completa ${completa.toString().padLeft(5)} ms · '
      '$llamadas llamadas (máx. $maxEnParalelo a la vez) $rutas';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late String ruta;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({'access_token': 'tok', 'usuario_sesion': jsonEncode({'id': 12, 'nombres': 'E', 'apellidos': 'N', 'rol': 'ESTUDIANTE'})});
    SharedPreferences.setMockInitialValues({});
    datosLocalesDesde.value = null;
    sanidadSinConexion.value = false;
  });

  Lote lote() => Lote.fromJson({'id': 1, 'codigo_lote': 'T001-L1', 'nombre_lote': 'Lote 1'});
  Planta planta() => Planta.fromJson({'id': 16, 'lote_id': 1, 'codigo_planta': 'T001-L1-F03C04'});

  final pantallas = <String, Widget Function()>{
    'Elegir lote': () => const SeleccionarLoteScreen(modo: ModoSeleccionLote.registrar),
    'Elegir planta': () => SeleccionarPlantaScreen(lote: lote()),
    'Historial del lote': () => HistorialLoteScreen(lote: lote()),
    'Detalle de la planta': () => PlantaDetalleScreen(planta: planta(), lote: lote()),
    'Labores': () => const MisTareasScreen(),
    'Pendientes': () => const PendientesScreen(),
    'Labor de inspección': () => TareaInspeccionScreen(tarea: tareaInspeccion()),
  };

  /// Abre la pantalla con la red lenta y avanza el reloj de a 20 ms (dejando trabajar a SQLite de verdad).
  Future<_Medida> medir(WidgetTester t, Widget Function() pantalla) async {
    final m = _Medida();
    var enCurso = 0;
    final s = Servidor()..afectaciones = [afectacionJson(), afectacionTratada(id: 5)];
    ClienteHttp.instancia = MockClient((r) async {
      m.llamadas++;
      m.rutas.add(r.url.path);
      enCurso++;
      if (enCurso > m.maxEnParalelo) m.maxEnParalelo = enCurso;
      await Future<void>.delayed(latencia);
      enCurso--;
      final copia = http.Request(r.method, r.url)
        ..headers.addAll(r.headers)
        ..bodyBytes = r.bodyBytes;
      return http.Response.fromStream(await s.cliente.send(copia));
    });
    await t.pumpWidget(MaterialApp(home: pantalla()));
    var ms = 0;
    bool cargando() => find.byType(CircularProgressIndicator).evaluate().isNotEmpty;
    bool completando() => find.byType(LinearProgressIndicator).evaluate().isNotEmpty;
    var ultimoOcupado = 0;
    while (ms < 20000) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
      await t.pump(const Duration(milliseconds: 20));
      ms += 20;
      if (m.primeraVista < 0 && !cargando()) m.primeraVista = ms;
      if (cargando() || completando() || enCurso > 0) ultimoOcupado = ms;
      if (ms - ultimoOcupado >= 400) break; // 400 ms sin nada pendiente
    }
    m.completa = ultimoOcupado + 20;
    await t.pumpWidget(const SizedBox());
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    ClienteHttp.cerrar();
    return m;
  }

  for (final e in pantallas.entries) {
    testWidgets('LENT-01 · ${e.key}: con datos guardados se ve algo útil sin esperar a la red', (t) async {
      await t.runAsync(() async {
        dir = await Directory.systemTemp.createTemp('sanidad_lento_');
        ruta = '${dir.path}/local.db';
        await AlmacenamientoLocal.instance.reiniciarParaPruebas(ruta);
      });
      final primera = await medir(t, e.value);
      final segunda = await medir(t, e.value);
      debugPrint('[LENT-01] ${e.key.padRight(22)} 1.ª vez: $primera');
      debugPrint('[LENT-01] ${e.key.padRight(22)} 2.ª vez: $segunda');
      await t.runAsync(() async {
        await AlmacenamientoLocal.instance.reiniciarParaPruebas('${dir.path}/otra.db');
        await dir.delete(recursive: true);
      });
      expect(segunda.primeraVista, lessThan(latencia.inMilliseconds), reason: 'con datos guardados no debe esperar a la red');
    });
  }
}
