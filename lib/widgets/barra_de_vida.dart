import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import '../models/estado_sanidad.dart';
import '../theme/app_theme.dart';
import '../utils/fecha.dart';
import '../utils/linea_de_vida.dart';
import 'linea_de_vida.dart' show colorDeNodo;

/// La vida de la planta de un vistazo: una barra de la siembra a hoy, gris mientras el sistema aún no registraba,
/// verde mientras estuvo sin afectaciones y con el color de su estado mientras estuvo afectada. Debajo, tres cifras.
///
/// No depende solo del color: los tramos afectados llevan trama (rayas si estaban por tratar, puntos si estaban
/// en seguimiento) y la leyenda dice qué es cada cosa. El lector de pantalla recibe la barra en una frase y cada
/// marca por separado. Tocar un tramo afectado lleva a su capítulo de la línea de vida.
///
/// Acabado: en una planta sembrada en 2024 con registros desde noviembre de 2026 el gris ocupaba el 94 % y todo lo
/// demás quedaba aplastado al final. Ahora:
///  - hay dos vistas: «Desde que hay registros» (por defecto si el gris pasa de la mitad) y «Toda la vida»;
///  - cada evento (detección, tratamiento, reinspección, resolución) es un punto en su fecha, del color de su paso en
///    la línea de vida; tocarlo lleva a ese paso. Las marcas a menos de 12 dp se juntan en una, que lleva a la primera;
///  - debajo van las fechas de los extremos y, si el rango pasa de un año, los años.
class BarraDeVida extends StatefulWidget {
  const BarraDeVida({super.key, required this.resumen, this.onTocarAfectacion, this.onTocarMarca});

  final ResumenVida resumen;
  final void Function(int registroId)? onTocarAfectacion;

  /// Recibe la [MarcaVida.clave] del paso al que lleva la marca tocada.
  final void Function(String clave)? onTocarMarca;

  @override
  State<BarraDeVida> createState() => _BarraDeVidaState();
}

enum _Vista { registros, toda }

/// Un grupo de marcas que caen a menos de 12 dp: se dibuja en la posición de la primera y lleva a ella.
typedef _Grupo = ({double x, List<MarcaVida> marcas});

class _BarraDeVidaState extends State<BarraDeVida> {
  _Vista? _elegida; // null: la de por defecto

  static const _alto = 48.0; // zona tocable de las marcas
  static const _altoBarra = 22.0;
  static const _separacionMinima = 12.0;

  ResumenVida get r => widget.resumen;

  /// Solo hay dos vistas si hay tramo gris: sin él las dos serían la misma.
  bool get _hayDosVistas => r.diasSinRegistros > 0 && r.inicioRegistro != null && r.inicioRegistro!.isAfter(r.inicio);

  _Vista get _vista {
    if (!_hayDosVistas) return _Vista.toda;
    return _elegida ?? (r.diasSinRegistros * 2 > r.diasTotal ? _Vista.registros : _Vista.toda);
  }

