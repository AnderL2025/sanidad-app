import 'package:material_ui/material_ui.dart';
import '../theme/app_theme.dart';

/// Etiqueta de color según el nivel de importancia (Muy alto, Alto, Medio, Bajo).
class NivelBadge extends StatelessWidget {
  final String nivel;
  const NivelBadge(this.nivel, {super.key});

  static (Color, Color) colores(String n) {
    final k = n.toLowerCase();
    if (k.contains('muy')) return (AppColors.danger, AppColors.dangerSoft);
    if (k.contains('alto')) return (AppColors.tertiary, AppColors.tertiarySoft);
    if (k.contains('medio')) return (const Color(0xFF92400E), const Color(0xFFFFF4E0));
    return (AppColors.secondaryDark, AppColors.primarySoft);
  }

  @override
  Widget build(BuildContext context) {
    final (fg, bg) = colores(nivel);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)),
      child: Text(nivel, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: fg)),
    );
  }
}
