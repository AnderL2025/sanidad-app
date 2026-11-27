import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sanidad_uleam/models/foto_evidencia.dart';
import 'package:sanidad_uleam/models/tarea.dart';

/// Respuestas REALES de backend-agronomia (Jenner, DEVjenner 5fa36a1) sobre la base de prueba v13 (datos falsos),
/// capturadas el 27/11/2026. Hasta hoy la app solo se había probado con el formato del ERP simulado.
void main() {
  final tareas = jsonDecode(File('test/fixtures/erp_real_mis_tareas.json').readAsStringSync()) as List;
  final fotos = jsonDecode(File('test/fixtures/erp_real_evidencias.json').readAsStringSync()) as List;
  Map<String, dynamic> tarea(int id) => Map<String, dynamic>.from(tareas.firstWhere((t) => t['id'] == id) as Map);

  test('la labor de Sanidad del ERP real se lee completa', () {
    final j = tarea(56);
    expect(TareaSanidad.esDeSanidad(j), isTrue);
    final t = TareaSanidad.fromJson(j);
    expect(t.tipo, 'Tratamiento Fitosanitario');
    expect(t.esTratamiento, isTrue);
    expect(t.loteId, 1);
    expect(t.lote, 'Lote 1');
    expect(t.plantas.single.id, 16);
    expect(t.plantas.single.codigo, 'T001-L1-F03C04');
    expect(t.insumos.single.insumoId, 5);
    expect(t.insumos.single.unidad, 'L');
    expect(t.fotosMinimas, 0); // así lo manda hoy el ERP real (J2 en INTEGRACION_JENNER.md)
  });

  // DEF-15: el ERP real llama «planificado» a la cantidad prevista; la app solo buscaba cantidad_planificada/cantidad
  // (nombres del simulador), así que la cantidad planificada llegaba vacía.
  test('DEF-15: la cantidad planificada del ERP real («planificado») se lee', () {
    expect(TareaSanidad.fromJson(tarea(56)).insumos.single.cantidad, 0.2);
  });

  test('una labor de Producción del ERP real no se toma como de Sanidad', () {
    expect(TareaSanidad.esDeSanidad(tarea(45)), isFalse);
  });

  test('la ficha de foto del ERP real se lee', () {
    final f = FotoEvidencia.fromJson(Map<String, dynamic>.from(fotos.single as Map));
    expect(f.afectacionEventoId, 1);
    expect(f.url, '/agronomia/evidencias/6/archivo');
    expect(f.urlMiniatura, '/agronomia/evidencias/6/archivo?tam=miniatura');
    expect(f.oculta, isFalse);
  });
}