  @override
  Widget build(BuildContext context) {
    final vista = _vista;
    final rango = _Rango(vista == _Vista.registros ? r.inicioRegistro! : r.inicio, r.hoy.add(const Duration(days: 1)));
    final tramos = [for (final t in r.tramos) if (rango.corta(t.inicio, t.fin)) t];
    final estados = {for (final t in tramos) if (!t.sinRegistros) t.estado};
    final haySinRegistros = tramos.any((t) => t.sinRegistros);
    final tipos = {for (final m in r.marcas) m.tipo};
    final escala = MediaQuery.textScalerOf(context);
    final fuente = DefaultTextStyle.of(context).style.fontFamily; // lo que se escribe en la barra va con la letra de la app

    final barra = LayoutBuilder(builder: (context, c) {
      final ancho = c.maxWidth;
      final grupos = _agrupar(rango, ancho);
      return SizedBox(
        height: _alto,
        child: Stack(children: [
          Positioned.fill(
            child: GestureDetector(
              key: const ValueKey('barra-de-vida'),
              behavior: HitTestBehavior.opaque,
              excludeFromSemantics: true, // el lector de pantalla usa las marcas, una por una
              onTapUp: (d) => _tocar(d.localPosition.dx, ancho, rango, grupos),
              child: Semantics(
                container: true,
                label: describirVida(r),
                excludeSemantics: true,
                child: CustomPaint(painter: _PintorBarra(r, rango, grupos, _altoBarra, fuente)),
              ),
            ),
          ),
          // Una zona de 48 dp por marca, con su propia frase para el lector de pantalla. No captura el toque: lo
          // resuelve la barra, que elige la marca más cercana (las zonas de dos marcas próximas se pisan).
          for (final g in grupos)
            Positioned(
              left: (g.x - _alto / 2).clamp(0.0, math.max(0.0, ancho - _alto)).toDouble(),
              top: 0,
              width: _alto,
              height: _alto,
              child: Semantics(
                container: true,
                button: widget.onTocarMarca != null,
                label: _describirGrupo(g),
                onTap: widget.onTocarMarca == null ? null : () => widget.onTocarMarca!(g.marcas.first.clave),
                child: const SizedBox.expand(),
              ),
            ),
        ]),
      );
    });

    final inicio = vista == _Vista.registros
        ? (r.registroDelLote ? 'Inicio de registros' : 'Primer registro')
        : (r.desdeSiembra ? 'Siembra' : (r.desdeInicioRegistro ? 'Inicio de registros' : 'Primera detección'));
    const estiloEscala = TextStyle(fontSize: 11.5, color: AppColors.textMuted);

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (_hayDosVistas) ...[
        _SelectorVista(vista: vista, onCambio: (v) => setState(() => _elegida = v)),
        const SizedBox(height: 6),
      ],
      barra,
      if (rango.dias > 365)
        ExcludeSemantics(
          child: LayoutBuilder(
            builder: (context, c) => CustomPaint(
              size: Size(c.maxWidth, escala.scale(11) * 1.3 + 2),
              painter: _PintorAnios(rango, escala, fuente),
            ),
          ),
        ),
      const SizedBox(height: 2),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: Text('$inicio · ${fechaCortaDt(rango.desde)}', style: estiloEscala)),
        const SizedBox(width: 8),
        Flexible(child: Text('Hoy · ${fechaCortaDt(r.hoy)}', textAlign: TextAlign.end, style: estiloEscala)),
      ]),
      const SizedBox(height: 6),
      ExcludeSemantics(
        child: Wrap(spacing: 12, runSpacing: 4, children: [
          if (haySinRegistros) const _LeyendaSinRegistros(),
          for (final e in [EstadoSanidad.sana, EstadoSanidad.porTratar, EstadoSanidad.enSeguimiento])
            if (estados.contains(e)) _Leyenda(estado: e),
          for (final t in [TipoNodo.deteccion, TipoNodo.tratamiento, TipoNodo.reinspeccion, TipoNodo.recuperada])
            if (tipos.contains(t)) _LeyendaMarca(tipo: t),
        ]),
      ),
      const SizedBox(height: 10),
      _TresCifras(cifras: [
        _Cifra(
          valor: '${r.afectaciones}',
          etiqueta: r.afectaciones == 1 ? 'Afectación' : 'Afectaciones',
        ),
        _Cifra(
          valor: r.diasSana == null
              ? (r.tramos.last.sinRegistros ? '—' : 'Afectada')
              : (r.diasSana == 0 ? 'Desde hoy' : '${r.diasSana} ${r.diasSana == 1 ? 'día' : 'días'}'),
          etiqueta: r.diasSana == null ? 'Hoy' : 'Lleva sana',
          color: r.diasSana == null
              ? (r.tramos.last.sinRegistros ? AppColors.textMuted : EstadoSanidad.porTratar.color)
              : EstadoSanidad.sana.color,
        ),
        // Acabado: «La más grave» se leía como la severidad de hoy y chocaba con la de la labor. Es lo peor que llegó
        // a estar; si esa afectación sigue abierta con otra severidad, se dice cuál tiene ahora.
        _Cifra(
          valor: r.masGrave?.etiqueta ?? '—',
          etiqueta: 'La más grave que tuvo',
          detalle: r.masGraveNombre,
          nota: r.masGraveAhora == null ? null : 'ahora: ${r.masGraveAhora!.etiqueta.toLowerCase()}',
        ),
      ]),
    ]);
  }

  /// Las marcas en su posición, juntando las que caen a menos de 12 dp de la primera de su grupo.
  List<_Grupo> _agrupar(_Rango rango, double ancho) {
    final grupos = <_Grupo>[];
    for (final m in r.marcas) {
      if (!rango.contiene(m.fecha)) continue;
      final x = rango.x(m.fecha, ancho, margen: _altoBarra / 2);
      if (grupos.isNotEmpty && x - grupos.last.x < _separacionMinima) {
        grupos.last.marcas.add(m);
      } else {
        grupos.add((x: x, marcas: [m]));
      }
    }
    return grupos;
  }

  String _describirGrupo(_Grupo g) {
    if (g.marcas.length == 1) return g.marcas.single.descripcion;
    return '${g.marcas.length} eventos juntos: ${g.marcas.map((m) => m.descripcion).join('; ')}';
  }

  /// Un toque sobre la barra: la marca más cercana si cae en sus 48 dp; si no, el tramo de ese punto.
  void _tocar(double dx, double ancho, _Rango rango, List<_Grupo> grupos) {
    if (widget.onTocarMarca != null) {
      _Grupo? cerca;
      for (final g in grupos) {
        if ((g.x - dx).abs() <= _alto / 2 && (cerca == null || (g.x - dx).abs() < (cerca.x - dx).abs())) cerca = g;
      }
      if (cerca != null) {
        widget.onTocarMarca!(cerca.marcas.first.clave);
        return;
      }
    }
    if (widget.onTocarAfectacion == null || ancho <= 0) return;
    final dia = rango.desde.add(Duration(days: (dx / ancho * rango.dias).floor().clamp(0, rango.dias - 1)));
    final t = r.tramos.where((t) => !dia.isBefore(t.inicio) && dia.isBefore(t.fin)).firstOrNull;
    if (t?.registroId != null) widget.onTocarAfectacion!(t!.registroId!);
  }
}

