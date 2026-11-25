import 'package:material_ui/material_ui.dart';
import '../theme/app_theme.dart';

/// Bloque con título e icono para pantallas de detalle.
class SeccionInfo extends StatelessWidget {
  final String titulo;
  final IconData icono;
  final Widget hijo;
  final Color color;
  const SeccionInfo({super.key, required this.titulo, required this.icono, required this.hijo, this.color = AppColors.primary});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(icono, size: 19, color: color),
            const SizedBox(width: 8),
            Flexible(child: Text(titulo, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: color))),
          ]),
          const SizedBox(height: 10),
          hijo,
        ],
      ),
    );
  }
}

/// Lista con viñetas de color.
class ListaPuntos extends StatelessWidget {
  final List<String> items;
  final Color color;
  const ListaPuntos(this.items, {super.key, this.color = AppColors.primaryLight});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (final t in items)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(
                padding: const EdgeInsets.only(top: 7),
                child: Container(width: 6, height: 6, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
              ),
              const SizedBox(width: 10),
              Expanded(child: Text(t, style: const TextStyle(height: 1.35))),
            ]),
          ),
      ],
    );
  }
}

/// Tarjeta blanca con borde, para agrupar contenido.
class Panel extends StatelessWidget {
  final Widget child;
  final Color? fondo;
  final Color? borde;
  final EdgeInsetsGeometry padding;
  const Panel({super.key, required this.child, this.fondo, this.borde, this.padding = const EdgeInsets.all(14)});

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: padding,
        decoration: BoxDecoration(
          color: fondo ?? Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: borde ?? AppColors.border),
        ),
        child: child,
      );
}
