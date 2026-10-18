import '../theme/app_theme.dart';
import 'package:flutter/material.dart';
import '../models/usuario_sesion.dart';
import '../services/auth_service.dart';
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
          boxShadow: [BoxShadow(color: c1.withOpacity(0.25), blurRadius: 14, offset: const Offset(0, 6))],
        ),
        child: Row(children: [
          Container(
            width: 54,
            height: 54,
            decoration: BoxDecoration(color: Colors.white.withOpacity(0.18), borderRadius: BorderRadius.circular(14)),
            child: Icon(tipo.icon, color: Colors.white, size: 28),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tipo.titulo, style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              Text(descripcion, maxLines: 2, overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: Colors.white.withOpacity(0.85), fontSize: 12)),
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
            const SizedBox(height: 12),
            const _ChipRol(),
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


/// Muestra con qué rol se entró y qué puede hacer en el catálogo.
class _ChipRol extends StatelessWidget {
  const _ChipRol();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<UsuarioSesion?>(
      future: AuthService.instance.obtenerUsuarioActual(),
      builder: (_, snap) {
        final u = snap.data;
        if (u == null) return const SizedBox.shrink();
        final edita = u.puedeEditarCatalogo;
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: edita ? AppColors.primarySoft : AppColors.surfaceTonal,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(children: [
            Icon(edita ? Icons.edit_note : Icons.lock_outline, size: 20, color: AppColors.primary),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                edita
                    ? 'Rol ${u.rol}: puedes agregar, editar y eliminar fichas.'
                    : 'Rol ${u.rol}: modo lectura (consultar y poner fotos). Para editar el catálogo entra como Docente o Administrador.',
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.primary),
              ),
            ),
          ]),
        );
      },
    );
  }
}
