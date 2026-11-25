import 'package:material_ui/material_ui.dart';
import '../services/api_client.dart';
import '../theme/app_theme.dart';

/// Pantalla de error con el motivo legible y un botón para volver a intentarlo.
class ErrorReintentar extends StatelessWidget {
  final Object? error;
  final String? mensaje; // reemplaza al texto genérico del error
  final VoidCallback onReintentar;
  const ErrorReintentar({super.key, required this.error, required this.onReintentar, this.mensaje});

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.wifi_off, size: 44, color: AppColors.textMuted),
            const SizedBox(height: 12),
            Text(mensaje ?? textoErrorConsulta(error), textAlign: TextAlign.center, style: const TextStyle(color: AppColors.danger)),
            const SizedBox(height: 16),
            OutlinedButton.icon(onPressed: onReintentar, icon: const Icon(Icons.refresh), label: const Text('Reintentar')),
          ]),
        ),
      );
}
