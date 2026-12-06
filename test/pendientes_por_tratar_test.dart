import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Color;
import 'package:sanidad_uleam/models/afectacion_enfermedad.dart';
import 'package:sanidad_uleam/models/estado_sanidad.dart';
import 'package:sanidad_uleam/utils/pendientes.dart';

import 'pantallas_test.dart' show afectacionJson, afectacionTratada;

/// DEF-23: una afectación sin tratamiento que un seguimiento dejó EN_SEGUIMIENTO (antes de la corrección del servidor)
/// salía de «Por tratar» durante 15 días. «Por tratar» depende de no tener tratamiento vigente, no solo del estado.
void main() {
  final hoy = DateTime(2026, 12, 6);
  AfectacionEnfermedad a(Map<String, dynamic> j) => AfectacionEnfermedad.fromJson(j);

  test('EN_SEGUIMIENTO sin tratamiento vuelve a «Por tratar»', () {
    final vieja = a(afectacionJson(estado: 'EN_SEGUIMIENTO', eventos: [
      {'id': 7, 'tipo_evento': 'SEGUIMIENTO', 'tarea_id': 39, 'resultado': 'MEJORO', 'fecha': '2026-12-05T17:00:00.000Z', 'estado': 'REGISTRADO'},
    ]));
    expect(vieja.porTratar, isTrue);
    expect(construirPendientes([vieja], const [], hoy).single.tipo, TipoPendiente.porTratar);
  });

  test('con un tratamiento vigente no está por tratar; con el tratamiento anulado sí', () {
    expect(a(afectacionTratada()).porTratar, isFalse);
    final anulado = a(afectacionJson(estado: 'EN_SEGUIMIENTO', eventos: [
      {'id': 8, 'tipo_evento': 'TRATAMIENTO', 'tarea_id': 56, 'estado': 'ANULADO'},
    ]));
    expect(anulado.porTratar, isTrue);
  });

  // COLOR-01 (pruebas en teléfono del 06/12): «En seguimiento» salía ámbar en una pantalla y azul en otra.
  test('COLOR-01: cada estado de afectación usa los colores de EstadoSanidad', () {
    expect(estadoDeAfectacion('ABIERTA'), EstadoSanidad.porTratar);
    expect(estadoDeAfectacion('EN_SEGUIMIENTO'), EstadoSanidad.enSeguimiento);
    expect(estadoDeAfectacion('RESUELTA'), EstadoSanidad.resuelta);
    expect(EstadoSanidad.enSeguimiento.color, const Color(0xFF92400E)); // ámbar
  });

  test('una resuelta nunca está por tratar', () {
    expect(a(afectacionJson(estado: 'RESUELTA')).porTratar, isFalse);
  });
}