/// Los días que muestra la barra: de [desde] (incluido) a [hasta] (excluido).
class _Rango {
  const _Rango(this.desde, this.hasta);
  final DateTime desde;
  final DateTime hasta;

  int get dias => math.max(1, hasta.difference(desde).inDays);
  bool contiene(DateTime f) => !f.isBefore(desde) && f.isBefore(hasta);
  bool corta(DateTime inicio, DateTime fin) => fin.isAfter(desde) && inicio.isBefore(hasta);

  /// Borde izquierdo del día [f].
  double borde(DateTime f, double ancho) => (f.difference(desde).inDays.clamp(0, dias) / dias) * ancho;

  /// Centro del día [f], sin salirse de los extremos redondeados.
  double x(DateTime f, double ancho, {double margen = 0}) {
    final v = (f.difference(desde).inDays.clamp(0, dias - 1) + 0.5) / dias * ancho;
    return ancho <= 2 * margen ? ancho / 2 : v.clamp(margen, ancho - margen);
  }

  @override
  bool operator ==(Object o) => o is _Rango && o.desde == desde && o.hasta == hasta;
  @override
  int get hashCode => Object.hash(desde, hasta);
}

/// Pinta la barra: los tramos con su color y su trama, las marcas de año debajo y un punto por evento (o grupo).
class _PintorBarra extends CustomPainter {
  _PintorBarra(this.r, this.rango, this.grupos, this.altoBarra, this.fuente);
  final ResumenVida r;
  final _Rango rango;
  final List<_Grupo> grupos;
  final double altoBarra;
  final String? fuente;

