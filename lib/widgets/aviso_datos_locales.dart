import 'package:material_ui/material_ui.dart';
import '../services/cambios.dart';
import '../theme/app_theme.dart';
import '../utils/fecha.dart';

/// Aviso discreto al pie: lo que se ve viene del teléfono, no del servidor.
class AvisoDatosLocales extends StatelessWidget {
  const AvisoDatosLocales({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<DateTime?>(
        valueListenable: datosLocalesDesde,
        builder: (_, fecha, _) => fecha == null
            ? const SizedBox.shrink()
            : Material(
                color: AppColors.surfaceTonal,
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                    child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      const Icon(Icons.cloud_off, size: 13, color: AppColors.textMuted),
                      const SizedBox(width: 6),
                      Flexible(child: Text('Datos del ${fechaHoraCorta(fecha)}', style: const TextStyle(fontSize: 11.5, color: AppColors.textMuted))),
                    ]),
                  ),
                ),
              ),
      );
}
