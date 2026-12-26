import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sanidad_uleam/models/afectacion_enfermedad.dart';
import 'package:sanidad_uleam/utils/fecha.dart';
import 'package:sanidad_uleam/utils/linea_de_vida.dart';
import 'package:sanidad_uleam/widgets/linea_de_vida.dart';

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
    String? nombre,
    String tipo = 'PLAGA',
  }) =>
      AfectacionEnfermedad.fromJson(afectacionJson(id: id, estado: estado, eventos: eventos)
        ..['fecha_deteccion'] = deteccion
        ..['tipo'] = tipo
        ..['nombre'] = nombre ?? 'Perforador del fruto'
        ..['tratamientos'] = eventos.where((e) => e['tipo_evento'] == 'TRATAMIENTO').length);

  test('una planta sin afectaciones y sin fecha de siembra no tiene línea', () {
    expect(construirLineaDeVida(const [], hoy), isEmpty);
  });

  test('la siembra abre la historia y el tramo sano se cuenta desde que el sistema registra', () {
    // Ronda final: el tramo sano empieza en la fecha de inicio de registro del lote, no en la siembra.
    final a = afectacion(id: 1, deteccion: '2026-10-14', estado: 'ABIERTA');
    final n = construirLineaDeVida([a], hoy, fechaSiembra: '2026-09-04', fechaInicioRegistro: '2026-09-14');
    expect(n.map((x) => x.tipo).take(4), [TipoNodo.siembra, TipoNodo.inicioRegistro, TipoNodo.sana, TipoNodo.deteccion]);
    expect(n[1].titulo, 'El lote empieza a registrarse', reason: 'la fecha es la del lote');
    expect(n[1].detalle, 'antes, 10 días sin registros');
    expect(n[2].detalle, 'durante 30 días');
  });

  test('sin fecha de inicio del lote, los registros empiezan con el primer evento: no hay tramo «sano» antes', () {
    final a = afectacion(id: 1, deteccion: '2026-10-14', estado: 'ABIERTA');
    final n = construirLineaDeVida([a], hoy, fechaSiembra: '2026-09-14');
    expect(n.map((x) => x.tipo).take(3), [TipoNodo.siembra, TipoNodo.inicioRegistro, TipoNodo.deteccion]);
    expect(n[1].fecha, DateTime(2026, 10, 14));
    expect(n[1].titulo, 'Primer registro de esta planta', reason: 'la fecha es el primer evento de la planta');
    expect(n[1].detalle, 'antes, 30 días sin registros');
    expect(n.where((x) => x.tipo == TipoNodo.sana), isEmpty);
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
    expect(n[4].detalle, 'durante 1 mes 14 días'); // del 21 oct al 5 dic: desde un mes, meses y los días que sobran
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

  test('acabado: si la última se resolvió, la cronología termina en la recuperación (el último evento real)', () {
    final a = afectacion(id: 1, deteccion: '2026-11-01', estado: 'RESUELTA', eventos: [
      tratamiento('2026-11-02'),
      seguimiento('2026-11-21', 'CONTROLADA'),
    ]);
    final n = construirLineaDeVida([a], hoy);
    expect(n.last.tipo, TipoNodo.recuperada, reason: 'ya no cierra con «Sana · desde hace…», que es un estado');
    expect(n.where((x) => x.tipo == TipoNodo.enCurso), isEmpty);
  });

  group('solapamientos', () {
    // El perforador aparece el 14 oct; sin curarse, el 20 oct aparece la antracnosis. El perforador se
    // cierra el 25 oct y la antracnosis sigue abierta.
    final perforador = afectacion(id: 1, deteccion: '2026-10-14', estado: 'RESUELTA', eventos: [
      tratamiento('2026-10-16'),
      seguimiento('2026-10-25', 'CONTROLADA'),
    ]);
    final antracnosis = afectacion(id: 2, deteccion: '2026-10-20', estado: 'EN_SEGUIMIENTO', nombre: 'Antracnosis', tipo: 'ENFERMEDAD', eventos: [
      tratamiento('2026-10-22', insumo: 'Fungicida cúprico'),
    ]);

    test('los pasos de dos afectaciones a la vez se intercalan por fecha y lo abierto va al final', () {
      final n = construirLineaDeVida([antracnosis, perforador], hoy); // el orden de llegada no importa
      expect(n.map((x) => (x.tipo, x.registroId)).toList(), [
        (TipoNodo.deteccion, 1),
        (TipoNodo.tratamiento, 1),
        (TipoNodo.deteccion, 2),
        (TipoNodo.tratamiento, 2),
        (TipoNodo.reinspeccion, 1),
        (TipoNodo.recuperada, 1),
        (TipoNodo.enCurso, 2),
      ]);
      final fechas = [for (final x in n.where((x) => x.tipo != TipoNodo.enCurso)) x.fecha!];
      expect(fechas, orderedEquals([...fechas]..sort()));
    });

    test('al intercalarse, cada paso dice de qué afectación es', () {
      final n = construirLineaDeVida([perforador, antracnosis], hoy);
      expect(n.firstWhere((x) => x.tipo == TipoNodo.tratamiento && x.registroId == 2).detalle, startsWith('Antracnosis'));
      expect(n.firstWhere((x) => x.tipo == TipoNodo.enCurso).detalle, startsWith('Antracnosis'));
    });

    test('con una sola afectación los pasos no repiten su nombre', () {
      final n = construirLineaDeVida([perforador], hoy);
      expect(n.firstWhere((x) => x.tipo == TipoNodo.tratamiento).detalle, isNull);
    });

    test('no hay tramo sano entre dos afectaciones que se tocan, aunque la segunda se cierre antes', () {
      final larga = afectacion(id: 1, deteccion: '2026-10-01', estado: 'RESUELTA', eventos: [seguimiento('2026-11-30', 'CONTROLADA')]);
      final corta = afectacion(id: 2, deteccion: '2026-10-10', estado: 'RESUELTA', eventos: [seguimiento('2026-10-15', 'CONTROLADA')]);
      final n = construirLineaDeVida([larga, corta], hoy);
      final sanas = n.where((x) => x.tipo == TipoNodo.sana).toList();
      expect(sanas, isEmpty, reason: 'ni entre las dos ni al final (la cronología termina en el último evento)');
      expect(n.last.tipo, TipoNodo.recuperada);
      expect(n.last.fecha, DateTime(2026, 11, 30));
    });

    test('el filtro oculta afectaciones pero no inventa tramos sanos', () {
      // Plaga del 14 oct al 30 nov; enfermedad del 1 al 10 nov. Filtrando solo enfermedades, la planta no
      // estuvo «sin afectaciones» del 10 al 30 nov: seguía con la plaga.
      final plaga = afectacion(id: 1, deteccion: '2026-10-14', estado: 'RESUELTA', eventos: [seguimiento('2026-11-30', 'CONTROLADA')]);
      final enfermedad = afectacion(id: 2, deteccion: '2026-11-01', estado: 'RESUELTA', tipo: 'ENFERMEDAD', nombre: 'Antracnosis', eventos: [
        seguimiento('2026-11-10', 'CONTROLADA'),
      ]);
      final n = construirLineaDeVida([plaga, enfermedad], hoy,
          fechaSiembra: '2026-09-01', fechaInicioRegistro: '2026-09-01', incluir: (a) => a.registroId == 2);
      expect(n.map((x) => x.tipo).toList(), [
        TipoNodo.siembra,
        TipoNodo.inicioRegistro, // el lote registra desde la siembra: sin hueco
        TipoNodo.sana, // del 1 sep al 14 oct
        TipoNodo.deteccion,
        TipoNodo.reinspeccion,
        TipoNodo.recuperada, // y ningún «sano» del 10 al 30 nov ni después
      ]);
      expect(n[1].detalle, isNull);
      expect(n[2].detalle, 'durante 1 mes 13 días');
      expect(n.where((x) => x.registroId == 1), isEmpty);
    });
  });

  group('cierre', () {
    test('una falsa alarma después de un tratamiento sigue siendo falsa alarma; una controlada, recuperada', () {
      final falsa = afectacion(id: 1, deteccion: '2026-12-01', estado: 'RESUELTA', eventos: [
        seguimiento('2026-12-03', 'SIN_CAMBIOS'),
        seguimiento('2026-12-05', 'DESCARTADA'),
      ]);
      expect(construirLineaDeVida([falsa], hoy).firstWhere((x) => x.tipo == TipoNodo.recuperada).titulo, 'Descartada: no era Perforador del fruto');
      final controlada = afectacion(id: 1, deteccion: '2026-12-01', estado: 'RESUELTA', eventos: [
        tratamiento('2026-12-02'),
        seguimiento('2026-12-09', 'CONTROLADA'),
      ]);
      final r = construirLineaDeVida([controlada], hoy).firstWhere((x) => x.tipo == TipoNodo.recuperada);
      expect(r.titulo, 'Recuperada de Perforador del fruto');
      expect(r.fecha, DateTime(2026, 12, 9));
      expect(r.detalle, 'duró 8 días');
    });

    test('una resuelta sin la reinspección que la cerró no se muestra como abierta', () {
      final a = afectacion(id: 1, deteccion: '2026-12-01', estado: 'RESUELTA');
      final n = construirLineaDeVida([a], hoy);
      expect(n.where((x) => x.tipo == TipoNodo.enCurso), isEmpty);
      expect(n.where((x) => x.tipo == TipoNodo.recuperada).single.fecha, DateTime(2026, 12, 1));
    });

    test('un evento anulado no entra en la historia', () {
      final a = afectacion(id: 1, deteccion: '2026-12-01', estado: 'EN_SEGUIMIENTO', eventos: [
        tratamiento('2026-12-02'),
        {...seguimiento('2026-12-04', 'CONTROLADA'), 'estado': 'ANULADO'},
      ]);
      final n = construirLineaDeVida([a], hoy);
      expect(n.map((x) => x.tipo).toList(), [TipoNodo.deteccion, TipoNodo.tratamiento, TipoNodo.enCurso]);
    });

    test('una anulada junto a otras válidas tampoco abre ni corta tramos', () {
      final anulada = afectacion(id: 9, deteccion: '2026-11-15', estado: 'ANULADA');
      final valida = afectacion(id: 1, deteccion: '2026-11-01', estado: 'RESUELTA', eventos: [seguimiento('2026-11-05', 'CONTROLADA')]);
      final n = construirLineaDeVida([anulada, valida], hoy);
      expect(n.where((x) => x.registroId == 9), isEmpty);
      expect(n.last.tipo, TipoNodo.recuperada);
      expect(n.last.fecha, DateTime(2026, 11, 5));
    });
  });

  test('sin fecha en un evento ni severidad, el paso se arma igual y queda junto al anterior', () {
    final a = AfectacionEnfermedad.fromJson(afectacionJson(id: 1, estado: 'EN_SEGUIMIENTO', eventos: [
      {'id': 8, 'tipo_evento': 'TRATAMIENTO', 'tarea_id': 56, 'estado': 'REGISTRADO'},
      {'id': 9, 'tipo_evento': 'SEGUIMIENTO', 'tarea_id': 39, 'resultado': 'MEJORO', 'estado': 'REGISTRADO'},
    ])
      ..remove('severidad')
      ..['fecha_deteccion'] = '2026-12-01'
      ..['tratamientos'] = 1);
    final n = construirLineaDeVida([a], hoy);
    expect(n.map((x) => x.tipo).toList(), [TipoNodo.deteccion, TipoNodo.tratamiento, TipoNodo.reinspeccion, TipoNodo.enCurso]);
    expect(n[1].fecha, isNull);
    expect(n[0].severidad, isNull);
    expect(n[1].titulo, 'Tratada con un producto sin registrar');
  });

  group('duracionEntre', () {
    test('cuenta días de calendario, sin importar la hora', () {
      expect(duracionEntre(DateTime(2026, 10, 14, 20), DateTime(2026, 10, 21, 8)), '7 días');
      expect(duracionEntre(DateTime(2026, 10, 14, 8), DateTime(2026, 10, 14, 20)), 'el mismo día');
      expect(duracionEntre(DateTime(2026, 10, 14), DateTime(2026, 10, 15)), '1 día');
    });

    test('hasta 30 días se dice en días; desde ahí, en meses y los días que sobran', () {
      expect(duracionEntre(DateTime(2026, 3, 31), DateTime(2026, 4, 30)), '30 días');
      expect(duracionEntre(DateTime(2026, 1, 31), DateTime(2026, 3, 3)), '1 mes 3 días');
      expect(duracionEntre(DateTime(2026, 1, 15), DateTime(2026, 2, 15)), '1 mes');
      expect(duracionEntre(DateTime(2026, 1, 15), DateTime(2026, 4, 16)), '3 meses 1 día');
    });

    test('desde un año, años y meses', () {
      expect(duracionEntre(DateTime(2025, 1, 15), DateTime(2026, 1, 15)), '1 año');
      expect(duracionEntre(DateTime(2024, 10, 1), DateTime(2026, 12, 21)), '2 años 2 meses');
    });
  });

  testWidgets('se dibuja con tramos sanos intermedios, sin fechas ni severidad, en un teléfono pequeño', (t) async {
    t.view.physicalSize = const Size(360, 740);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final primera = afectacion(id: 1, deteccion: '2026-10-14', estado: 'RESUELTA', eventos: [
      tratamiento('2026-10-16'),
      seguimiento('2026-10-21', 'CONTROLADA'),
    ]);
    final segunda = afectacion(id: 2, deteccion: '2026-12-05', estado: 'ABIERTA');
    final nodos = [
      ...construirLineaDeVida([primera, segunda], hoy, fechaSiembra: '2026-09-01', fechaInicioRegistro: '2026-09-01'),
      const NodoVida(tipo: TipoNodo.sana, titulo: 'Sin fecha'),
    ];
    int? tocada;
    await t.pumpWidget(MaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: LineaDeVida(nodos: nodos, onTocarAfectacion: (id) => tocada = id))),
    ));
    expect(t.takeException(), isNull);
    expect(find.text('Sembrada'), findsOneWidget);
    expect(find.text('El lote empieza a registrarse'), findsOneWidget);
    expect(find.text('Sin afectaciones'), findsNWidgets(2));
    expect(find.text('Sin fecha'), findsOneWidget);
    await t.tap(find.text('Recuperada de Perforador del fruto'));
    expect(tocada, 1);
  });
}