  @override
  void paint(Canvas canvas, Size size) {
    final barra = Rect.fromLTWH(0, (size.height - altoBarra) / 2, size.width, altoBarra);
    final redondeo = RRect.fromRectAndRadius(barra, Radius.circular(altoBarra / 2));
    canvas.save();
    canvas.clipRRect(redondeo);
    for (final t in r.tramos) {
      if (!rango.corta(t.inicio, t.fin)) continue;
      final x0 = rango.borde(t.inicio, size.width);
      final x1 = rango.borde(t.fin, size.width);
      final rect = Rect.fromLTRB(x0, barra.top, x1, barra.bottom);
      if (t.sinRegistros) {
        canvas.drawRect(rect, Paint()..color = colorSinRegistros);
      } else {
        pintarTramo(canvas, rect, t.estado);
      }
    }
    canvas.restore();
    canvas.drawRRect(redondeo, Paint()
      ..style = PaintingStyle.stroke
      ..color = AppColors.border);

    // Marcas de año: una raya bajo la barra el 1 de enero de cada año del rango (los años van escritos debajo).
    if (rango.dias > 365) {
      final raya = Paint()
        ..color = AppColors.textMuted
        ..strokeWidth = 1;
      for (final f in _primerosDeEnero(rango)) {
        final x = rango.borde(f, size.width);
        canvas.drawLine(Offset(x, barra.bottom + 2), Offset(x, size.height), raya);
      }
    }

    // Un punto por evento, con borde blanco para que se vea sobre cualquier tramo. Un grupo, algo más grande y con
    // cuántos son.
    final cy = barra.center.dy;
    final borde = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    for (final g in grupos) {
      final varias = g.marcas.length > 1;
      final radio = varias ? 7.0 : 5.0;
      final c = Offset(g.x, cy);
      canvas.drawCircle(c, radio, Paint()..color = colorDeNodo(g.marcas.first.tipo));
      canvas.drawCircle(c, radio, borde);
      if (varias) {
        final n = TextPainter(
          text: TextSpan(text: '${g.marcas.length}', style: TextStyle(fontFamily: fuente, fontSize: 9, fontWeight: FontWeight.w800, color: Colors.white)),
          textDirection: TextDirection.ltr,
        )..layout();
        n.paint(canvas, c - Offset(n.width / 2, n.height / 2));
        n.dispose();
      }
    }
  }

  @override
  bool shouldRepaint(_PintorBarra old) =>
      old.r != r || old.rango != rango || old.altoBarra != altoBarra || old.fuente != fuente || !_mismosGrupos(old.grupos, grupos);
}

bool _mismosGrupos(List<_Grupo> a, List<_Grupo> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i].x != b[i].x || a[i].marcas.length != b[i].marcas.length) return false;
  }
  return true;
}

/// El 1 de enero de cada año que cae dentro del rango (sin contar su primer día).
List<DateTime> _primerosDeEnero(_Rango rango) => [
      for (var y = rango.desde.year + 1; y <= rango.hasta.year; y++)
        if (DateTime.utc(y, 1, 1).isBefore(rango.hasta)) DateTime.utc(y, 1, 1),
    ];

/// Los años, escritos bajo su raya. Si no caben (rango corto o letra grande), se salta el que chocaría con el anterior.
class _PintorAnios extends CustomPainter {
  _PintorAnios(this.rango, this.escala, this.fuente);
  final _Rango rango;
  final TextScaler escala;
  final String? fuente;

