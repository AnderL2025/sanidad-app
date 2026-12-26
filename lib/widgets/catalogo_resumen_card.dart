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
  Widget _stat(IconData icono, String valor, String etiqueta) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
        decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(AppForma.casilla)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(valor, style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800, height: 1.1)),
          const SizedBox(height: 4),
          // FittedBox: «Tratamientos» cabe en un tercio del ancho aunque la letra del sistema sea grande.
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(icono, color: Colors.white70, size: 13),
              const SizedBox(width: 4),
              Text(etiqueta, style: const TextStyle(color: Colors.white70, fontSize: 11)),
            ]),
          ),
        ]),
      ),
    );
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
            Row(children: [
              _stat(Icons.coronavirus_outlined, n(c?.enfermedades), 'Enfermedades'),
              const SizedBox(width: 8),
              _stat(Icons.bug_report_outlined, n(c?.plagas), 'Plagas'),
              const SizedBox(width: 8),
              _stat(Icons.medication_outlined, n(c?.tratamientos), 'Tratamientos'),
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
