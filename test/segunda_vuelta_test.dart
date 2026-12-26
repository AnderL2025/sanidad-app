import 'package:flutter_test/flutter_test.dart';
import 'package:sanidad_uleam/models/afectacion_enfermedad.dart';
import 'package:sanidad_uleam/models/estado_sanidad.dart';
import 'package:sanidad_uleam/models/plazos_reinspeccion.dart';
import 'package:sanidad_uleam/models/registro_pendiente.dart';
import 'package:sanidad_uleam/models/severidad.dart';
import 'package:sanidad_uleam/models/tarea.dart';
import 'package:sanidad_uleam/utils/conteo_labor.dart';
import 'package:sanidad_uleam/utils/linea_de_vida.dart';
import 'package:sanidad_uleam/utils/orden_eventos.dart';
import 'package:sanidad_uleam/utils/pendientes.dart';
import 'package:sanidad_uleam/utils/validar_eventos.dart';

import 'pantallas_test.dart' show afectacionJson, afectacionTratada;

/// Segunda vuelta: errores vistos probando en el teléfono el 22/12/2026.
void main() {
  final hoy = DateTime(2026, 12, 22);

  Map<String, dynamic> tratamiento(String fecha, {String insumo = 'Fundas para embolsado', int tarea = 56}) =>
      {'id': 8, 'tipo_evento': 'TRATAMIENTO', 'tarea_id': tarea, 'insumo': insumo, 'insumo_id': 5, 'estado': 'REGISTRADO', 'fecha': fecha};

  Map<String, dynamic> seguimiento(String fecha, String resultado, {String? severidad}) => {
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
    required String deteccion,
    String estado = 'EN_SEGUIMIENTO',
    List<Map<String, dynamic>> eventos = const [],
    String nombre = 'Mancha blanca de la hoja',
    String? severidad = 'MODERADA',
  }) =>
      AfectacionEnfermedad.fromJson(afectacionJson(id: id, planta: planta, estado: estado, eventos: eventos)
        ..['fecha_deteccion'] = deteccion
        ..['nombre'] = nombre
        ..['severidad'] = severidad
        ..['tratamientos'] = eventos.where((e) => e['tipo_evento'] == 'TRATAMIENTO').length);

  group('1 · orden de los eventos', () {
    test('el servidor manda la reinspección antes que el tratamiento del mismo día: se ordena tratamiento primero', () {
      final a = afectacion(deteccion: '2026-12-07', eventos: [seguimiento('2026-12-07', 'MEJORO'), tratamiento('2026-12-07')]);
      expect(eventosEnOrden(a).map((e) => e.tipoEvento), ['TRATAMIENTO', 'SEGUIMIENTO']);
      final n = construirLineaDeVida([a], hoy);
      expect(n.map((x) => x.tipo).toList(), [TipoNodo.deteccion, TipoNodo.tratamiento, TipoNodo.reinspeccion, TipoNodo.enCurso]);
      expect(n[1].titulo, 'Tratada con Fundas para embolsado');
      expect(n[2].titulo, 'Revisada: el tratamiento funcionó', reason: 'evalúa un tratamiento que ya ocurrió');
    });

    test('por fecha ascendente aunque lleguen desordenados', () {
      final a = afectacion(deteccion: '2026-11-01', eventos: [
        seguimiento('2026-11-20', 'SIN_CAMBIOS'),
        tratamiento('2026-11-02'),
        seguimiento('2026-11-10', 'MEJORO'),
      ]);
      expect(eventosEnOrden(a).map((e) => e.fecha), ['2026-11-02', '2026-11-10', '2026-11-20']);
    });

    test('a igualdad de todo se conserva el orden de llegada, y los anulados no entran', () {
      final a = afectacion(deteccion: '2026-11-01', eventos: [
        {...seguimiento('2026-11-10', 'MEJORO'), 'id': 1},
        {...seguimiento('2026-11-10', 'SIN_CAMBIOS'), 'id': 2},
        {...tratamiento('2026-11-05'), 'estado': 'ANULADO'},
      ]);
      expect(eventosEnOrden(a).map((e) => e.id), [1, 2]);
    });

    test('Pendientes también usa el orden: el tratamiento del mismo día no se toma por anterior a la reinspección', () {
      // En el orden del servidor parecía que faltaba reinspeccionar tras el tratamiento.
      final a = afectacion(deteccion: '2026-12-07', eventos: [seguimiento('2026-12-07', 'MEJORO'), tratamiento('2026-12-07')]);
      const plazos = PlazosReinspeccion({'MODERADA': 7});
      expect(construirPendientes([a], const [], DateTime(2026, 12, 10), plazos: plazos), isEmpty, reason: 'la siguiente toca el 14 dic');
    });
  });

  group('2 · fecha de reinspección nunca anterior al último evento', () {
    TareaSanidad inspeccionDel(String fecha) =>
        TareaSanidad.fromJson({'id': 39, 'lote_id': 1, 'tipo': 'Inspeccion Fitosanitaria', 'fecha_fin': fecha, 'plantas': []});

    // Ronda final: la fecha es el último evento más el plazo de la severidad actual (tabla reinspeccion_dias) y la
    // planificada solo manda si cae después. Antes salía «Atrasada … desde el 7 dic», el mismo día del tratamiento.
    const tabla = PlazosReinspeccion({'SEVERA': 3, 'MODERADA': 7, 'LEVE': 15});

    test('caso del teléfono: severa, detectada y tratada el 7 dic, labor planificada el 5 dic', () {
      final a = afectacion(deteccion: '2026-12-07', severidad: 'SEVERA', eventos: [tratamiento('2026-12-07')]);
      final p = construirPendientes([a], [inspeccionDel('2026-12-05')], hoy, plazos: tabla).single;
      expect(p.fecha, DateTime(2026, 12, 10), reason: '7 dic + 3 días de SEVERA');
      expect(cuandoToca(p, hoy), 'Atrasada 12 días · desde el 10 dic 2026');
      expect(p.fechaSugerida, isTrue, reason: 'la planificada no era posterior: manda la cuenta por severidad');
    });

    test('la planificada el mismo día del último evento no gana: nunca el mismo día del tratamiento', () {
      final a = afectacion(deteccion: '2026-12-01', severidad: 'SEVERA', eventos: [tratamiento('2026-12-07')]);
      expect(construirPendientes([a], [inspeccionDel('2026-12-07')], hoy, plazos: tabla).single.fecha, DateTime(2026, 12, 10));
    });

    test('inverso: si la planificada es posterior a la sugerida, manda la planificada', () {
      final a = afectacion(deteccion: '2026-12-07', severidad: 'SEVERA', eventos: [tratamiento('2026-12-07')]);
      final p = construirPendientes([a], [inspeccionDel('2026-12-28')], hoy, plazos: tabla).single;
      expect(p.fecha, DateTime(2026, 12, 28));
      expect(p.fechaSugerida, isFalse);
      expect(cuandoToca(p, hoy), 'Planificada para el 28 dic 2026');
    });

    test('una planificada entre el último evento y la sugerida no adelanta la reinspección', () {
      final a = afectacion(deteccion: '2026-12-07', severidad: 'MODERADA', eventos: [tratamiento('2026-12-07')]);
      final p = construirPendientes([a], [inspeccionDel('2026-12-10')], hoy, plazos: tabla).single;
      expect(p.fecha, DateTime(2026, 12, 14), reason: '7 dic + 7 días de MODERADA');
    });

    test('ninguna fecha mostrada es igual ni anterior al último evento, sea cual sea la planificada', () {
      for (final plan in ['2026-11-01', '2026-12-06', '2026-12-07', '2026-12-08', '2026-12-30']) {
        final a = afectacion(deteccion: '2026-12-02', severidad: 'SEVERA', eventos: [tratamiento('2026-12-07')]);
        final r = construirPendientes([a], [inspeccionDel(plan)], hoy, plazos: tabla);
        for (final p in r) {
          expect(p.fecha!.isAfter(DateTime(2026, 12, 7)), isTrue, reason: 'planificada $plan');
        }
      }
    });
  });

  group('3 · validar al guardar', () {
    final porTratar = AfectacionEnfermedad.fromJson(afectacionJson());
    final tratada = AfectacionEnfermedad.fromJson(afectacionTratada());

    test('sin tratamiento, solo falsa alarma', () {
      for (final r in ResultadoSeguimiento.values) {
        expect(bloqueoSeguimiento(porTratar, r) == null, r == ResultadoSeguimiento.descartada, reason: r.clave);
      }
      for (final r in ResultadoSeguimiento.values) {
        expect(bloqueoSeguimiento(tratada, r), isNull, reason: r.clave);
      }
    });

    test('el tratamiento solo en una labor de tratamiento que cubra la planta', () {
      final deLaPlanta = TareaSanidad.fromJson({
        'id': 56, 'lote_id': 1, 'tipo': 'Tratamiento Fitosanitario',
        'plantas': [{'id': 16, 'codigo_planta': 'T001-L1-F03C04'}],
      });
      final deOtraPlanta = TareaSanidad.fromJson({
        'id': 57, 'lote_id': 1, 'tipo': 'Tratamiento Fitosanitario',
        'plantas': [{'id': 9, 'codigo_planta': 'T001-L1-F01C01'}],
      });
      final inspeccion = TareaSanidad.fromJson({'id': 39, 'lote_id': 1, 'tipo': 'Inspeccion Fitosanitaria', 'plantas': []});
      expect(bloqueoTratamiento(deLaPlanta, porTratar), isNull);
      expect(bloqueoTratamiento(deOtraPlanta, porTratar), contains('no incluye'));
      expect(bloqueoTratamiento(inspeccion, porTratar), isNotNull);
      expect(laborDeTratamientoPara([inspeccion, deOtraPlanta, deLaPlanta], porTratar)?.id, 56);
      expect(laborDeTratamientoPara([inspeccion, deOtraPlanta], porTratar), isNull);
    });
  });

  group('5 · lo que hay dentro de una labor', () {
    final inspeccion = TareaSanidad.fromJson({'id': 39, 'lote_id': 1, 'tipo': 'Inspeccion Fitosanitaria', 'plantas': []});
    final tratamientoDe16 = TareaSanidad.fromJson({
      'id': 56, 'lote_id': 1, 'tipo': 'Tratamiento Fitosanitario',
      'plantas': [{'id': 16, 'codigo_planta': 'T001-L1-F03C04'}],
    });
    RegistroPendiente enCola(OperacionCola op, int afectacionId, {int tarea = 39, String estado = EstadoCola.pendiente}) => RegistroPendiente(
          localId: 'x$afectacionId',
          usuarioId: 12,
          loteId: 1,
          plantaId: 16,
          enfermedadId: 'X',
          enfermedadNombre: 'X',
          codigoLote: 'T001-L1',
          codigoPlanta: 'T001-L1-F03C04',
          fechaDeteccion: '2026-12-20T17:00:00.000Z',
          observacion: '',
          creadoEn: '2026-12-20',
          operacion: op,
          tareaId: tarea,
          estado: estado,
          carga: {'afectacion_id': afectacionId},
        );

    final tratadas = [AfectacionEnfermedad.fromJson(afectacionTratada()), AfectacionEnfermedad.fromJson(afectacionTratada(id: 5)..['planta_id'] = 17)];
    final sinTratar = AfectacionEnfermedad.fromJson(afectacionJson(id: 7, planta: 9));

    test('inspección: por reinspeccionar las tratadas y por tratar las que no tienen tratamiento', () {
      final c = pendientesDeLabor(inspeccion, [...tratadas, sinTratar], const []);
      expect((c.porReinspeccionar, c.porTratar), (2, 1));
    });

    test('lo guardado en el teléfono para esa labor cuenta como hecho; lo rechazado o de otra labor, no', () {
      expect(pendientesDeLabor(inspeccion, tratadas, [enCola(OperacionCola.seguimiento, 4)]).porReinspeccionar, 1);
      expect(pendientesDeLabor(inspeccion, tratadas, [enCola(OperacionCola.seguimiento, 4, estado: EstadoCola.error)]).porReinspeccionar, 2);
      expect(pendientesDeLabor(inspeccion, tratadas, [enCola(OperacionCola.seguimiento, 4, tarea: 70)]).porReinspeccionar, 2);
    });

    test('una reinspección enviada en esta labor ya no cuenta', () {
      final revisada = AfectacionEnfermedad.fromJson(afectacionJson(estado: 'EN_SEGUIMIENTO', eventos: [
        tratamiento('2026-12-01'),
        seguimiento('2026-12-10', 'MEJORO'),
      ])..['tratamientos'] = 1);
      expect(pendientesDeLabor(inspeccion, [revisada], const []).porReinspeccionar, 0);
    });

    test('tratamiento: solo sus plantas sin tratar; no reinspecciona', () {
      final deLa16 = AfectacionEnfermedad.fromJson(afectacionJson());
      final c = pendientesDeLabor(tratamientoDe16, [deLa16, sinTratar, ...tratadas], const []);
      expect((c.porReinspeccionar, c.porTratar), (0, 1));
      expect(pendientesDeLabor(tratamientoDe16, [deLa16], [enCola(OperacionCola.tratamiento, 4, tarea: 56)]).porTratar, 0);
    });
  });

  group('6 · barra de vida', () {
    test('verde hasta la detección, por tratar hasta el tratamiento, en seguimiento hasta el cierre y verde otra vez', () {
      final a = afectacion(deteccion: '2026-10-10', estado: 'RESUELTA', eventos: [
        tratamiento('2026-10-15'),
        seguimiento('2026-10-25', 'CONTROLADA'),
      ]);
      final r = resumenDeVida([a], hoy, fechaSiembra: '2026-10-01', fechaInicioRegistro: '2026-10-01')!;
      expect(r.tramos.map((t) => (t.estado, t.dias)).toList(), [
        (EstadoSanidad.sana, 9),
        (EstadoSanidad.porTratar, 5),
        (EstadoSanidad.enSeguimiento, 10),
        (EstadoSanidad.sana, 59), // del 25 oct a hoy, 22 dic, incluido
      ]);
      expect(r.tramos[1].registroId, 4);
      expect(r.tramos.first.registroId, isNull);
      expect(r.diasTotal, 83);
      expect(r.diasSana, 58);
      expect(r.desdeSiembra, isTrue);
      expect(r.detecciones.single.fecha, DateTime.utc(2026, 10, 10));
    });

    test('cuando se solapan manda el peor estado y no hay tramo sano en medio', () {
      final tratada = afectacion(id: 1, deteccion: '2026-11-01', eventos: [tratamiento('2026-11-03')]);
      final nueva = afectacion(id: 2, deteccion: '2026-11-10', estado: 'ABIERTA', nombre: 'Perforador', severidad: 'SEVERA');
      final r = resumenDeVida([tratada, nueva], hoy, fechaSiembra: '2026-10-01', fechaInicioRegistro: '2026-10-01')!;
      expect(r.tramos.map((t) => t.estado).toList(), [
        EstadoSanidad.sana,
        EstadoSanidad.porTratar,
        EstadoSanidad.enSeguimiento,
        EstadoSanidad.porTratar, // el perforador sin tratar pesa más que la mancha en seguimiento
      ]);
      expect(r.diasSana, isNull, reason: 'hoy sigue afectada');
      expect(r.masGrave, Severidad.severa);
      expect(r.masGraveNombre, 'Perforador');
      expect(r.afectaciones, 2);
      expect(r.tramos.last.registroId, 1, reason: 'el tramo lleva a la primera afectación detectada en él');
    });

    test('las anuladas no pintan nada; sin siembra empieza en la primera detección', () {
      final anulada = afectacion(id: 9, deteccion: '2026-12-01', estado: 'ANULADA', severidad: 'SEVERA');
      final valida = afectacion(id: 1, deteccion: '2026-12-10', estado: 'ABIERTA', severidad: 'LEVE');
      final r = resumenDeVida([anulada, valida], hoy)!;
      expect(r.inicio, DateTime.utc(2026, 12, 10));
      expect(r.desdeSiembra, isFalse);
      expect(r.afectaciones, 1);
      expect(r.masGrave, Severidad.leve);
      expect(r.tramos.map((t) => t.estado), [EstadoSanidad.porTratar]);
    });

    test('una falsa alarma del mismo día se ve al menos ese día', () {
      final a = afectacion(deteccion: '2026-12-10', estado: 'RESUELTA', eventos: [seguimiento('2026-12-10', 'DESCARTADA')]);
      final r = resumenDeVida([a], hoy, fechaSiembra: '2026-12-01')!;
      expect(r.tramos.where((t) => t.afectado).single.dias, 1);
    });

    test('sin siembra ni detecciones no hay barra; con siembra y nada más, siempre sana', () {
      expect(resumenDeVida(const [], hoy), isNull);
      final r = resumenDeVida(const [], hoy, fechaSiembra: '2024-12-22')!;
      expect(r.tramos.single.estado, EstadoSanidad.sana);
      expect(describirVida(r), 'Vida de la planta: de 24 meses, siempre sana. Hoy está sana.');
    });

    test('la barra en una frase: de 24 meses, 20 sana, 4 con afectaciones', () {
      // Sembrada hace 24 meses; 4 meses afectada (≈122 días) que terminaron hace poco.
      final a = afectacion(deteccion: '2026-08-01', estado: 'RESUELTA', eventos: [
        tratamiento('2026-08-02'),
        seguimiento('2026-12-01', 'CONTROLADA'),
      ]);
      final r = resumenDeVida([a], hoy, fechaSiembra: '2024-12-22', fechaInicioRegistro: '2024-12-22')!;
      expect(describirVida(r), 'Vida de la planta: de 24 meses, 20 sana, 4 con afectaciones. Hoy está sana.');
    });

    test('vidas cortas se cuentan en días', () {
      final a = afectacion(deteccion: '2026-12-10', estado: 'ABIERTA');
      final r = resumenDeVida([a], hoy, fechaSiembra: '2026-12-01', fechaInicioRegistro: '2026-12-01')!;
      expect(describirVida(r), 'Vida de la planta: de 22 días, 9 sana, 13 con afectaciones. Hoy sigue afectada.');
    });
  });
}