  @override
  void paint(Canvas canvas, Size size) {
    var libreDesde = 0.0;
    for (final f in _primerosDeEnero(rango)) {
      final x = rango.borde(f, size.width);
      final t = TextPainter(
        text: TextSpan(text: '${f.year}', style: TextStyle(fontFamily: fuente, fontSize: 11, color: AppColors.textMuted, fontWeight: FontWeight.w600)),
        textDirection: TextDirection.ltr,
        textScaler: escala,
      )..layout();
      final izq = (x - t.width / 2).clamp(0.0, math.max(0.0, size.width - t.width)).toDouble();
      if (izq >= libreDesde) {
        t.paint(canvas, Offset(izq, 1));
        libreDesde = izq + t.width + 6;
      }
      t.dispose();
    }
  }

  @override
  bool shouldRepaint(_PintorAnios old) => old.rango != rango || old.escala != escala || old.fuente != fuente;
}

/// «Desde que hay registros» / «Toda la vida». Cada opción mide al menos 48 dp de alto, el texto baja de línea con la
/// letra grande y el lector de pantalla dice cuál está elegida.
class _SelectorVista extends StatelessWidget {
  const _SelectorVista({required this.vista, required this.onCambio});
  final _Vista vista;
  final ValueChanged<_Vista> onCambio;

  @override
  Widget build(BuildContext context) => Semantics(
        container: true,
        label: 'Rango de la barra',
        child: DecoratedBox(
          decoration: BoxDecoration(border: Border.all(color: AppColors.border), borderRadius: BorderRadius.circular(24)),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: IntrinsicHeight(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Expanded(child: _Opcion(texto: 'Desde que hay registros', elegida: vista == _Vista.registros, onTap: () => onCambio(_Vista.registros))),
                const VerticalDivider(width: 1, thickness: 1, color: AppColors.border),
                Expanded(child: _Opcion(texto: 'Toda la vida', elegida: vista == _Vista.toda, onTap: () => onCambio(_Vista.toda))),
              ]),
            ),
          ),
        ),
      );
}

class _Opcion extends StatelessWidget {
  const _Opcion({required this.texto, required this.elegida, required this.onTap});
  final String texto;
  final bool elegida;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: elegida,
        inMutuallyExclusiveGroup: true,
        label: texto,
        onTap: elegida ? null : onTap,
        excludeSemantics: true,
        child: Material(
          color: elegida ? AppColors.primarySoft : Colors.white,
          child: InkWell(
            onTap: elegida ? null : onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: kMinInteractiveDimension),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  if (elegida) ...[const Icon(Icons.check, size: 16, color: AppColors.primary), const SizedBox(width: 4)],
                  Flexible(
                    child: Text(
                      texto,
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12.5, fontWeight: elegida ? FontWeight.w700 : FontWeight.w500, color: AppColors.primary),
                    ),
                  ),
                ]),
              ),
            ),
          ),
        ),
      );
}

/// Gris de lo que pasó antes de que el sistema registrara: no se sabe si estuvo sana o afectada.
const colorSinRegistros = Color(0xFFD1D5DB);

/// Color y trama de un estado. La usan la barra y la leyenda, para que se lean igual.
void pintarTramo(Canvas canvas, Rect rect, EstadoSanidad e) {
  canvas.drawRect(rect, Paint()..color = e.color);
  final trama = Paint()
    ..color = Colors.white.withValues(alpha: 0.45)
    ..strokeWidth = 2;
  canvas.save();
  canvas.clipRect(rect);
  switch (e) {
    case EstadoSanidad.porTratar: // rayas diagonales
      for (var x = rect.left - rect.height; x < rect.right; x += 6) {
        canvas.drawLine(Offset(x, rect.bottom), Offset(x + rect.height, rect.top), trama);
      }
    case EstadoSanidad.enSeguimiento: // puntos
      for (var y = rect.top + 3; y < rect.bottom; y += 6) {
        for (var x = rect.left + 3; x < rect.right; x += 6) {
          canvas.drawCircle(Offset(x, y), 1.3, trama);
        }
      }
    default: // sana: lisa
      break;
  }
  canvas.restore();
}

