import 'package:material_ui/material_ui.dart';
import '../models/afectacion_enfermedad.dart';
import '../models/severidad.dart';
import '../theme/app_theme.dart';
import '../utils/fecha.dart';

/// Tratamientos y seguimientos de una afectación, del más antiguo al más reciente (sin los anulados).
class LineaEventos extends StatelessWidget {
  final List<EventoAfectacion> eventos;
  const LineaEventos({super.key, required this.eventos});

  @override
  Widget build(BuildContext context) {
    final visibles = eventos.where((e) => e.estado != 'ANULADO').toList();
    if (visibles.isEmpty) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (final e in visibles)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(e.esTratamiento ? Icons.science_outlined : Icons.track_changes, size: 16, color: AppColors.primaryLight),
            const SizedBox(width: 8),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(e.esTratamiento ? _tratamiento(e) : _seguimiento(e, visibles), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                Text(fechaCorta(e.fecha), style: const TextStyle(fontSize: 11.5, color: AppColors.textMuted)),
                if (e.observacion?.trim().isNotEmpty == true)
                  Text(e.observacion!.trim(), style: const TextStyle(fontSize: 12.5, color: AppColors.textMuted, height: 1.3)),
              ]),
            ),
          ]),
        ),
    ]);
  }

  String _tratamiento(EventoAfectacion e) {
    final dosis = e.dosis == null ? '' : ' · ${formatoNumero(e.dosis!)} ${e.dosisUnidad ?? ''}';
    return 'Tratamiento: ${e.insumo ?? 'sin insumo'}$dosis';
  }

  String _seguimiento(EventoAfectacion e, List<EventoAfectacion> todos) {
    final tratada = todos.takeWhile((x) => x != e).any((x) => x.esTratamiento);
    final sev = Severidad.deClave(e.severidad);
    return 'Reinspección: ${textoResultado(e.resultado, tratada: tratada)}${sev == null ? '' : ' · severidad ${sev.etiqueta.toLowerCase()}'}';
  }
}

/// Resultado de una reinspección en palabras, según si la afectación recibió tratamiento antes.
String textoResultado(String? resultado, {required bool tratada}) {
  switch (resultado) {
    case 'MEJORO':
      return tratada ? 'el tratamiento funcionó' : 'mejoró';
    case 'CONTROLADA':
      return tratada ? 'el tratamiento funcionó, controlada' : 'controlada';
    case 'SIN_CAMBIOS':
      return tratada ? 'el tratamiento no cambió la situación' : 'sin cambios';
    case 'EMPEORO':
      return tratada ? 'empeoró tras el tratamiento' : 'empeoró';
    case 'DESCARTADA':
      return 'falsa alarma';
    default:
      return resultado ?? '';
  }
}
