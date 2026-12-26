import 'package:flutter_test/flutter_test.dart';
import 'package:sanidad_uleam/models/afectacion_enfermedad.dart';
import 'package:sanidad_uleam/models/plazos_reinspeccion.dart';
import 'package:sanidad_uleam/models/tarea.dart';
import 'package:sanidad_uleam/utils/pendientes.dart';

import 'pantallas_test.dart' show afectacionJson;

/// DEF-27 (pruebas en teléfono del 07/12/2026): el Perforador del fruto salía en «Reinspecciones pendientes» con
/// fecha del 5 dic —la de su labor— aunque esa misma mañana ya se había reinspeccionado con «Mejoró», que es lo que
/// mostraba la pantalla de la labor. La fecha planificada por el docente seguía mandando después de atendida, así que
/// Pendientes decía «te falta» y la labor decía «ya está». Ahora la planificada manda solo mientras esté sin atender.
void main() {
  final hoy = DateTime(2026, 12, 7);
  // Ronda final: los días salen de la tabla reinspeccion_dias (la afectación de prueba es SEVERA: 3 días).
  const plazos = PlazosReinspeccion({'SEVERA': 3, 'MODERADA': 7, 'LEVE': 15});

  Map<String, dynamic> tratamiento(String fecha) =>
      {'id': 8, 'tipo_evento': 'TRATAMIENTO', 'tarea_id': 56, 'insumo_id': 5, 'estado': 'REGISTRADO', 'fecha': fecha};

  Map<String, dynamic> seguimiento(String fecha, {String resultado = 'MEJORO'}) =>
      {'id': 9, 'tipo_evento': 'SEGUIMIENTO', 'tarea_id': 39, 'resultado': resultado, 'estado': 'REGISTRADO', 'fecha': fecha};

  AfectacionEnfermedad enSeguimiento(List<Map<String, dynamic>> eventos) =>
      AfectacionEnfermedad.fromJson(afectacionJson(estado: 'EN_SEGUIMIENTO', eventos: eventos)..['tratamientos'] = 1);

  /// Labor de inspección del lote 1 que cubre la planta 16, planificada para [fecha].
  TareaSanidad inspeccionDel(String fecha) => TareaSanidad.fromJson({
        'id': 39,
        'lote_id': 1,
        'tipo': 'Inspeccion Fitosanitaria',
        'estado': 'PENDIENTE',
        'fecha_fin': fecha,
        'plantas': [
          {'id': 16, 'codigo_planta': 'T001-L1-F03C04'},
        ],
      });

  test('DEF-27: reinspeccionada hoy deja de salir como vencida en la fecha de la labor', () {
    final a = enSeguimiento([tratamiento('2026-11-20'), seguimiento('2026-12-07')]);
    expect(construirPendientes([a], [inspeccionDel('2026-12-05')], hoy, plazos: plazos), isEmpty,
        reason: 'la siguiente toca el 10 dic, tres días (SEVERA) después de la reinspección');
  });

  test('DEF-27: una labor atendida el mismo día en que estaba planificada también queda cumplida', () {
    final sinAtender = enSeguimiento([tratamiento('2026-11-20')]);
    expect(construirPendientes([sinAtender], [inspeccionDel('2026-12-05')], hoy, plazos: plazos), hasLength(1));

    final atendida = enSeguimiento([tratamiento('2026-11-20'), seguimiento('2026-12-05')]);
    expect(construirPendientes([atendida], [inspeccionDel('2026-12-05')], hoy, plazos: plazos), isEmpty);
  });

  test('la fecha planificada sigue mandando mientras nadie la haya atendido (si es posterior a la sugerida)', () {
    final a = enSeguimiento([tratamiento('2026-11-20'), seguimiento('2026-12-01')]);
    final p = construirPendientes([a], [inspeccionDel('2026-12-05')], hoy, plazos: plazos).single; // sugerida: 4 dic
    expect(p.tipo, TipoPendiente.reinspeccion);
    expect(p.fecha, DateTime(2026, 12, 5));
    expect(p.fechaSugerida, isFalse, reason: 'la puso el docente, no la app');
  });

  test('tratada y nunca reinspeccionada aparece siempre, con la fecha de su labor', () {
    final a = enSeguimiento([tratamiento('2026-12-06')]);
    final p = construirPendientes([a], [inspeccionDel('2026-12-20')], hoy, plazos: plazos).single;
    expect(p.fecha, DateTime(2026, 12, 20));
    expect(p.fechaSugerida, isFalse);
  });

  test('sin labor planificada se cuentan los días de la tabla desde la última reinspección', () {
    const quince = PlazosReinspeccion({'SEVERA': 15}); // una tabla cambiada por el docente
    final reciente = enSeguimiento([tratamiento('2026-11-10'), seguimiento('2026-12-01')]);
    expect(construirPendientes([reciente], const [], hoy, plazos: quince), isEmpty, reason: 'vence el 16 dic');

    final vencida = enSeguimiento([tratamiento('2026-11-01'), seguimiento('2026-11-20')]);
    final p = construirPendientes([vencida], const [], hoy, plazos: quince).single;
    expect(p.fecha, DateTime(2026, 12, 5));
    expect(p.fechaSugerida, isTrue, reason: 'la calculó la app');
  });
}
