import 'package:flutter_test/flutter_test.dart';
import 'package:sanidad_uleam/models/afectacion_enfermedad.dart';
import 'package:sanidad_uleam/models/severidad.dart';
import 'package:sanidad_uleam/utils/linea_de_vida.dart';

import 'pantallas_test.dart' show afectacionJson;

/// Ronda de acabado (26/12/2026): marcas de la barra de vida, «La más grave que tuvo» y el texto del inicio de registros.
void main() {
  final hoy = DateTime(2026, 12, 26);

  AfectacionEnfermedad afectacion(int id, String deteccion, {String estado = 'ABIERTA', List<Map<String, dynamic>> eventos = const [], String? inicial, String? severidad, String nombre = 'Perforador del fruto'}) =>
      AfectacionEnfermedad.fromJson(afectacionJson(id: id, estado: estado, eventos: eventos)
        ..['fecha_deteccion'] = deteccion
        ..['nombre'] = nombre
        ..['severidad_inicial'] = inicial
        ..['severidad'] = severidad ?? 'SEVERA');

  Map<String, dynamic> ev(int id, String tipo, String fecha, {String? resultado}) => {
        'id': id,
        'tipo_evento': tipo,
        'tarea_id': 39,
        if (tipo == 'TRATAMIENTO') 'insumo_id': 5,
        'resultado': ?resultado,
        'estado': 'REGISTRADO',
        'fecha': fecha,
      };

  /// Historial largo, como el de la F1C1: siete eventos en dos afectaciones.
  List<AfectacionEnfermedad> historialLargo() => [
        afectacion(1, '2026-11-24', estado: 'RESUELTA', nombre: 'Antracnosis', eventos: [
          ev(11, 'TRATAMIENTO', '2026-11-26'),
          ev(12, 'SEGUIMIENTO', '2026-11-27', resultado: 'MEJORO'),
          ev(13, 'SEGUIMIENTO', '2026-12-02', resultado: 'CONTROLADA'),
        ]),
        afectacion(2, '2026-12-10', estado: 'EN_SEGUIMIENTO', eventos: [ev(21, 'TRATAMIENTO', '2026-12-11')]),
      ];

  group('1 · marcas de la barra', () {
    test('un evento: una marca de detección, con su frase', () {
      final r = resumenDeVida([afectacion(4, '2026-10-14')], hoy)!;
      expect(r.marcas, hasLength(1));
      expect(r.marcas.single.tipo, TipoNodo.deteccion);
      expect(r.marcas.single.clave, 'd4');
      expect(r.marcas.single.descripcion, '14 oct 2026, detección de Perforador del fruto');
    });

    test('historial largo: siete marcas en orden, cada una con la clave de su paso en la línea de vida', () {
      final a = historialLargo();
      final r = resumenDeVida(a, hoy, fechaSiembra: '2024-03-15', fechaInicioRegistro: '2026-11-24')!;
      expect(r.marcas.map((m) => m.clave), ['d1', 'e11', 'e12', 'e13', 'r1', 'd2', 'e21']);
      expect(r.marcas.map((m) => m.que), ['detección', 'tratamiento', 'reinspección', 'reinspección', 'resolución', 'detección', 'tratamiento']);
      expect(r.marcas[4].fecha, DateTime.utc(2026, 12, 2), reason: 'la resolución, el día de la reinspección que la cerró');
      final claves = construirLineaDeVida(a, hoy, fechaSiembra: '2024-03-15', fechaInicioRegistro: '2026-11-24').map((n) => n.clave).nonNulls.toSet();
      expect(claves.containsAll(r.marcas.map((m) => m.clave)), isTrue, reason: 'cada marca lleva a un paso que existe');
    });

    test('el gris casi todo: los registros empiezan en la fecha del lote', () {
      final r = resumenDeVida(historialLargo(), hoy, fechaSiembra: '2024-03-15', fechaInicioRegistro: '2026-11-24')!;
      expect(r.inicioRegistro, DateTime.utc(2026, 11, 24));
      expect(r.registroDelLote, isTrue);
      expect(r.diasSinRegistros / r.diasTotal, greaterThan(0.9));
    });

    test('las anuladas no tienen marca', () {
      final r = resumenDeVida([afectacion(4, '2026-10-14'), afectacion(5, '2026-11-01', estado: 'ANULADA')], hoy)!;
      expect(r.marcas.map((m) => m.registroId), [4]);
    });
  });

  group('3 · la más grave que tuvo', () {
    test('F3C4: llegó a severa y ahora está moderada', () {
      final r = resumenDeVida([afectacion(4, '2026-10-14', estado: 'EN_SEGUIMIENTO', inicial: 'SEVERA', severidad: 'MODERADA')], hoy)!;
      expect(r.masGrave, Severidad.severa);
      expect(r.masGraveAhora, Severidad.moderada);
    });

    test('si sigue igual de grave, no se añade nada', () {
      final r = resumenDeVida([afectacion(4, '2026-10-14', inicial: 'SEVERA', severidad: 'SEVERA')], hoy)!;
      expect(r.masGraveAhora, isNull);
    });

    test('si ya se resolvió, tampoco: no tiene severidad actual', () {
      final r = resumenDeVida([
        afectacion(4, '2026-10-14', estado: 'RESUELTA', inicial: 'SEVERA', severidad: 'LEVE', eventos: [ev(9, 'SEGUIMIENTO', '2026-10-20', resultado: 'CONTROLADA')]),
      ], hoy)!;
      expect(r.masGraveAhora, isNull);
    });
  });

  group('4b · de dónde sale el inicio de registros', () {
    test('con la fecha del lote: «El lote empieza a registrarse»', () {
      final n = construirLineaDeVida([afectacion(1, '2026-12-10')], hoy, fechaSiembra: '2024-03-15', fechaInicioRegistro: '2026-11-24');
      expect(n[1].titulo, 'El lote empieza a registrarse');
      expect(n[1].fecha, DateTime(2026, 11, 24));
    });

    test('la planta ya tenía registros antes que el lote (F2C4, F3C4): «Primer registro de esta planta»', () {
      final n = construirLineaDeVida([afectacion(1, '2026-10-14')], hoy, fechaSiembra: '2024-03-15', fechaInicioRegistro: '2026-11-24');
      expect(n[1].titulo, 'Primer registro de esta planta');
      expect(n[1].fecha, DateTime(2026, 10, 14));
      expect(resumenDeVida([afectacion(1, '2026-10-14')], hoy, fechaSiembra: '2024-03-15', fechaInicioRegistro: '2026-11-24')!.registroDelLote, isFalse);
    });

    test('sin fecha del lote: «Primer registro de esta planta»', () {
      final n = construirLineaDeVida([afectacion(1, '2026-10-14')], hoy, fechaSiembra: '2024-03-15');
      expect(n[1].titulo, 'Primer registro de esta planta');
    });
  });
}
