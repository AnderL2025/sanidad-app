import '../theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import '../services/cambios.dart';
import '../services/catalogo_service.dart';
import 'catalogo_items_screen.dart';

/// Hub del catálogo. Los contadores salen de la BD (tabla fito_catalogo).
class CatalogoFitosanitarioScreen extends StatefulWidget {
  const CatalogoFitosanitarioScreen({super.key});

  @override
  State<CatalogoFitosanitarioScreen> createState() => _CatalogoFitosanitarioScreenState();
}

typedef _Conteos = ({int enfermedades, int plagas, int tratamientos});

class _CatalogoFitosanitarioScreenState extends State<CatalogoFitosanitarioScreen> {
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

  Future<void> _abrir(TipoCatalogo tipo) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => CatalogoItemsScreen(tipo: tipo)));
    // Al volver (por si se creó, editó o desactivó algo) se recuentan.
    if (mounted) setState(() => _conteos = CatalogoService.instance.conteos());
  }

  Widget _tarjeta({
    required TipoCatalogo tipo,
    required String descripcion,
    required Color c1,
    required Color c2,
    required int Function(_Conteos) valor,
    required AsyncSnapshot<_Conteos> snap,
  }) {
    Widget cuenta;
    if (snap.connectionState != ConnectionState.done) {
      cuenta = const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white));
    } else if (snap.hasError) {
      cuenta = const Text('–', style: TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w800));
    } else {
      cuenta = Text('${valor(snap.data!)}', style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w800));
    }

    return InkWell(
      onTap: () => _abrir(tipo),
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          gradient: LinearGradient(colors: [c1, c2], begin: Alignment.topLeft, end: Alignment.bottomRight),
          boxShadow: [BoxShadow(color: c1.withValues(alpha: 0.25), blurRadius: 14, offset: const Offset(0, 6))],
        ),
        child: Row(children: [
          Container(
            width: 54,
            height: 54,
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(14)),
            child: Icon(tipo.icon, color: Colors.white, size: 28),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tipo.titulo, style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              Text(descripcion, maxLines: 2, overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 12)),
            ]),
          ),
          const SizedBox(width: 10),
          Column(mainAxisSize: MainAxisSize.min, children: [
            cuenta,
            const SizedBox(height: 2),
            const Icon(Icons.chevron_right, color: Colors.white, size: 22),
          ]),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Catálogo fitosanitario')),
      body: FutureBuilder<_Conteos>(
        future: _conteos,
        builder: (context, snap) => ListView(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
          children: [
            Text(
              'Explora la base de conocimientos validada para el cultivo de guanábana en la granja experimental El Carmen.',
              style: TextStyle(color: AppColors.textMuted, fontSize: 12.5),
            ),
            const SizedBox(height: 16),
            _tarjeta(
              tipo: TipoCatalogo.enfermedad,
              descripcion: 'Fungosas y radiculares detectadas en la granja',
              c1: AppColors.primary,
              c2: AppColors.primaryLight,
              valor: (c) => c.enfermedades,
              snap: snap,
            ),
            const SizedBox(height: 14),
            _tarjeta(
              tipo: TipoCatalogo.plaga,
              descripcion: 'Insectos y daños registrados por lote',
              c1: AppColors.tertiary,
              c2: AppColors.tertiaryLight,
              valor: (c) => c.plagas,
              snap: snap,
            ),
            const SizedBox(height: 14),
            _tarjeta(
              tipo: TipoCatalogo.tratamiento,
              descripcion: 'Productos, dosis y protocolos de manejo',
              c1: AppColors.secondaryDark,
              c2: AppColors.secondaryMid,
              valor: (c) => c.tratamientos,
              snap: snap,
            ),
          ],
        ),
      ),
    );
  }
}
