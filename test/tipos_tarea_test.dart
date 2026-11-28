import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sanidad_uleam/models/tarea.dart';
import 'package:sanidad_uleam/services/api_client.dart';
import 'package:sanidad_uleam/services/erp_service.dart';

/// DEF-21 (28/11/2026): la app decidía si una labor es de inspección o de tratamiento por el NOMBRE del tipo
/// («…TRATAMIENTO…»). El ERP (cadbc2f) ya no deja renombrar los tipos de Sanidad, pero un tipo nuevo o uno INACTIVO
/// no tienen por qué llamarse así. Ahora se usa `consume_insumos` del tipo (GET /tipos-tarea, por `tipo_tarea_id`):
/// el tratamiento gasta insumo y la inspección no. El nombre solo queda de respaldo si el ERP no da el tipo.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues({'access_token': 'tok'}));

  Map<String, dynamic> tarea(int id, int tipoId, String nombre) =>
      {'id': id, 'lote_id': 1, 'tipo_tarea_id': tipoId, 'tipo': nombre, 'app_registro': 'SANIDAD', 'estado': 'PENDIENTE'};

  final tipos = [
    {'id': 97, 'nombre': 'Inspeccion Fitosanitaria', 'app_registro': 'SANIDAD', 'consume_insumos': false},
    {'id': 106, 'nombre': 'Tratamiento Fitosanitario', 'app_registro': 'SANIDAD', 'consume_insumos': true},
    {'id': 120, 'nombre': 'Aplicación de control', 'app_registro': 'SANIDAD', 'consume_insumos': true},
    {'id': 121, 'nombre': 'Revisión de tratamientos', 'app_registro': 'SANIDAD', 'consume_insumos': false},
  ];

  test('el tipo decide, no el nombre', () {
    final porTipo = consumeInsumosPorTipo(tipos);
    final l = tareasAbiertasDeSanidad([tarea(1, 120, 'Aplicación de control'), tarea(2, 121, 'Revisión de tratamientos')], consumeInsumosPorTipo: porTipo);
    expect(l.firstWhere((t) => t.id == 1).esTratamiento, isTrue, reason: 'gasta insumo aunque no diga «tratamiento»');
    expect(l.firstWhere((t) => t.id == 2).esTratamiento, isFalse, reason: 'dice «tratamientos» pero no gasta insumo');
  });

  test('sin el dato del tipo (ERP anterior o tipo INACTIVO que ya no sale en /tipos-tarea) se usa el nombre', () {
    final l = tareasAbiertasDeSanidad([tarea(3, 999, 'Tratamiento Fitosanitario'), tarea(4, 998, 'Inspeccion Fitosanitaria')], consumeInsumosPorTipo: const {});
    expect(l.firstWhere((t) => t.id == 3).esTratamiento, isTrue);
    expect(l.firstWhere((t) => t.id == 4).esTratamiento, isFalse);
  });

  test('ErpService.misTareas cruza mis-tareas con /tipos-tarea; si /tipos-tarea falla, igual entrega las labores', () async {
    var tiposFalla = false;
    final erp = ErpService(
      cliente: ApiClient.erp(cliente: MockClient((r) async {
        if (r.url.path.endsWith('/tipos-tarea')) return tiposFalla ? http.Response('{}', 500) : http.Response(jsonEncode(tipos), 200);
        return http.Response(jsonEncode([tarea(5, 120, 'Aplicación de control')]), 200);
      })),
      fotosPorSubirDeLabor: (_) async => 0,
    );
    expect((await erp.misTareas()).single.esTratamiento, isTrue);
    tiposFalla = true;
    final sinTipos = await erp.misTareas();
    expect(sinTipos, hasLength(1), reason: 'un fallo de /tipos-tarea no deja al estudiante sin labores');
    expect(sinTipos.single.esTratamiento, isFalse, reason: 'sin el tipo, respaldo por nombre');
  });
}
