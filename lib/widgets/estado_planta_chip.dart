import 'package:material_ui/material_ui.dart';
import '../models/estado_sanidad.dart';
import '../theme/app_theme.dart';

class EstadoPlantaChip extends StatelessWidget {
  final EstadoSanidad estado;
  const EstadoPlantaChip(this.estado, {super.key});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(color: estado.fondo, borderRadius: BorderRadius.circular(8)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(estado.icono, size: 13, color: estado.color),
          const SizedBox(width: 4),
          Flexible(child: Text(estado.etiqueta, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: estado.color))),
        ]),
      );
}

/// Explica en tres líneas qué significa cada estado.
class LeyendaEstados extends StatelessWidget {
  const LeyendaEstados({super.key});

  static const _lineas = [
    (EstadoSanidad.porTratar, 'Por tratar: se detectó y aún no recibe tratamiento.'),
    (EstadoSanidad.enSeguimiento, 'En seguimiento: ya se trató o se reinspeccionó y sigue activa.'),
    (EstadoSanidad.resuelta, 'Resuelta: se controló o se descartó.'),
  ];

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final (e, t) in _lineas)
          Padding(
            padding: const EdgeInsets.only(bottom: 3),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(e.icono, size: 14, color: e.color),
              const SizedBox(width: 6),
              Expanded(child: Text(t, style: const TextStyle(fontSize: 12, color: AppColors.textMuted))),
            ]),
          ),
      ]);
}
