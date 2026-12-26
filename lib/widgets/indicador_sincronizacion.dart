import 'package:material_ui/material_ui.dart';
import '../theme/app_theme.dart';

/// Estado de envío en el inicio. Recargar datos se hace deslizando hacia abajo en cada pantalla.
class IndicadorSincronizacion extends StatelessWidget {
  final int pendientes;
  final bool sinConexion;
  final VoidCallback onTap;
  const IndicadorSincronizacion({super.key, required this.pendientes, required this.sinConexion, required this.onTap});

  static String texto(int pendientes, bool sinConexion) {
    final n = pendientes == 1 ? '1 pendiente' : '$pendientes pendientes';
    if (sinConexion) return pendientes > 0 ? 'Sin conexión · $n' : 'Sin conexión';
    return pendientes > 0 ? '$n de enviar' : 'Todo sincronizado';
  }

  @override
  Widget build(BuildContext context) {
    final (fg, bg, icono) = sinConexion
        ? (AppColors.textMuted, AppColors.surfaceTonal, Icons.cloud_off)
        : pendientes > 0
            ? (const Color(0xFF92400E), const Color(0xFFFEF3C7), Icons.cloud_upload_outlined)
            : (AppColors.secondaryDark, AppColors.primarySoft, Icons.cloud_done_outlined);
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(24),
        onTap: pendientes > 0 ? onTap : null,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48), // zona tocable mínima de 48 dp
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(24)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icono, size: 14, color: fg),
            const SizedBox(width: 6),
            Flexible(
              child: Text(texto(pendientes, sinConexion), overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: fg, fontWeight: FontWeight.w700)),
            ),
          ]),
        ),
      ),
    );
  }
}