class _Muestra extends CustomPainter {
  const _Muestra(this.estado);
  final EstadoSanidad estado;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRRect(RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(3)));
    pintarTramo(canvas, Offset.zero & size, estado);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Muestra old) => old.estado != estado;
}

class _Leyenda extends StatelessWidget {
  const _Leyenda({required this.estado});
  final EstadoSanidad estado;

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        CustomPaint(size: const Size(18, 12), painter: _Muestra(estado)),
        const SizedBox(width: 4),
        Icon(estado.icono, size: 14, color: estado.color),
        const SizedBox(width: 2),
        // Flexible: con la letra grande del sistema el texto baja de línea en vez de desbordarse.
        Flexible(child: Text(estado == EstadoSanidad.sana ? 'Sin afectaciones' : estado.etiqueta, style: const TextStyle(fontSize: 11.5))),
      ]);
}

class _LeyendaSinRegistros extends StatelessWidget {
  const _LeyendaSinRegistros();

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: 18,
          height: 12,
          decoration: BoxDecoration(color: colorSinRegistros, borderRadius: BorderRadius.circular(3)),
        ),
        const SizedBox(width: 6),
        const Flexible(child: Text('Sin registros', style: TextStyle(fontSize: 11.5))),
      ]);
}

class _LeyendaMarca extends StatelessWidget {
  const _LeyendaMarca({required this.tipo});
  final TipoNodo tipo;

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 10, height: 10, decoration: BoxDecoration(color: colorDeNodo(tipo), shape: BoxShape.circle)),
        const SizedBox(width: 5),
        Flexible(
          child: Text(
            switch (tipo) {
              TipoNodo.deteccion => 'Detección',
              TipoNodo.tratamiento => 'Tratamiento',
              TipoNodo.reinspeccion => 'Reinspección',
              _ => 'Resolución',
            },
            style: const TextStyle(fontSize: 11.5),
          ),
        ),
      ]);
}

/// Las tres cifras. Ronda final: «La más grave: Pudriciones fungosas postcosecha del fruto» no cabía en un tercio
/// del ancho y estiraba su tarjeta más que las otras dos. Ahora el nombre va en su propia línea; si cada tercio queda
/// angosto para el tamaño de letra del sistema, las tres se apilan a lo ancho, y en fila tienen la misma altura.
class _TresCifras extends StatelessWidget {
  const _TresCifras({required this.cifras});
  final List<_Cifra> cifras;

  @override
  Widget build(BuildContext context) {
    final escala = MediaQuery.textScalerOf(context).scale(1);
    return LayoutBuilder(builder: (context, c) {
      final tercio = (c.maxWidth - 16) / 3;
      if (tercio < 104 * escala) {
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (var i = 0; i < cifras.length; i++) ...[if (i > 0) const SizedBox(height: 8), cifras[i]],
        ]);
      }
      return IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (var i = 0; i < cifras.length; i++) ...[if (i > 0) const SizedBox(width: 8), Expanded(child: cifras[i])],
        ]),
      );
    });
  }
}

/// Una cifra: el valor grande arriba y lo que es debajo. Sin límite de líneas: con la letra grande del sistema,
/// el texto baja en vez de cortarse.
class _Cifra extends StatelessWidget {
  const _Cifra({required this.valor, required this.etiqueta, this.detalle, this.nota, this.color = AppColors.primary});
  final String valor;
  final String etiqueta;
  final String? detalle; // p. ej. el nombre de la afectación más grave
  final String? nota; // p. ej. «ahora: moderada»
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(AppForma.casilla), border: Border.all(color: AppColors.border)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text(valor, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: color, height: 1.15)),
          const SizedBox(height: 2),
          Text(etiqueta, style: const TextStyle(fontSize: 11.5, color: AppColors.textMuted, height: 1.25)),
          if (detalle != null)
            Text(detalle!, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, height: 1.25)),
          if (nota != null)
            Text(nota!, style: const TextStyle(fontSize: 11, color: AppColors.textMuted, height: 1.25)),
        ]),
      );
}
