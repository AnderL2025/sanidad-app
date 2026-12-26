import 'package:flutter_test/flutter_test.dart';
import 'package:sanidad_uleam/models/afectacion_enfermedad.dart';
import 'package:sanidad_uleam/models/lote.dart';
import 'package:sanidad_uleam/models/plazos_reinspeccion.dart';
import 'package:sanidad_uleam/models/tarea.dart';
import 'package:sanidad_uleam/utils/conteo_labor.dart';
import 'package:sanidad_uleam/utils/linea_de_vida.dart';
import 'package:sanidad_uleam/utils/pendientes.dart';

import 'pantallas_test.dart' show afectacionJson;

/// Ronda final (26/12/2026).
void main() {
  final hoy = DateTime(2026, 12, 22);
  const tabla = PlazosReinspeccion({'SEVERA': 3, 'MODERADA': 7, 'LEVE': 15}); // la de guanabana_prueba

  Map<String, dynamic> tratamiento(String fecha) =>
      {'id': 8, 'tipo_evento': 'TRATAMIENTO', 'tarea_id': 56, 'insumo_id': 5, 'estado': 'REGISTRADO', 'fecha': fecha};

  Map<String, dynamic> seguimiento(String fecha, {String resultado = 'MEJORO', String? severidad}) => {
        'id': 9,
        'tipo_evento': 'SEGUIMIENTO',
        'tarea_id': 39,
        'resultado': resultado,
        'estado': 'REGISTRADO',
        'fecha': fecha,
        'severidad': ?severidad,
      };

  AfectacionEnfermedad afectacion({
    int id = 4,
    int planta = 16,
    int lote = 1,
    String deteccion = '2026-12-01',
    String estado = 'EN_SEGUIMIENTO',
    String? severidad = 'SEVERA',
    List<Map<String, dynamic>> eventos = const [],
    String? fechaResolucion,
  }) =>
      AfectacionEnfermedad.fromJson(afectacionJson(id: id, planta: planta, estado: estado, eventos: eventos)
        ..['lote_id'] = lote
        ..['fecha_deteccion'] = deteccion
        ..['severidad'] = severidad
        ..['fecha_resolucion'] = fechaResolucion
        ..['tratamientos'] = eventos.where((e) => e['tipo_evento'] == 'TRATAMIENTO').length);

  group('1 · días de reinspección desde la tabla reinspeccion_dias', () {
    test('lee la respuesta del servidor, directa o en data; vacía no es una tabla', () {
      final directa = PlazosReinspeccion.deRespuesta([
        {'severidad': 'SEVERA', 'dias': 3},
        {'severidad': 'moderada', 'dias': '7'},
      ])!;
      expect(directa.dias('SEVERA'), 3);
      expect(directa.dias('MODERADA'), 7);
      expect(directa.dias('LEVE'), isNull, reason: 'sin fila para LEVE no hay plazo: no se inventa');
      expect(PlazosReinspeccion.deRespuesta({'data': [{'severidad': 'LEVE', 'dias': 15}]})!.dias('leve'), 15);
      expect(PlazosReinspeccion.deRespuesta(const []), isNull);
      expect(PlazosReinspeccion.deRespuesta(null), isNull);
    });

    for (final (severidad, dias, esperada) in [('SEVERA', 3, DateTime(2026, 12, 13)), ('MODERADA', 7, DateTime(2026, 12, 17)), ('LEVE', 15, DateTime(2026, 12, 25))]) {
      test('$severidad: tratada el 10 dic, toca $dias días después', () {
        final a = afectacion(severidad: severidad, eventos: [tratamiento('2026-12-10')]);
        final p = construirPendientes([a], const [], hoy, plazos: tabla).single;
        expect(p.fecha, esperada);
        expect(p.fechaSugerida, isTrue);
      });
    }

    test('si el docente cambia la tabla (SEVERA = 5), la fecha cambia con ella', () {
      final a = afectacion(severidad: 'SEVERA', eventos: [tratamiento('2026-12-10')]);
      const cambiada = PlazosReinspeccion({'SEVERA': 5, 'MODERADA': 7, 'LEVE': 15});
      expect(construirPendientes([a], const [], hoy, plazos: cambiada).single.fecha, DateTime(2026, 12, 15));
    });

    test('cuenta con la severidad ACTUAL: la que dejó la última reinspección, no la de la detección', () {
      // Detectada SEVERA y bajada a LEVE en la reinspección del 10 dic: la siguiente, 15 días después.
      final json = afectacionJson(estado: 'EN_SEGUIMIENTO', eventos: [
        tratamiento('2026-12-02'),
        seguimiento('2026-12-10', severidad: 'LEVE'),
      ])
        ..['fecha_deteccion'] = '2026-12-01'
        ..['severidad_inicial'] = 'SEVERA'
        ..['tratamientos'] = 1;
      final sinVista = AfectacionEnfermedad.fromJson({...json}..remove('severidad'));
      expect(severidadActual(sinVista), 'LEVE', reason: 'sin el dato de la vista, la del último evento');
      expect(construirPendientes([sinVista], const [], hoy, plazos: tabla), isEmpty, reason: 'LEVE: toca el 25 dic, aún no');
      expect(construirPendientes([sinVista], const [], DateTime(2026, 12, 26), plazos: tabla).single.fecha, DateTime(2026, 12, 25));
      final conVista = AfectacionEnfermedad.fromJson({...json, 'severidad': 'MODERADA'});
      expect(severidadActual(conVista), 'MODERADA', reason: 'la vista del servidor manda');
      expect(construirPendientes([conVista], const [], hoy, plazos: tabla).single.fecha, DateTime(2026, 12, 17));
    });

    test('sin tabla descargada: «Sin plazo definido», sin inventar un número', () {
      final a = afectacion(eventos: [tratamiento('2026-12-10')]);
      final p = construirPendientes([a], const [], hoy).single;
      expect(p.fecha, isNull);
      expect(cuandoToca(p, hoy), 'Sin plazo definido');
      expect(diasDeAtraso(p, hoy), 0);
    });

    test('sin tabla, una labor planificada después del último evento sí da fecha', () {
      final labor = TareaSanidad.fromJson({'id': 39, 'lote_id': 1, 'tipo': 'Inspeccion Fitosanitaria', 'fecha_fin': '2026-12-28', 'plantas': []});
      final p = construirPendientes([afectacion(eventos: [tratamiento('2026-12-10')])], [labor], hoy).single;
      expect(p.fecha, DateTime(2026, 12, 28));
      expect(p.fechaSugerida, isFalse);
    });

    test('las que no tienen plazo van al final de las reinspecciones', () {
      const soloSevera = PlazosReinspeccion({'SEVERA': 3});
      final leve = afectacion(id: 1, severidad: 'LEVE', eventos: [tratamiento('2026-12-01')]);
      final severa = afectacion(id: 2, severidad: 'SEVERA', eventos: [tratamiento('2026-12-15')]);
      expect(construirPendientes([leve, severa], const [], hoy, plazos: soloSevera).map((i) => i.afectacion.registroId), [2, 1]);
    });
  });

  group('2 · fecha sugerida = último evento + días de su severidad', () {
    TareaSanidad inspeccionDel(String fecha) =>
        TareaSanidad.fromJson({'id': 39, 'lote_id': 1, 'tipo': 'Inspeccion Fitosanitaria', 'fecha_fin': fecha, 'plantas': []});

    test('caso del teléfono: severa tratada el 7 dic ya no sale «Atrasada desde el 7 dic»', () {
      final a = afectacion(deteccion: '2026-12-07', eventos: [tratamiento('2026-12-07')]);
      for (final plan in ['2026-12-06', '2026-12-07', '2026-12-09']) {
        final p = construirPendientes([a], [inspeccionDel(plan)], hoy, plazos: tabla).single;
        expect(p.fecha, DateTime(2026, 12, 10), reason: 'planificada $plan: no es posterior a 7 dic + 3');
        expect(cuandoToca(p, hoy), 'Atrasada 12 días · desde el 10 dic 2026');
      }
    });

    test('la planificada posterior a la sugerida gana', () {
      final a = afectacion(deteccion: '2026-12-07', eventos: [tratamiento('2026-12-07')]);
      final p = construirPendientes([a], [inspeccionDel('2026-12-11')], hoy, plazos: tabla).single;
      expect(p.fecha, DateTime(2026, 12, 11));
      expect(cuandoToca(p, hoy), 'Atrasada 11 días · desde el 11 dic 2026');
      expect(p.fechaSugerida, isFalse);
    });
  });

  group('3 · cada labor cuenta solo su lote y su alcance', () {
    // Como en el teléfono: Lote 1 con 4 por tratar y 6 más repartidas en otros lotes (10 en total).
    final todas = [
      for (var i = 0; i < 4; i++) afectacion(id: 100 + i, planta: 20 + i, lote: 1, estado: 'ABIERTA'),
      for (var i = 0; i < 6; i++) afectacion(id: 200 + i, planta: 40 + i, lote: 2 + i % 3, estado: 'ABIERTA'),
    ];

    test('la labor de todo el Lote 1 dice 4, no 10', () {
      final labor = TareaSanidad.fromJson({'id': 62, 'lote_id': 1, 'tipo': 'Inspeccion Fitosanitaria', 'plantas': []});
      expect(pendientesDeLabor(labor, todas, const []).porTratar, 4);
    });

    test('una labor de algunas plantas cuenta solo esas plantas de su lote', () {
      final labor = TareaSanidad.fromJson({
        'id': 63,
        'lote_id': 1,
        'tipo': 'Inspeccion Fitosanitaria',
        'plantas': [{'id': 20}, {'id': 21}, {'id': 40}], // la 40 es de otro lote
      });
      expect(pendientesDeLabor(labor, todas, const []).porTratar, 2);
    });

    test('lo mismo para la lista de la labor: no entran afectaciones de otro lote', () {
      final labor = TareaSanidad.fromJson({'id': 62, 'lote_id': 2, 'tipo': 'Inspeccion Fitosanitaria', 'plantas': []});
      expect(afectacionesDeTarea(labor, todas).every((a) => a.loteId == 2), isTrue);
    });
  });

  group('5 · datos de la vista v_fito_afectaciones_estado', () {
    test('fecha_resolucion llega del servidor y se guarda en la copia local', () {
      final a = afectacion(estado: 'RESUELTA', fechaResolucion: '2026-12-12');
      expect(a.fechaResolucion, '2026-12-12');
      expect(AfectacionEnfermedad.fromJson(a.toJson()).fechaResolucion, '2026-12-12');
    });

    test('la línea y la barra cierran en la fecha_resolucion de la vista', () {
      // El seguimiento que la cerró dice 10 dic, pero la vista (fuente del estado) dice 12 dic.
      final a = afectacion(estado: 'RESUELTA', deteccion: '2026-12-01', fechaResolucion: '2026-12-12', eventos: [
        tratamiento('2026-12-02'),
        seguimiento('2026-12-10', resultado: 'CONTROLADA'),
      ]);
      final n = construirLineaDeVida([a], hoy);
      expect(n.firstWhere((x) => x.tipo == TipoNodo.recuperada).fecha, DateTime(2026, 12, 12));
      final r = resumenDeVida([a], hoy)!;
      expect(r.tramos.last.inicio, DateTime.utc(2026, 12, 12));
      expect(r.diasSana, 10);
    });

    test('sin fecha_resolucion (copia antigua o sin conexión) se calcula como antes', () {
      final a = afectacion(estado: 'RESUELTA', deteccion: '2026-12-01', eventos: [
        tratamiento('2026-12-02'),
        seguimiento('2026-12-10', resultado: 'CONTROLADA'),
      ]);
      expect(construirLineaDeVida([a], hoy).firstWhere((x) => x.tipo == TipoNodo.recuperada).fecha, DateTime(2026, 12, 10));
    });
  });

  group('6 · barra en tres tramos: sin registros, sana y afectada', () {
    test('el lote trae su fecha de inicio de registro', () {
      expect(Lote.fromJson({'id': 1, 'codigo_lote': 'L1', 'fecha_inicio_registro': '2026-11-24'}).fechaInicioRegistro, '2026-11-24');
      expect(Lote.fromJson({'id': 1, 'codigo_lote': 'L1'}).fechaInicioRegistro, isNull);
    });

    // Los tres lotes del seed: siembra a 956, 991 y 164 días del inicio de registro.
    for (final (lote, hueco) in [('Lote 1', 956), ('Lote 2', 991), ('Lote 3', 164)]) {
      test('$lote: $hueco días grises antes de que el sistema registre', () {
        final inicioRegistro = DateTime(2026, 11, 24);
        final siembra = inicioRegistro.subtract(Duration(days: hueco));
        String iso(DateTime d) => d.toIso8601String().substring(0, 10);
        final a = afectacion(estado: 'ABIERTA', deteccion: '2026-12-10', eventos: const []);
        final r = resumenDeVida([a], hoy, fechaSiembra: iso(siembra), fechaInicioRegistro: '2026-11-24')!;
        expect(r.tramos.first.sinRegistros, isTrue);
        expect(r.tramos.first.dias, hueco);
        expect(r.diasSinRegistros, hueco);
        expect(r.tramos[1].sana, isTrue, reason: 'verde del 24 nov a la detección del 10 dic');
        expect(r.tramos[1].dias, 16);
        expect(r.tramos.last.afectado, isTrue);
        expect(r.diasTotal, hueco + 16 + 13);

        final n = construirLineaDeVida([a], hoy, fechaSiembra: iso(siembra), fechaInicioRegistro: '2026-11-24');
        expect(n[0].tipo, TipoNodo.siembra);
        expect(n[1].tipo, TipoNodo.inicioRegistro);
        expect(n[1].titulo, 'El sistema empieza a registrar');
        expect(n[1].fecha, DateTime(2026, 11, 24));
        expect(n[2].tipo, TipoNodo.sana);
        expect(n[2].fecha, DateTime(2026, 11, 24), reason: 'lo sano se cuenta desde que hay registros, no desde la siembra');
      });
    }

    test('la frase: «de 33 meses, 31 sin registros, 2 con afectaciones»', () {
      final siembra = hoy.subtract(const Duration(days: 1004)); // 1005 días con hoy
      final inicio = siembra.add(const Duration(days: 944));
      String iso(DateTime d) => d.toIso8601String().substring(0, 10);
      final a = afectacion(estado: 'ABIERTA', deteccion: iso(inicio), eventos: const []);
      final r = resumenDeVida([a], hoy, fechaSiembra: iso(siembra), fechaInicioRegistro: iso(inicio))!;
      expect(describirVida(r), 'Vida de la planta: de 33 meses, 31 sin registros, 2 con afectaciones. Hoy sigue afectada.');
    });

    test('sin fecha del lote, los registros empiezan con el primer evento de la planta', () {
      final a = afectacion(estado: 'ABIERTA', deteccion: '2026-12-10', eventos: const []);
      final r = resumenDeVida([a], hoy, fechaSiembra: '2026-11-01')!;
      expect(r.tramos.map((t) => (t.sinRegistros, t.dias)).toList(), [(true, 39), (false, 13)]);
      expect(r.tramos.where((t) => t.sana), isEmpty, reason: 'antes de registrar no se sabe si estaba sana');
    });

    test('una detección anterior a la fecha del lote adelanta el inicio de registros', () {
      final a = afectacion(estado: 'ABIERTA', deteccion: '2026-11-20', eventos: const []);
      final r = resumenDeVida([a], hoy, fechaSiembra: '2026-11-01', fechaInicioRegistro: '2026-11-24')!;
      expect(r.diasSinRegistros, 19);
      expect(r.tramos.where((t) => t.sinRegistros).single.fin, DateTime.utc(2026, 11, 20));
    });
  });
}
