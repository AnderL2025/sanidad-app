import 'package:flutter_test/flutter_test.dart';
import 'package:sanidad_uleam/models/afectacion_enfermedad.dart';
import 'package:sanidad_uleam/models/registro_pendiente.dart';
import 'package:sanidad_uleam/models/tarea.dart';
import 'package:sanidad_uleam/utils/pendientes.dart';

import 'pantallas_test.dart' show afectacionJson, afectacionTratada;

/// DEF-29: Pendientes no miraba la cola del teléfono y la pantalla de la labor sí. Sin conexión, una
/// reinspección ya registrada seguía apareciendo como pendiente. MEJ-05: cómo se dice cuándo toca.
void main() {
  final hoy = DateTime(2026, 12, 21);

  RegistroPendiente enCola(OperacionCola op, {int? afectacionId, String? dependeDe, String estado = EstadoCola.pendiente}) => RegistroPendiente(
        localId: 'x-${op.clave}',
        usuarioId: 12,
        loteId: 1,
        plantaId: 16,
        enfermedadId: 'PERFORADOR',
        enfermedadNombre: 'Perforador del fruto',
        codigoLote: 'T001-L1',
        codigoPlanta: 'T001-L1-F03C04',
        fechaDeteccion: '2026-12-20T17:00:00.000Z',
        observacion: '',
        creadoEn: '2026-12-20T12:00:00.000',
        operacion: op,
        estado: estado,
        dependeDe: dependeDe,
        carga: {'afectacion_id': ?afectacionId},
      );

  final tratada = AfectacionEnfermedad.fromJson(afectacionTratada());
  final porTratar = AfectacionEnfermedad.fromJson(afectacionJson());

  group('DEF-29: la cola del teléfono', () {
    test('una reinspección guardada sin enviar no se vuelve a pedir', () {
      expect(construirPendientes([tratada], const [], hoy), hasLength(1));
      expect(construirPendientes([tratada], const [], hoy, enCola: [enCola(OperacionCola.seguimiento, afectacionId: 4)]), isEmpty);
    });

    test('una que el servidor rechazó sí se vuelve a pedir', () {
      final r = construirPendientes([tratada], const [], hoy, enCola: [enCola(OperacionCola.seguimiento, afectacionId: 4, estado: EstadoCola.error)]);
      expect(r.single.tipo, TipoPendiente.reinspeccion);
    });

    test('solo descuenta la de su afectación', () {
      final r = construirPendientes([tratada], const [], hoy, enCola: [enCola(OperacionCola.seguimiento, afectacionId: 99)]);
      expect(r, hasLength(1));
    });

    test('un tratamiento guardado sin enviar saca la afectación de «por tratar»', () {
      expect(construirPendientes([porTratar], const [], hoy).single.tipo, TipoPendiente.porTratar);
      expect(construirPendientes([porTratar], const [], hoy, enCola: [enCola(OperacionCola.tratamiento, afectacionId: 4)]), isEmpty);
      expect(construirPendientes([porTratar], const [], hoy, enCola: [enCola(OperacionCola.tratamiento, afectacionId: 4, estado: EstadoCola.error)]), hasLength(1));
    });

    test('otras operaciones de la cola (gasto, finalizar) no cuentan como reinspección', () {
      final r = construirPendientes([tratada], const [], hoy, enCola: [enCola(OperacionCola.gastoInsumo, afectacionId: 4), enCola(OperacionCola.finalizarTarea, afectacionId: 4)]);
      expect(r, hasLength(1));
    });

    test('una detección que aún no llegó al servidor se empareja por su id local', () {
      final local = AfectacionEnfermedad(
        registroId: 0,
        loteId: 1,
        plantaId: 16,
        codigoPlanta: 'T001-L1-F03C04',
        enfermedadId: 'PERFORADOR',
        enfermedad: 'Perforador del fruto',
        fechaDeteccion: '2026-12-20',
        observacion: '',
        estadoRegistro: 'REGISTRADO',
        idLocal: 'det-1',
      );
      expect(construirPendientes([local], const [], hoy), hasLength(1));
      expect(construirPendientes([local], const [], hoy, enCola: [enCola(OperacionCola.seguimiento, dependeDe: 'det-1')]), isEmpty);
      expect(construirPendientes([local], const [], hoy, enCola: [enCola(OperacionCola.seguimiento, dependeDe: 'otra')]), hasLength(1));
    });
  });

  group('MEJ-05: cuándo toca', () {
    final a = tratada;
    ItemPendiente item(DateTime fecha, {bool sugerida = false}) =>
        ItemPendiente(tipo: TipoPendiente.reinspeccion, afectacion: a, fecha: fecha, fechaSugerida: sugerida);

    test('atrasada, en días de calendario aunque la fecha traiga hora', () {
      expect(cuandoToca(item(DateTime(2026, 12, 20, 15)), hoy), 'Atrasada 1 día · desde el 20 dic 2026');
      expect(cuandoToca(item(DateTime(2026, 12, 11)), hoy), 'Atrasada 10 días · desde el 11 dic 2026');
      expect(diasDeAtraso(item(DateTime(2026, 12, 20, 15)), hoy), 1);
    });

    test('toca hoy, también si la fecha trae hora', () {
      expect(cuandoToca(item(DateTime(2026, 12, 21)), hoy), 'Toca hoy');
      expect(cuandoToca(item(DateTime(2026, 12, 21, 23)), hoy), 'Toca hoy');
      expect(diasDeAtraso(item(DateTime(2026, 12, 21, 23)), hoy), 0);
    });

    test('distingue la fecha planificada de la sugerida por la app', () {
      expect(cuandoToca(item(DateTime(2026, 12, 28)), hoy), 'Planificada para el 28 dic 2026');
      expect(cuandoToca(item(DateTime(2026, 12, 28), sugerida: true), hoy), 'Sugerida por la app para el 28 dic 2026');
    });

    test('ningún texto habla de otro sistema', () {
      for (final f in [DateTime(2026, 12, 1), DateTime(2026, 12, 21), DateTime(2026, 12, 30)]) {
        for (final s in [true, false]) {
          expect(cuandoToca(item(f, sugerida: s), hoy), isNot(matches(RegExp('ERP|módulo', caseSensitive: false))));
        }
      }
    });

    test('la planificada por la labor llega como no sugerida', () {
      final labor = TareaSanidad.fromJson({'id': 39, 'lote_id': 1, 'tipo': 'Inspeccion Fitosanitaria', 'fecha_fin': '2026-12-28', 'plantas': []});
      final conTratamientoReciente = AfectacionEnfermedad.fromJson(afectacionJson(estado: 'EN_SEGUIMIENTO', eventos: [
        {'id': 8, 'tipo_evento': 'TRATAMIENTO', 'tarea_id': 56, 'insumo_id': 5, 'estado': 'REGISTRADO', 'fecha': '2026-12-20'},
      ])..['tratamientos'] = 1);
      final p = construirPendientes([conTratamientoReciente], [labor], hoy).single;
      expect(cuandoToca(p, hoy), 'Planificada para el 28 dic 2026');
    });
  });
}
