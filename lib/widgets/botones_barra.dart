import 'package:material_ui/material_ui.dart';
import '../theme/app_theme.dart';
import 'estado_planta_chip.dart';
import 'filtros_historial.dart';

/// Icono de ayuda en la barra superior: explica los estados en una hoja inferior.
class BotonAyudaEstados extends StatelessWidget {
  const BotonAyudaEstados({super.key});

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: 'Qué significa cada estado',
        icon: const Icon(Icons.help_outline),
        onPressed: () => showModalBottomSheet<void>(
          context: context,
          showDragHandle: true,
          builder: (_) => const SafeArea(
            child: Padding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 24),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Estados', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.primary)),
                SizedBox(height: 12),
                LeyendaEstados(),
              ]),
            ),
          ),
        ),
      );
}

/// Icono de filtro en la barra superior: tipo (enfermedad o plaga) y fechas, en una hoja inferior.
/// Se ve relleno cuando hay un filtro activo.
class BotonFiltroHistorial extends StatelessWidget {
  final FiltroHistorial filtro;
  final ValueChanged<FiltroHistorial> onCambio;
  const BotonFiltroHistorial({super.key, required this.filtro, required this.onCambio});

  bool get _activo => filtro.tipo != null || filtro.rango != null;

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: _activo ? 'Filtros (activos)' : 'Filtros',
        icon: Icon(_activo ? Icons.filter_alt : Icons.filter_alt_outlined),
        onPressed: () => showModalBottomSheet<void>(
          context: context,
          showDragHandle: true,
          builder: (_) {
            var actual = filtro;
            return StatefulBuilder(
              builder: (context, setSheet) => SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                  child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('Filtrar registros', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.primary)),
                    const SizedBox(height: 12),
                    FiltrosHistorial(
                      filtro: actual,
                      onCambio: (f) {
                        setSheet(() => actual = f);
                        onCambio(f);
                      },
                    ),
                  ]),
                ),
              ),
            );
          },
        ),
      );
}
