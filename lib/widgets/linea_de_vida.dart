import 'package:material_ui/material_ui.dart';
import '../models/severidad.dart';
import '../theme/app_theme.dart';
import '../utils/fecha.dart';
import '../utils/linea_de_vida.dart';

/// MEJ-01: la historia de la planta como una línea de tiempo que se lee de arriba abajo:
/// cuándo enfermó, con qué se trató, cuándo se recuperó y cuánto estuvo sana.
/// Los tramos sanos van en gris y con la línea punteada, para que se distingan de un vistazo.
class LineaDeVida extends StatelessWidget {
  const LineaDeVida({super.key, required this.nodos, this.onTocarAfectacion, this.claveDe, this.resaltado});

  final List<NodoVida> nodos;
  final void Function(int registroId)? onTocarAfectacion;

  /// Clave de cada paso (por su [NodoVida.clave]), para que la barra de vida pueda llevar hasta él.
  final GlobalKey Function(String clave)? claveDe;

  /// El paso al que acaba de llevar una marca de la barra: se resalta un momento.
  final String? resaltado;

  @override
  Widget build(BuildContext context) {
    if (nodos.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < nodos.length; i++)
          _Nodo(
            key: nodos[i].clave == null ? null : claveDe?.call(nodos[i].clave!),
            nodo: nodos[i],
            resaltado: resaltado != null && nodos[i].clave == resaltado,
            primero: i == 0,
            ultimo: i == nodos.length - 1,
            onTocar: onTocarAfectacion == null || nodos[i].registroId == null
                ? null
                : () => onTocarAfectacion!(nodos[i].registroId!),
          ),
      ],
    );
  }
}

/// Color de cada tipo de paso: las marcas de la barra de vida usan el mismo.
Color colorDeNodo(TipoNodo t) => _estilo(t).color;

/// Color e ícono de cada paso. Se mantienen los del resto de la app: rojo para lo que está
/// afectado, ámbar para lo que sigue en seguimiento y verde para lo sano o recuperado.
({Color color, Color fondo, IconData icono}) _estilo(TipoNodo t) => switch (t) {
      TipoNodo.siembra => (color: AppColors.primaryLight, fondo: AppColors.primarySoft, icono: Icons.spa_outlined),
      TipoNodo.inicioRegistro => (color: AppColors.textMuted, fondo: AppColors.surfaceTonal, icono: Icons.event_note_outlined),
      TipoNodo.sana => (color: AppColors.secondaryDark, fondo: AppColors.primarySoft, icono: Icons.verified_outlined),
      TipoNodo.deteccion => (color: AppColors.danger, fondo: AppColors.dangerSoft, icono: Icons.warning_amber_rounded),
      TipoNodo.tratamiento => (color: AppColors.primaryLight, fondo: AppColors.primarySoft, icono: Icons.science_outlined),
      TipoNodo.reinspeccion => (color: const Color(0xFF92400E), fondo: const Color(0xFFFEF3C7), icono: Icons.track_changes),
      TipoNodo.recuperada => (color: AppColors.secondaryDark, fondo: AppColors.primarySoft, icono: Icons.task_alt),
      TipoNodo.enCurso => (color: const Color(0xFF92400E), fondo: const Color(0xFFFEF3C7), icono: Icons.hourglass_bottom),
    };

class _Nodo extends StatelessWidget {
  const _Nodo({super.key, required this.nodo, required this.primero, required this.ultimo, this.onTocar, this.resaltado = false});

  final NodoVida nodo;
  final bool primero;
  final bool ultimo;
  final bool resaltado;
  final VoidCallback? onTocar;

  @override
  Widget build(BuildContext context) {
    final e = _estilo(nodo.tipo);
    final sev = Severidad.deClave(nodo.severidad);
    final fecha = nodo.fecha == null ? null : fechaCortaDt(nodo.fecha!);
    // Un solo texto para el lector de pantalla: evita que lea el ícono, la fecha y el título sueltos.
    final enVoz = [
      nodo.titulo,
      if (sev != null) 'severidad ${sev.etiqueta.toLowerCase()}',
      ?nodo.detalle,
      if (fecha != null) 'el $fecha',
      if (nodo.observacion?.trim().isNotEmpty == true) nodo.observacion!.trim(),
    ].join('. ');

    final cuerpo = Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          // Columna de la línea: el punto del paso y el hilo que lo une con el siguiente.
          SizedBox(
            width: 34,
            child: Column(children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(color: e.fondo, shape: BoxShape.circle, border: Border.all(color: e.color.withValues(alpha: 0.35))),
                child: Icon(e.icono, size: 16, color: e.color),
              ),
              if (!ultimo)
                Expanded(
                  child: nodo.tipo == TipoNodo.sana
                      ? const _HiloPunteado()
                      : Container(width: 2, color: AppColors.border),
                ),
            ]),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(top: 4, bottom: ultimo ? 0 : 14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(
                    child: Text(
                      nodo.titulo,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: nodo.tipo == TipoNodo.sana ? FontWeight.w600 : FontWeight.w800,
                        color: nodo.tipo == TipoNodo.sana ? AppColors.textMuted : e.color,
                      ),
                    ),
                  ),
                  if (sev != null) ...[
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(color: e.fondo, borderRadius: BorderRadius.circular(999)),
                      child: Text(sev.etiqueta, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: e.color)),
                    ),
                  ],
                ]),
                if (fecha != null || nodo.detalle != null)
                  Text(
                    [?fecha, ?nodo.detalle].join(' · '),
                    style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
                  ),
                if (nodo.observacion?.trim().isNotEmpty == true)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(nodo.observacion!.trim(), style: const TextStyle(fontSize: 12.5, height: 1.3)),
                  ),
              ]),
            ),
          ),
        ]),
      ),
    );

    // Resalte del paso al que llevó una marca de la barra: aparece y se va sin transición si se pide reducir movimiento.
    final quieto = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      label: enVoz,
      button: onTocar != null,
      excludeSemantics: true,
      child: AnimatedContainer(
        duration: quieto ? Duration.zero : const Duration(milliseconds: 250),
        decoration: BoxDecoration(
          color: resaltado ? e.fondo : e.fondo.withValues(alpha: 0),
          borderRadius: BorderRadius.circular(12),
        ),
        child: onTocar == null
            ? cuerpo
            : InkWell(borderRadius: BorderRadius.circular(12), onTap: onTocar, child: cuerpo),
      ),
    );
  }
}

/// Hilo punteado de los tramos sanos.
///
/// Se pinta en vez de medirse con LayoutBuilder: el paso va dentro de IntrinsicHeight y LayoutBuilder no
/// sabe responder a una medida intrínseca (la pantalla fallaba al dibujar el primer tramo sano).
class _HiloPunteado extends StatelessWidget {
  const _HiloPunteado();

  @override
  Widget build(BuildContext context) => const CustomPaint(painter: _PintorPunteado(AppColors.border), child: SizedBox(width: 2));
}

class _PintorPunteado extends CustomPainter {
  const _PintorPunteado(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = color;
    final x = (size.width - 2) / 2;
    for (var y = 0.0; y < size.height; y += 7) {
      canvas.drawRect(Rect.fromLTWH(x, y, 2, (size.height - y).clamp(0, 4).toDouble()), p);
    }
  }

  @override
  bool shouldRepaint(_PintorPunteado old) => old.color != color;
}
