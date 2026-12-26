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
    // Acabado: la cronología lleva solo eventos; lo que sigue abierto va aparte, sin la línea que lo una a ella.
    final eventos = nodos.where((n) => n.tipo != TipoNodo.enCurso).toList();
    final abiertos = pendientesDeHoy(nodos);
    VoidCallback? tocar(NodoVida n) =>
        onTocarAfectacion == null || n.registroId == null ? null : () => onTocarAfectacion!(n.registroId!);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (eventos.isNotEmpty)
          Semantics(
            container: true,
            explicitChildNodes: true,
            label: 'Cronología: ${eventos.length} ${eventos.length == 1 ? 'paso' : 'pasos'}, del más antiguo al más reciente',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < eventos.length; i++)
                  _Nodo(
                    key: eventos[i].clave == null ? null : claveDe?.call(eventos[i].clave!),
                    nodo: eventos[i],
                    resaltado: resaltado != null && eventos[i].clave == resaltado,
                    primero: i == 0,
                    ultimo: i == eventos.length - 1,
                    onTocar: tocar(eventos[i]),
                  ),
              ],
            ),
          ),
        if (abiertos.isNotEmpty)
          Semantics(
            container: true,
            explicitChildNodes: true,
            child: Padding(
              padding: const EdgeInsets.only(top: 18),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Semantics(
                  header: true,
                  child: const Text('Qué queda pendiente hoy', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.primary)),
                ),
                const SizedBox(height: 2),
                const Text('Lo más atrasado primero.', style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
                const SizedBox(height: 8),
                for (final n in abiertos) Padding(padding: const EdgeInsets.only(bottom: 8), child: _FilaPendiente(nodo: n, onTocar: tocar(n))),
              ]),
            ),
          ),
      ],
    );
  }
}

/// Una afectación que sigue abierta hoy: una fila con borde, no un paso de la cronología (sin bolita ni hilo).
class _FilaPendiente extends StatelessWidget {
  const _FilaPendiente({required this.nodo, this.onTocar});
  final NodoVida nodo;
  final VoidCallback? onTocar;

  @override
  Widget build(BuildContext context) {
    final e = _estilo(nodo.tipo);
    final sev = Severidad.deClave(nodo.severidad);
    final fecha = nodo.fecha == null ? null : 'último evento el ${fechaCortaDt(nodo.fecha!)}';
    final enVoz = [nodo.titulo, if (sev != null) 'severidad ${sev.etiqueta.toLowerCase()}', ?nodo.detalle, ?fecha].join('. ');
    final cuerpo = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: kMinInteractiveDimension),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
        child: Row(children: [
          Icon(e.icono, size: 20, color: e.color),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(nodo.titulo, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: e.color)),
              if (nodo.detalle != null) Text(nodo.detalle!, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
              if (fecha != null) Text(fecha, style: const TextStyle(fontSize: 12, color: AppColors.textMuted)),
            ]),
          ),
          if (sev != null) ...[
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(999)),
              child: Text(sev.etiqueta, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: e.color)),
            ),
          ],
          if (onTocar != null) Icon(Icons.chevron_right, size: 20, color: e.color),
        ]),
      ),
    );
    return Semantics(
      label: enVoz,
      button: onTocar != null,
      excludeSemantics: true,
      child: Material(
        color: e.fondo,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppForma.casilla), side: BorderSide(color: e.color.withValues(alpha: 0.35))),
        clipBehavior: Clip.antiAlias,
        child: onTocar == null ? cuerpo : InkWell(onTap: onTocar, child: cuerpo),
      ),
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
