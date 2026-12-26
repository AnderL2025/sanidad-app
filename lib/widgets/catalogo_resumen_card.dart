import '../theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import '../screens/catalogo_fitosanitario_screen.dart';
import '../services/cambios.dart';
import '../services/catalogo_service.dart';

/// Tarjeta "Catálogo fitosanitario" del Inicio. Los números salen de la BD
/// y se actualizan al volver del catálogo.
class CatalogoResumenCard extends StatefulWidget {
  const CatalogoResumenCard({super.key});

  @override
  State<CatalogoResumenCard> createState() => _CatalogoResumenCardState();
}

typedef _Conteos = ({int enfermedades, int plagas, int tratamientos});

class _CatalogoResumenCardState extends State<CatalogoResumenCard> {
  late Future<_Conteos> _conteos;

  @override
  void initState() {
    super.initState();
    _conteos = CatalogoService.instance.conteos();
    cambiosDeDatos.addListener(_recontar);
  }

  @override
  void dispose() {
    cambiosDeDatos.removeListener(_recontar);
    super.dispose();
  }

  void _recontar() {
    if (mounted) setState(() => _conteos = CatalogoService.instance.conteos());
  }

  Future<void> _explorar() async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => const CatalogoFitosanitarioScreen()));
    if (mounted) setState(() => _conteos = CatalogoService.instance.conteos());
  }

  /// Una cifra: el valor grande arriba y lo que es debajo, con su ícono. Ronda final: antes el ícono iba primero y
  /// el número quedaba en medio, sin jerarquía.
  ///
  /// Acabado: cada etiqueta se achicaba por su cuenta para caber (FittedBox), así que «Plagas» se veía más grande que
  /// «Tratamientos» y los cuadros no parecían iguales. Ahora los tres miden lo mismo (mismo ancho y misma altura) y
  /// las tres etiquetas usan el mismo tamaño: el que deja caber a la más larga.
  Widget _stat(IconData icono, String valor, String etiqueta, TextScaler escalaEtiqueta) {
    return Container(
      padding: const EdgeInsets.all(_relleno),
      decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(AppForma.casilla)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(valor, maxLines: 1, style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800, height: 1.1)),
        ),
        const SizedBox(height: 4),
        Row(children: [
          Icon(icono, color: Colors.white70, size: _icono),
          const SizedBox(width: 4),
          Flexible(child: Text(etiqueta, maxLines: 1, softWrap: false, textScaler: escalaEtiqueta, style: _estiloEtiqueta)),
        ]),
      ]),
    );
  }

  static const _relleno = 10.0;
  static const _icono = 13.0;
  static const _estiloEtiqueta = TextStyle(color: Colors.white70, fontSize: 11);

  /// Los tres cuadros, del mismo ancho y la misma altura, con un solo tamaño de etiqueta para los tres.
  Widget _cifras(BuildContext context, List<(IconData, String, String)> cifras) {
    final escala = MediaQuery.textScalerOf(context);
    final estilo = DefaultTextStyle.of(context).style.merge(_estiloEtiqueta);
    return LayoutBuilder(builder: (context, c) {
      final libre = (c.maxWidth - 16) / 3 - 2 * _relleno - _icono - 4;
      var mayor = 0.0;
      for (final (_, _, etiqueta) in cifras) {
        final t = TextPainter(text: TextSpan(text: etiqueta, style: estilo), textScaler: escala, textDirection: TextDirection.ltr)..layout();
        if (t.width > mayor) mayor = t.width;
        t.dispose();
      }
      // Con un 4 % de holgura: la medida del TextPainter y la del texto ya puesto difieren en fracciones de píxel.
      final cabe = libre * 0.96;
      final factor = mayor <= cabe || mayor == 0 ? 1.0 : cabe / mayor;
      final tam = estilo.fontSize ?? 11;
      final escalaEtiqueta = factor == 1 ? escala : TextScaler.linear(escala.scale(tam) / tam * factor);
      return IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (var i = 0; i < cifras.length; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            Expanded(child: _stat(cifras[i].$1, cifras[i].$2, cifras[i].$3, escalaEtiqueta)),
          ],
        ]),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_Conteos>(
      future: _conteos,
      builder: (context, snap) {
        final c = snap.data;
        String n(int? v) => v == null ? '–' : '$v';
        final total = c == null ? null : c.enfermedades + c.plagas + c.tratamientos;

        return Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppForma.tarjeta),
            boxShadow: AppForma.sombra,
            gradient: const LinearGradient(
              colors: [AppColors.primary, AppColors.primaryLight],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              const Flexible(
                child: Text('BASE DE CONOCIMIENTOS',
                    style: TextStyle(color: Colors.white70, fontSize: 10.5, letterSpacing: 1.1, fontWeight: FontWeight.w600)),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(20)),
                child: Text(total == null ? '– registros' : '$total registros',
                    style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w600)),
              ),
            ]),
            const SizedBox(height: 10),
            const Text('Catálogo fitosanitario',
                style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            const Text('Base de conocimientos fitosanitarios',
                style: TextStyle(color: Colors.white70, fontSize: 12.5)),
            const SizedBox(height: 14),
            _cifras(context, [
              (Icons.coronavirus_outlined, n(c?.enfermedades), 'Enfermedades'),
              (Icons.bug_report_outlined, n(c?.plagas), 'Plagas'),
              (Icons.medication_outlined, n(c?.tratamientos), 'Tratamientos'),
            ]),
            const SizedBox(height: 14),
            OutlinedButton.icon(
              onPressed: _explorar,
              icon: const Icon(Icons.menu_book_outlined, size: 18),
              label: const Text('Explorar'),
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white,
                side: const BorderSide(color: Colors.white54),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
              ),
            ),
          ]),
        );
      },
    );
  }
}
