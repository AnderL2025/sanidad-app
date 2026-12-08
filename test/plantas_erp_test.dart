import 'dart:convert';
import 'dart:io';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sanidad_uleam/services/almacenamiento_local.dart';
import 'package:sanidad_uleam/services/api_client.dart';
import 'package:sanidad_uleam/services/cambios.dart';
import 'package:sanidad_uleam/services/sanidad_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// DEF-26 (pruebas en teléfono del 07/12/2026): al compilar con LOTES_DE_SANIDAD=false, es decir con el ERP real,
/// el paso «Elige la planta afectada» fallaba con «type 'Null' is not a subtype of type 'num' in type cast», con
/// conexión y sin ella. El ERP usa `lote_id` como filtro de la consulta y no lo devuelve en cada fila; el backend
/// de prueba sí lo mandaba, y `Planta.fromJson` lo exige. Ahora lo aporta quien pregunta.
///
/// Estas son las columnas que entrega backend-agronomia (lotes.service.ts → `plantas(id)`): sin `lote_id`.
const _plantasDelErp = [
  {'id': 16, 'codigo_planta': 'T001-L1-F03C04', 'estado_planta': 'ACTIVA', 'fecha_siembra': '2024-03-10', 'fila': 3, 'columna': 4},
  {'id': 17, 'codigo_planta': 'T001-L1-F03C05', 'estado_planta': 'ACTIVA', 'fecha_siembra': '2024-03-10', 'fila': 3, 'columna': 5},
];

/// Lo que responde /fitosanitario/resumen?lote_id=1 del backend de Sanidad.
const _resumen = {
  'lotes': [
    {'lote_id': 1, 'enfermedades': 2, 'plagas': 1, 'activas': 1, 'abiertas': 1, 'en_seguimiento': 0, 'ultima_enfermedad': '2026-12-01', 'ultima_plaga': '2026-11-20'},
  ],
  'plantas': [
    {'planta_id': 16, 'enfermedades': 2, 'plagas': 1, 'activas': 1, 'abiertas': 1, 'en_seguimiento': 0, 'ultima_enfermedad': '2026-12-01', 'ultima_plaga': '2026-11-20'},
  ],
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late String ruta;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({
      'access_token': 'tok',
      'usuario_sesion': jsonEncode({'id': 12, 'nombres': 'E', 'apellidos': 'N', 'rol': 'ESTUDIANTE'}),
    });
    SharedPreferences.setMockInitialValues({});
    datosLocalesDesde.value = null;
    sanidadSinConexion.value = false;
    dir = await Directory.systemTemp.createTemp('sanidad_plantas_');
    ruta = '${dir.path}/local.db';
    await AlmacenamientoLocal.instance.reiniciarParaPruebas(ruta);
  });

  tearDown(() async {
    await AlmacenamientoLocal.instance.reiniciarParaPruebas(ruta);
    await dir.delete(recursive: true);
  });

  http.Response json(Object o) =>
      http.Response.bytes(utf8.encode(jsonEncode(o)), 200, headers: {'content-type': 'application/json; charset=utf-8'});

  SanidadService armar() => SanidadService(
        cliente: ApiClient(cliente: MockClient((req) async {
          if (req.url.path.contains('resumen')) return json(_resumen);
          return json(_plantasDelErp);
        })),
      );

  test('DEF-26: las plantas del ERP real se leen aunque no traigan lote_id', () async {
    final plantas = await armar().obtenerPlantasPorLote(1);
    expect(plantas, hasLength(2));
    expect(plantas.every((p) => p.loteId == 1), isTrue, reason: 'el lote lo aporta quien pregunta');
    expect(plantas.first.codigoPlanta, 'T001-L1-F03C04');
  });

  test('DEF-26: los conteos de Sanidad se unen a la planta que corresponde', () async {
    final plantas = await armar().obtenerPlantasPorLote(1);
    final conAfectacion = plantas.firstWhere((p) => p.id == 16);
    expect(conAfectacion.totalRegistros, 2);
    expect(conAfectacion.totalPlagas, 1);
    expect(conAfectacion.abiertas, 1);
    // La que no aparece en el resumen queda en cero, no nula.
    expect(plantas.firstWhere((p) => p.id == 17).totalRegistros, 0);
  });
}
