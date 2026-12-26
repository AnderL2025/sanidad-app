import 'package:material_ui/material_ui.dart' show DateTimeRange;
import 'package:flutter_test/flutter_test.dart';
import 'package:sanidad_uleam/models/afectacion_enfermedad.dart';
import 'package:sanidad_uleam/models/plazos_reinspeccion.dart';
import 'package:sanidad_uleam/models/insumo.dart';
import 'package:sanidad_uleam/models/tarea.dart';
import 'package:sanidad_uleam/utils/pendientes.dart';
import 'package:sanidad_uleam/widgets/filtros_historial.dart';
import 'package:sanidad_uleam/widgets/linea_eventos.dart';
import 'package:sanidad_uleam/models/tipo_afectacion.dart';

AfectacionEnfermedad afectacion({
  required int id,
  required int planta,
  String estado = 'ABIERTA',
  int? tarea,
  List<Map<String, dynamic>> eventos = const [],
}) =>
    AfectacionEnfermedad.fromJson({
      'id': id,
      'lote_id': 1,
      'planta_id': planta,
      'tarea_id': tarea,
      'estado': estado,
      'eventos': eventos,
    });

void main() {
  group('tareasAbiertasDeSanidad', () {
    final base = {'id': 1, 'lote_id': 1, 'estado': 'PENDIENTE', 'tipo': 'Inspeccion Fitosanitaria', 'app_registro': 'SANIDAD'};

    test('solo deja las de Sanidad que siguen abiertas', () {
      final r = tareasAbiertasDeSanidad([
        base,
        {...base, 'id': 2, 'app_registro': 'PRODUCCION'},
        {...base, 'id': 3, 'estado': 'FINALIZADA'},
        {...base, 'id': 4, 'estado': 'CANCELADA'},
        {...base, 'id': 5, 'estado': 'EN_PROCESO'},
      ]);
      expect(r.map((t) => t.id), [1, 5]);
    });

    test('acepta la lista envuelta en data y app_registro dentro del tipo', () {
      final r = tareasAbiertasDeSanidad({
        'data': [
          {'id': 7, 'lote': {'id': 2, 'nombre_lote': 'Norte'}, 'estado': 'pendiente', 'tipo': {'nombre_tarea': 'Tratamiento Fitosanitario', 'app_registro': 'SANIDAD'}},
        ],
      });
      expect(r.single.loteId, 2);
      expect(r.single.lote, 'Norte');
      expect(r.single.esTratamiento, isTrue);
    });

    test('una tarea mal formada se ignora y las demás se muestran', () {
      final r = tareasAbiertasDeSanidad([
        base,
        {...base, 'id': null},
        {...base, 'id': 'abc'},
        {...base, 'id': 3, 'lote_id': null},
        {...base, 'id': 4, 'tipo': null},
        'no es una tarea',
        {...base, 'id': 5, 'plantas': 'mal', 'insumos': 7},
      ]);
      expect(r.map((t) => t.id), [1, 5]);
      expect(r.last.todoElLote, isTrue);
    });

    test('la más próxima primero; una respuesta rara no rompe', () {
      final r = tareasAbiertasDeSanidad([
        {...base, 'id': 1, 'fecha_fin': '2026-11-20'},
        {...base, 'id': 2, 'fecha_fin': '2026-11-02'},
      ]);
      expect(r.map((t) => t.id), [2, 1]);
      expect(tareasAbiertasDeSanidad('nada'), isEmpty);
    });
  });

  group('TareaSanidad.fromJson', () {
    test('plantas vacías significan todo el lote', () {
      final t = TareaSanidad.fromJson({'id': 1, 'lote_id': 1, 'tipo': 'Inspeccion Fitosanitaria', 'plantas': []});
      expect(t.todoElLote, isTrue);
      expect(t.esTratamiento, isFalse);
    });

    test('lee plantas e insumos planificados, también con planta_id suelto', () {
      final t = TareaSanidad.fromJson({
        'id': 56,
        'lote_id': 1,
        'tipo': 'Tratamiento Fitosanitario',
        'plantas': [
          {'id': 16, 'codigo_planta': 'T001-L1-F03C04'},
        ],
        'insumos': [
          {'insumo_id': 5, 'nombre': 'Insecticida', 'unidad': 'L', 'cantidad_planificada': '0.20'},
        ],
      });
      expect(t.plantas.single.codigo, 'T001-L1-F03C04');
      expect(t.insumos.single.cantidad, 0.2);
      expect(TareaSanidad.fromJson({'id': 1, 'lote_id': 1, 'tipo': 'x', 'planta_id': 9}).plantas.single.id, 9);
    });
  });

  group('afectacionesDeTarea', () {
    final deUnaPlanta = TareaSanidad.fromJson({'id': 60, 'lote_id': 1, 'tipo': 'Inspeccion Fitosanitaria', 'plantas': [{'id': 16}]});
    final delLote = TareaSanidad.fromJson({'id': 60, 'lote_id': 1, 'tipo': 'Inspeccion Fitosanitaria'});

    test('solo las activas de las plantas de la tarea', () {
      final r = afectacionesDeTarea(deUnaPlanta, [
        afectacion(id: 1, planta: 16),
        afectacion(id: 2, planta: 9),
        afectacion(id: 3, planta: 16, estado: 'RESUELTA'),
      ]);
      expect(r.map((a) => a.registroId), [1]);
    });

    test('sin plantas toma todo el lote', () {
      expect(afectacionesDeTarea(delLote, [afectacion(id: 1, planta: 16), afectacion(id: 2, planta: 9)]), hasLength(2));
    });

    test('una afectación detectada en esta labor y tratada después sí se reinspecciona en ella', () {
      final r = afectacionesDeTarea(deUnaPlanta, [
        afectacion(id: 4, planta: 16, estado: 'EN_SEGUIMIENTO', tarea: 60, eventos: [
          {'id': 8, 'tipo_evento': 'TRATAMIENTO', 'tarea_id': 56},
        ]),
        afectacion(id: 5, planta: 16, tarea: 60), // hallazgo nuevo de esta labor, sin eventos
      ]);
      expect(r.map((a) => a.registroId), [4]);
    });

    test('conserva la que esta tarea cerró y excluye la que esta tarea detectó', () {
      final r = afectacionesDeTarea(delLote, [
        afectacion(id: 1, planta: 16, estado: 'RESUELTA', eventos: [
          {'id': 9, 'tipo_evento': 'SEGUIMIENTO', 'tarea_id': 60, 'resultado': 'CONTROLADA'},
        ]),
        afectacion(id: 2, planta: 9, tarea: 60),
      ]);
      expect(r.map((a) => a.registroId), [1]);
    });
  });

  group('construirPendientes', () {
    final hoy = DateTime(2026, 11, 20);
    // Ronda final: los días salen de la tabla reinspeccion_dias (estas afectaciones son LEVE: 15 días).
    const tabla = PlazosReinspeccion({'SEVERA': 3, 'MODERADA': 7, 'LEVE': 15});
    AfectacionEnfermedad a0({required int id, String estado = 'ABIERTA', String sev = 'LEVE', String fecha = '2026-10-01', List<Map<String, dynamic>> eventos = const []}) =>
        AfectacionEnfermedad.fromJson({'id': id, 'lote_id': 1, 'planta_id': id, 'estado': estado, 'severidad': sev, 'fecha_deteccion': fecha, 'eventos': eventos});
    Map<String, dynamic> trat(String f) => {'id': 1, 'tipo_evento': 'TRATAMIENTO', 'fecha': f};
    TareaSanidad labor(String tipo, int planta, {String? fin}) => TareaSanidad.fromJson({'id': 90, 'lote_id': 1, 'tipo': tipo, 'plantas': [{'id': planta}], 'fecha_fin': fin});

    test('por tratar: primero la más severa y, a igual severidad, la más antigua', () {
      final r = construirPendientes([
        a0(id: 1, sev: 'LEVE', fecha: '2026-09-01'),
        a0(id: 2, sev: 'SEVERA', fecha: '2026-10-05'),
        a0(id: 3, sev: 'SEVERA', fecha: '2026-10-01'),
      ], const [], hoy, plazos: tabla);
      expect(r.map((i) => i.afectacion.registroId), [3, 2, 1]);
    });

    Map<String, dynamic> seg(String f, [String r = 'MEJORO']) => {'id': 2, 'tipo_evento': 'SEGUIMIENTO', 'fecha': f, 'resultado': r};

    test('tratada y sin reinspección: siempre aparece, con fecha sugerida de 15 días (LEVE en la tabla)', () {
      final r = construirPendientes([
        a0(id: 1, estado: 'EN_SEGUIMIENTO', eventos: [trat('2026-11-01')]), // vencida el 16/11
        a0(id: 2, estado: 'EN_SEGUIMIENTO', eventos: [trat('2026-11-10')]), // sugerida para el 25/11
      ], const [], hoy, plazos: tabla);
      expect(r.map((i) => i.afectacion.registroId), [1, 2]);
      expect(r.every((i) => i.fechaSugerida), isTrue);
      expect(r.last.fecha, DateTime(2026, 11, 25));
    });

    test('finalizar la labor no la saca de la lista: solo un SEGUIMIENTO lo hace', () {
      final tratada = a0(id: 1, estado: 'EN_SEGUIMIENTO', eventos: [trat('2026-11-10')]);
      final conLabor = construirPendientes([tratada], [labor('Inspeccion Fitosanitaria', 1, fin: '2026-11-28')], hoy, plazos: tabla);
      final laborFinalizada = construirPendientes([tratada], const [], hoy, plazos: tabla); // la labor ya no llega en mis-tareas
      expect(conLabor.single.fechaSugerida, isFalse);
      expect(laborFinalizada.single.afectacion.registroId, 1);
      expect(laborFinalizada.single.fechaSugerida, isTrue);
      final reinspeccionada = a0(id: 1, estado: 'EN_SEGUIMIENTO', eventos: [trat('2026-11-10'), seg('2026-11-18')]);
      expect(construirPendientes([reinspeccionada], const [], hoy, plazos: tabla), isEmpty);
    });

    test('reinspeccionada sin cerrar: vuelve a aparecer cuando vence la siguiente', () {
      expect(construirPendientes([a0(id: 1, estado: 'EN_SEGUIMIENTO', eventos: [trat('2026-10-01'), seg('2026-11-01')])], const [], hoy, plazos: tabla), hasLength(1));
      expect(construirPendientes([a0(id: 1, estado: 'EN_SEGUIMIENTO', eventos: [trat('2026-10-01'), seg('2026-11-10')])], const [], hoy, plazos: tabla), isEmpty);
    });

    test('un seguimiento anulado no cuenta', () {
      final a = a0(id: 1, estado: 'EN_SEGUIMIENTO', eventos: [trat('2026-11-10'), {...seg('2026-11-18'), 'estado': 'ANULADO'}]);
      expect(construirPendientes([a], const [], hoy, plazos: tabla), hasLength(1));
    });

    test('una labor de reinspección planificada manda sobre la fecha sugerida solo si es posterior', () {
      final tratada = a0(id: 1, estado: 'EN_SEGUIMIENTO', eventos: [trat('2026-11-10')]); // sugerida: 25 nov
      final r = construirPendientes([tratada], [labor('Inspeccion Fitosanitaria', 1, fin: '2026-11-18')], hoy, plazos: tabla);
      expect(r.single.fechaSugerida, isTrue, reason: 'el 18 nov es antes que la sugerida: no adelanta la reinspección');
      expect(r.single.fecha, DateTime(2026, 11, 25));
      expect(construirPendientes([tratada], [labor('Inspeccion Fitosanitaria', 1, fin: '2026-12-01')], hoy, plazos: tabla).single.fecha, DateTime(2026, 12, 1));
    });

    test('solo enlaza la labor del tipo y la planta correctos; las resueltas no salen', () {
      final r = construirPendientes([a0(id: 1), a0(id: 2, estado: 'RESUELTA')], [labor('Inspeccion Fitosanitaria', 1), labor('Tratamiento Fitosanitario', 9)], hoy);
      expect(r.single.labor, isNull);
    });
  });

  test('textoResultado distingue si hubo tratamiento', () {
    expect(textoResultado('MEJORO', tratada: true), 'el tratamiento funcionó');
    expect(textoResultado('MEJORO', tratada: false), 'mejoró');
    expect(textoResultado('SIN_CAMBIOS', tratada: true), 'el tratamiento no cambió la situación');
    expect(textoResultado('DESCARTADA', tratada: false), 'falsa alarma');
  });

  test('FiltroHistorial filtra por tipo y por rango, con los extremos incluidos', () {
    final f = FiltroHistorial(tipo: TipoAfectacion.plaga, rango: DateTimeRange(start: DateTime(2026, 10, 1), end: DateTime(2026, 10, 31)));
    expect(f.cumple(TipoAfectacion.plaga, '2026-10-31'), isTrue);
    expect(f.cumple(TipoAfectacion.plaga, '2026-11-01'), isFalse);
    expect(f.cumple(TipoAfectacion.enfermedad, '2026-10-15'), isFalse);
    expect(const FiltroHistorial().cumple(TipoAfectacion.enfermedad, null), isTrue);
  });

  test('eventoDeTarea ignora los anulados y distingue el tipo', () {
    final a = afectacion(id: 1, planta: 16, eventos: [
      {'id': 1, 'tipo_evento': 'TRATAMIENTO', 'tarea_id': 56, 'estado': 'ANULADO'},
      {'id': 2, 'tipo_evento': 'SEGUIMIENTO', 'tarea_id': 56, 'resultado': 'MEJORO'},
    ]);
    expect(a.eventoDeTarea(56, tipo: 'TRATAMIENTO'), isNull);
    expect(a.eventoDeTarea(56)?.id, 2);
    expect(a.eventoDeTarea(99), isNull);
  });

  test('Insumo lee el stock numérico o en texto', () {
    expect(Insumo.fromJson({'id': 5, 'nombre': 'x', 'stock_actual': '1.50'}).stock, 1.5);
    expect(Insumo.fromJson({'id': 5, 'nombre': 'x', 'estado': 'INACTIVO'}).activo, isFalse);
  });
}
