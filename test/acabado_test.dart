import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sanidad_uleam/models/afectacion_enfermedad.dart';
import 'package:sanidad_uleam/models/severidad.dart';
import 'package:sanidad_uleam/screens/chatbot_screen.dart' show chipSugerencia;
import 'package:sanidad_uleam/utils/fecha.dart';
import 'package:sanidad_uleam/utils/linea_de_vida.dart';
import 'package:sanidad_uleam/utils/severidad_hoy.dart';
import 'package:sanidad_uleam/widgets/linea_de_vida.dart';
import 'package:sanidad_uleam/widgets/tarjeta_registro.dart';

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

  group('Acabado 2 · 1: la cronología solo lleva eventos; lo abierto va aparte', () {
    // Como la F1C1: tres afectaciones abiertas, con su último evento el 4, el 7 y el 26 dic.
    AfectacionEnfermedad conUltimo(AfectacionEnfermedad a, String ultimo) => AfectacionEnfermedad.fromJson(a.toJson()..['fecha_ultimo_evento'] = ultimo);
    List<AfectacionEnfermedad> f1c1() => [
          conUltimo(afectacion(1, '2026-12-04', estado: 'ABIERTA', nombre: 'Antracnosis'), '2026-12-04'),
          conUltimo(afectacion(2, '2026-12-07', estado: 'EN_SEGUIMIENTO', eventos: [ev(21, 'TRATAMIENTO', '2026-12-07')]), '2026-12-07'),
          conUltimo(
            afectacion(3, '2026-12-01', estado: 'EN_SEGUIMIENTO', nombre: 'Alternariosis', eventos: [
              ev(31, 'TRATAMIENTO', '2026-12-02'),
              ev(32, 'SEGUIMIENTO', '2026-12-26', resultado: 'MEJORO'),
            ]),
            '2026-12-26',
          ),
        ];

    test('los «Sigue…» salen en orden, lo más atrasado primero, y dicen de qué afectación son', () {
      final n = construirLineaDeVida(f1c1(), hoy);
      final abiertos = pendientesDeHoy(n);
      expect(abiertos.map((x) => x.tipo).toSet(), {TipoNodo.enCurso});
      expect(abiertos.map((x) => x.fecha), [DateTime(2026, 12, 4), DateTime(2026, 12, 7), DateTime(2026, 12, 26)]);
      expect(abiertos.first.detalle, startsWith('Antracnosis · '));
      expect(abiertos.last.detalle, 'Alternariosis · desde hoy');
    });

    testWidgets('la cronología termina en el último evento y el bloque «Qué queda pendiente hoy» va aparte, sin la línea', (t) async {
      final s = t.ensureSemantics();
      final n = construirLineaDeVida(f1c1(), hoy);
      int? tocada;
      await t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: LineaDeVida(nodos: n, onTocarAfectacion: (id) => tocada = id)))));
      expect(t.takeException(), isNull);
      final cabecera = find.text('Qué queda pendiente hoy');
      expect(cabecera, findsOneWidget);
      expect(t.getSemantics(cabecera), matchesSemantics(label: 'Qué queda pendiente hoy', isHeader: true));
      expect(find.bySemanticsLabel(RegExp(r'^Cronología: \d+ pasos')), findsOneWidget);
      // El último evento real (la reinspección del 26 dic) queda por encima de todo el bloque.
      final ultimoEvento = find.textContaining('Revisada');
      for (final x in ['Sigue por tratar', 'Sigue en seguimiento']) {
        for (final e in find.text(x).evaluate()) {
          expect(t.getTopLeft(find.byWidget(e.widget)).dy, greaterThan(t.getTopLeft(cabecera).dy));
        }
      }
      expect(t.getTopLeft(ultimoEvento).dy, lessThan(t.getTopLeft(cabecera).dy));
      expect(find.text('Sigue en seguimiento'), findsNWidgets(2));
      // Cada fila sigue siendo tocable, mide 48 dp como mínimo y lleva a su afectación.
      final fila = find.bySemanticsLabel(RegExp(r'^Sigue por tratar\.'));
      expect(t.getSize(fila).height, greaterThanOrEqualTo(48));
      await t.tap(find.text('Sigue por tratar'));
      expect(tocada, 1);
      s.dispose();
    });

    testWidgets('si no queda nada abierto, el bloque no aparece', (t) async {
      final n = construirLineaDeVida([
        afectacion(1, '2026-11-01', estado: 'RESUELTA', eventos: [ev(9, 'SEGUIMIENTO', '2026-11-20', resultado: 'CONTROLADA')]),
      ], hoy);
      await t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: LineaDeVida(nodos: n)))));
      expect(find.text('Qué queda pendiente hoy'), findsNothing);
      expect(find.textContaining('Recuperada de'), findsOneWidget);
    });
  });

  group('Acabado 2 · 2: «desde hoy» y los casos cortos', () {
    test('desdeHace', () {
      expect(desdeHace(DateTime(2026, 12, 26, 8), DateTime(2026, 12, 26, 20)), 'desde hoy');
      expect(desdeHace(DateTime(2026, 12, 25), DateTime(2026, 12, 26)), 'desde ayer');
      expect(desdeHace(DateTime(2026, 12, 23), DateTime(2026, 12, 26)), 'desde hace 3 días');
      expect(desdeHace(DateTime(2026, 10, 26), DateTime(2026, 12, 26)), 'desde hace 2 meses');
    });

    test('una afectación abierta hoy dice «desde hoy», no «desde hace el mismo día»', () {
      final n = construirLineaDeVida([afectacion(1, '2026-12-26')], hoy);
      expect(n.last.detalle, 'Perforador del fruto · desde hoy');
      expect(n.map((x) => x.detalle).whereType<String>().any((d) => d.contains('el mismo día')), isFalse);
    });

    test('resuelta el mismo día: «se resolvió el mismo día»', () {
      final n = construirLineaDeVida([
        afectacion(1, '2026-12-20', estado: 'RESUELTA', eventos: [ev(9, 'SEGUIMIENTO', '2026-12-20', resultado: 'DESCARTADA')]),
        afectacion(2, '2026-12-21', estado: 'RESUELTA', eventos: [ev(10, 'SEGUIMIENTO', '2026-12-21', resultado: 'CONTROLADA')]),
      ], hoy);
      expect(n.where((x) => x.tipo == TipoNodo.recuperada).last.detalle, 'se resolvió el mismo día');
    });
  });

  group('Acabado 2 · 3: la severidad junto a la detección es la de ese día', () {
    final anio = DateTime.now().year; // «26 dic» sin año si es el año en curso
    List<EventoAfectacion> eventos() => [
          EventoAfectacion.fromJson(ev(21, 'TRATAMIENTO', '$anio-12-08')),
          EventoAfectacion.fromJson({...ev(22, 'SEGUIMIENTO', '$anio-12-26', resultado: 'MEJORO'), 'severidad': 'MODERADA'}),
        ];

    test('detectada severa y bajada a moderada en la reinspección del 26 dic', () {
      final s = severidadDeRegistro(inicial: 'SEVERA', actual: 'MODERADA', eventos: eventos(), estado: 'EN_SEGUIMIENTO');
      expect(s.alDetectar, Severidad.severa);
      expect(s.notaHoy, 'hoy: moderada (reinspección del 26 dic)');
    });

    test('si nunca cambió, si ya se resolvió o si no se sabe la inicial, no se añade nada', () {
      expect(severidadDeRegistro(inicial: 'SEVERA', actual: 'SEVERA', eventos: eventos(), estado: 'EN_SEGUIMIENTO').notaHoy, isNull);
      expect(severidadDeRegistro(inicial: 'SEVERA', actual: 'MODERADA', eventos: eventos(), estado: 'RESUELTA').notaHoy, isNull);
      final sinInicial = severidadDeRegistro(inicial: null, actual: 'MODERADA', eventos: eventos(), estado: 'EN_SEGUIMIENTO');
      expect(sinInicial.alDetectar, Severidad.moderada);
      expect(sinInicial.notaHoy, isNull);
    });

    testWidgets('la tarjeta «Registro en esta planta» (F1C1): «Severidad severa» y debajo «hoy: moderada (…)»', (t) async {
      final a = AfectacionEnfermedad.fromJson(afectacionJson(id: 7, estado: 'EN_SEGUIMIENTO', eventos: [
        ev(21, 'TRATAMIENTO', '$anio-12-08'),
        {...ev(22, 'SEGUIMIENTO', '$anio-12-26', resultado: 'MEJORO'), 'severidad': 'MODERADA'},
      ])
        ..['fecha_deteccion'] = '$anio-12-07'
        ..['severidad_inicial'] = 'SEVERA'
        ..['severidad'] = 'MODERADA');
      await t.pumpWidget(MaterialApp(
        home: Scaffold(body: TarjetaRegistro(item: ItemHistorial.deServidor(a), mostrarPlanta: false, mostrarTitulo: false, mostrarEventos: false)),
      ));
      expect(find.text('Severidad severa'), findsOneWidget);
      expect(find.text('Severidad moderada'), findsNothing);
      expect(find.text('hoy: moderada (reinspección del 26 dic)'), findsOneWidget);
    });
  });

  group('Acabado 2 · 5: las sugerencias del chat se ven completas', () {
    for (final escala in [1.0, 2.0]) {
      testWidgets('con el nombre más largo del catálogo y la letra al ${(escala * 100).round()} %', (t) async {
        t.view.physicalSize = const Size(360, 740);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        t.platformDispatcher.textScaleFactorTestValue = escala;
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        const texto = '¿Qué productos hay registrados para Pudriciones fungosas postcosecha del fruto?';
        var tocada = false;
        await t.pumpWidget(MaterialApp(
          home: Scaffold(body: Center(child: chipSugerencia(texto, maxAncho: 360 - 24 - 32, onPressed: () => tocada = true))),
        ));
        expect(t.takeException(), isNull);
        final p = t.renderObject<RenderParagraph>(find.descendant(of: find.text(texto), matching: find.byType(RichText)));
        expect(p.didExceedMaxLines, isFalse, reason: 'el texto no se recorta');
        final boton = t.getRect(find.byType(InkWell));
        final r = t.getRect(find.text(texto));
        expect(r.left >= boton.left && r.right <= boton.right && r.top >= boton.top && r.bottom <= boton.bottom, isTrue);
        expect(boton.height, greaterThanOrEqualTo(48));
        expect(boton.width, lessThanOrEqualTo(360 - 24 - 32));
        await t.tap(find.text(texto));
        expect(tocada, isTrue);
      });
    }
  });
}
