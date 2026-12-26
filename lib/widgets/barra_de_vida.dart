import 'package:material_ui/material_ui.dart';
import '../models/estado_sanidad.dart';
import '../theme/app_theme.dart';
import '../utils/fecha.dart';
import '../utils/linea_de_vida.dart';

/// La vida de la planta de un vistazo: una barra de la siembra a hoy, gris mientras el sistema aún no registraba,
/// verde mientras estuvo sin afectaciones y con el color de su estado mientras estuvo afectada, con una marca por
/// cada detección. Debajo, tres cifras.
///
/// No depende solo del color: los tramos afectados llevan trama (rayas si estaban por tratar, puntos si estaban
/// en seguimiento), cada detección tiene su marca y la leyenda dice qué es cada cosa. El lector de pantalla
/// recibe la barra en una frase. Tocar un tramo afectado lleva a su capítulo de la línea de vida.
class BarraDeVida extends StatelessWidget {
  const BarraDeVida({super.key, required this.resumen, this.onTocarAfectacion});

  final ResumenVida resumen;
  final void Function(int registroId)? onTocarAfectacion;

  /// El tramo que cae en la posición [x] de una barra de ancho [ancho].
  TramoVida? _tramoEn(double x, double ancho) {
    final total = resumen.diasTotal;
    if (ancho <= 0 || total <= 0) return null;
    final dia = (x / ancho * total).clamp(0, total - 1);
    var acumulado = 0;
    for (final t in resumen.tramos) {
      acumulado += t.dias;
      if (dia < acumulado) return t;
    }
    return resumen.tramos.last;
  }

  @override
  Widget build(BuildContext context) {
    final r = resumen;
    final estados = {for (final t in r.tramos) if (!t.sinRegistros) t.estado};
    final haySinRegistros = r.diasSinRegistros > 0;
    final barra = LayoutBuilder(
      builder: (context, c) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: onTocarAfectacion == null
            ? null
            : (d) {
                final t = _tramoEn(d.localPosition.dx, c.maxWidth);
                if (t?.registroId != null) onTocarAfectacion!(t!.registroId!);
              },
        child: CustomPaint(size: Size(c.maxWidth, 30), painter: _PintorBarra(r)),
      ),
    );

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Semantics(
        label: describirVida(r),
        excludeSemantics: true,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          barra,
          const SizedBox(height: 4),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Text(
                '${r.desdeSiembra ? 'Siembra' : (r.desdeInicioRegistro ? 'Inicio de registros' : 'Primera detección')} · ${fechaCortaDt(r.inicio)}',
                style: const TextStyle(fontSize: 11.5, color: AppColors.textMuted),
              ),
            ),
            const Text('Hoy', style: TextStyle(fontSize: 11.5, color: AppColors.textMuted)),
          ]),
          const SizedBox(height: 6),
          Wrap(spacing: 12, runSpacing: 4, children: [
            if (haySinRegistros) const _LeyendaSinRegistros(),
            for (final e in [EstadoSanidad.sana, EstadoSanidad.porTratar, EstadoSanidad.enSeguimiento])
              if (estados.contains(e)) _Leyenda(estado: e),
            if (r.detecciones.isNotEmpty) const _LeyendaDeteccion(),
          ]),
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
        _Cifra(
          valor: r.masGrave?.etiqueta ?? '—',
          etiqueta: 'La más grave',
          detalle: r.masGraveNombre,
        ),
      ]),
    ]);
  }
}

/// Pinta la barra: los tramos con su color y su trama, y encima una marca por detección.
class _PintorBarra extends CustomPainter {
  _PintorBarra(this.r);
  final ResumenVida r;

  static const _alturaMarca = 9.0;

  @override
  void paint(Canvas canvas, Size size) {
    final total = r.diasTotal;
    if (total <= 0) return;
    final barra = Rect.fromLTWH(0, _alturaMarca + 1, size.width, size.height - _alturaMarca - 1);
    final redondeo = RRect.fromRectAndRadius(barra, const Radius.circular(6));
    canvas.save();
    canvas.clipRRect(redondeo);
    var x = 0.0;
    for (final t in r.tramos) {
      final w = t.dias / total * size.width;
      final rect = Rect.fromLTWH(x, barra.top, w, barra.height);
      if (t.sinRegistros) {
        canvas.drawRect(rect, Paint()..color = colorSinRegistros);
      } else {
        pintarTramo(canvas, rect, t.estado);
      }
      x += w;
    }
    canvas.restore();
    canvas.drawRRect(redondeo, Paint()
      ..style = PaintingStyle.stroke
      ..color = AppColors.border);

    // Una marca (triángulo hacia abajo) por cada detección.
    final marca = Paint()..color = AppColors.textMuted;
    for (final d in r.detecciones) {
      final dias = d.fecha.difference(r.inicio).inDays.clamp(0, total - 1);
      final cx = ((dias + 0.5) / total * size.width).clamp(5.0, size.width - 5.0);
      final path = Path()
        ..moveTo(cx - 5, 0)
        ..lineTo(cx + 5, 0)
        ..lineTo(cx, _alturaMarca)
        ..close();
      canvas.drawPath(path, marca);
    }
  }

  @override
  bool shouldRepaint(_PintorBarra old) => old.r != r;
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

class _LeyendaDeteccion extends StatelessWidget {
  const _LeyendaDeteccion();

  @override
  Widget build(BuildContext context) => const Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.arrow_drop_down, size: 18, color: AppColors.textMuted),
        Flexible(child: Text('Detección', style: TextStyle(fontSize: 11.5))),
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
  const _Cifra({required this.valor, required this.etiqueta, this.detalle, this.color = AppColors.primary});
  final String valor;
  final String etiqueta;
  final String? detalle; // p. ej. el nombre de la afectación más grave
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
        ]),
      );
}
