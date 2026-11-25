import 'package:material_ui/material_ui.dart';
import '../models/tipo_afectacion.dart';
import '../utils/fecha.dart';

/// Filtros simples del historial: tipo y rango de fechas de la detección.
class FiltroHistorial {
  const FiltroHistorial({this.tipo, this.rango});
  final TipoAfectacion? tipo; // null = enfermedades y plagas
  final DateTimeRange? rango;

  bool cumple(TipoAfectacion t, String? fecha) {
    if (tipo != null && t != tipo) return false;
    if (rango == null) return true;
    final f = parseFecha(fecha);
    return f != null && !f.isBefore(rango!.start) && !f.isAfter(rango!.end);
  }
}

class FiltrosHistorial extends StatelessWidget {
  final FiltroHistorial filtro;
  final ValueChanged<FiltroHistorial> onCambio;
  const FiltrosHistorial({super.key, required this.filtro, required this.onCambio});

  Future<void> _elegirRango(BuildContext context) async {
    final hoy = hoyEcuador();
    final r = await showDateRangePicker(context: context, firstDate: DateTime(hoy.year - 3), lastDate: hoy, initialDateRange: filtro.rango);
    if (r != null) onCambio(FiltroHistorial(tipo: filtro.tipo, rango: r));
  }

  @override
  Widget build(BuildContext context) {
    final r = filtro.rango;
    return Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
      ChoiceChip(label: const Text('Todas'), selected: filtro.tipo == null, onSelected: (_) => onCambio(FiltroHistorial(rango: r))),
      ChoiceChip(label: const Text('Enfermedades'), selected: filtro.tipo == TipoAfectacion.enfermedad, onSelected: (_) => onCambio(FiltroHistorial(tipo: TipoAfectacion.enfermedad, rango: r))),
      ChoiceChip(label: const Text('Plagas'), selected: filtro.tipo == TipoAfectacion.plaga, onSelected: (_) => onCambio(FiltroHistorial(tipo: TipoAfectacion.plaga, rango: r))),
      ActionChip(
        avatar: const Icon(Icons.date_range, size: 16),
        label: Text(r == null ? 'Fechas' : '${fechaCortaDt(r.start)} – ${fechaCortaDt(r.end)}'),
        onPressed: () => _elegirRango(context),
      ),
      if (r != null) IconButton(tooltip: 'Quitar fechas', icon: const Icon(Icons.close, size: 18), onPressed: () => onCambio(FiltroHistorial(tipo: filtro.tipo))),
    ]);
  }
}
