import 'package:flutter_test/flutter_test.dart';
import 'package:sanidad_uleam/models/afectacion_enfermedad.dart';
import 'package:sanidad_uleam/utils/linea_de_vida.dart';

import 'pantallas_test.dart' show afectacionJson;

/// MEJ-01: el historial de una planta mostraba una lista de afectaciones sueltas, sin contar qué pasó
/// entre una y otra. La línea de vida arma la historia completa: sembrada, enfermó, se trató, se
/// recuperó, estuvo sana tantos días, volvió a enfermar.
void main() {
  final hoy = DateTime(2026, 12, 21);

  Map<String, dynamic> tratamiento(String fecha, {String insumo = 'Mancozeb'}) =>
      {'id': 8, 'tipo_evento': 'TRATAMIENTO', 'tarea_id': 56, 'insumo': insumo, 'estado': 'REGISTRADO', 'fecha': fecha};

  Map<String, dynamic> seguimiento(String fecha, String resultado) =>
      {'id': 9, 'tipo_evento': 'SEGUIMIENTO', 'tarea_id': 39, 'resultado': resultado, 'estado': 'REGISTRADO', 'fecha': fecha};

  AfectacionEnfermedad afectacion({
    required int id,
    required String deteccion,
    required String estado,
    List<Map<String, dynamic>> eventos = const [],
  }) =>
      AfectacionEnfermedad.fromJson(afectacionJson(id: id, estado: estado, eventos: eventos)
        ..['fecha_deteccion'] = deteccion
        ..['tratamientos'] = eventos.where((e) => e['tipo_evento'] == 'TRATAMIENTO').length);

  test('una planta sin afectaciones y sin fecha de siembra no tiene línea', () {
    expect(construirLineaDeVida(const [], hoy), isEmpty);
  });

  test('la siembra abre la historia y el tramo sano se cuenta hasta la primera detección', () {
    final a = afectacion(id: 1, deteccion: '2026-10-14', estado: 'ABIERTA');
    final n = construirLineaDeVida([a], hoy, fechaSiembra: '2026-09-14');
    expect(n.first.tipo, TipoNodo.siembra);
    expect(n[1].tipo, TipoNodo.sana);
    expect(n[1].detalle, 'durante 30 días');
    expect(n[2].tipo, TipoNodo.deteccion);
  });

  test('cuenta la historia completa: enfermó, se trató, se recuperó y volvió a enfermar', () {
    final primera = afectacion(id: 1, deteccion: '2026-10-14', estado: 'RESUELTA', eventos: [
      tratamiento('2026-10-16'),
      seguimiento('2026-10-21', 'CONTROLADA'),
    ]);
    final segunda = afectacion(id: 2, deteccion: '2026-12-05', estado: 'EN_SEGUIMIENTO', eventos: [
      tratamiento('2026-12-06', insumo: 'Aceite agrícola'),
    ]);
    final n = construirLineaDeVida([primera, segunda], hoy);
    final tipos = n.map((x) => x.tipo).toList();
    expect(tipos, [
      TipoNodo.deteccion,
      TipoNodo.tratamiento,
      TipoNodo.reinspeccion,
      TipoNodo.recuperada,
      TipoNodo.sana, // el mes y medio entre que se curó y volvió a enfermar
      TipoNodo.deteccion,
      TipoNodo.tratamiento,
      TipoNodo.enCurso,
    ]);
    expect(n[1].titulo, 'Tratada con Mancozeb');
    expect(n[3].detalle, 'duró 7 días');
    expect(n[4].detalle, 'durante 1 mes'); // del 21 oct al 5 dic: se redondea a meses a partir de un mes
  });

  test('no dice que estuvo sana si otra afectación seguía abierta en ese tramo', () {
    final abierta = afectacion(id: 1, deteccion: '2026-10-14', estado: 'EN_SEGUIMIENTO', eventos: [tratamiento('2026-10-16')]);
    final segunda = afectacion(id: 2, deteccion: '2026-11-20', estado: 'ABIERTA');
    final n = construirLineaDeVida([abierta, segunda], hoy);
    expect(n.where((x) => x.tipo == TipoNodo.sana), isEmpty);
  });

  test('una falsa alarma se cierra como descartada, no como recuperada', () {
    final a = afectacion(id: 1, deteccion: '2026-12-01', estado: 'RESUELTA', eventos: [seguimiento('2026-12-02', 'DESCARTADA')]);
    final n = construirLineaDeVida([a], hoy);
    expect(n.where((x) => x.tipo == TipoNodo.recuperada).single.titulo, startsWith('Descartada'));
  });

  test('las afectaciones anuladas no entran en la historia', () {
    final a = afectacion(id: 1, deteccion: '2026-12-01', estado: 'ANULADA');
    expect(construirLineaDeVida([a], hoy), isEmpty);
  });

  test('si la última se resolvió, cierra diciendo cuánto lleva sana', () {
    final a = afectacion(id: 1, deteccion: '2026-11-01', estado: 'RESUELTA', eventos: [
      tratamiento('2026-11-02'),
      seguimiento('2026-11-21', 'CONTROLADA'),
    ]);
    final n = construirLineaDeVida([a], hoy);
    expect(n.last.tipo, TipoNodo.sana);
    expect(n.last.detalle, 'desde hace 30 días');
  });
}
