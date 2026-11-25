import 'package:material_ui/material_ui.dart';
import '../models/tipo_catalogo.dart';
import '../services/catalogo_service.dart';
import '../theme/app_theme.dart';

/// Confirmación corta: un título con pregunta y una o dos líneas con lo esencial.
/// Devuelve true solo si el usuario acepta.
Future<bool> confirmarAccion(
  BuildContext context, {
  required String titulo,
  required String mensaje,
  String confirmar = 'Guardar',
  IconData icono = Icons.help_outline,
  bool peligro = false,
}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (_) => AlertDialog(
      icon: Icon(icono, color: peligro ? AppColors.danger : AppColors.primary, size: 32),
      title: Text(titulo, textAlign: TextAlign.center),
      content: Text(mensaje, textAlign: TextAlign.center, style: const TextStyle(height: 1.45)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
        FilledButton(
          style: peligro ? FilledButton.styleFrom(backgroundColor: AppColors.danger) : null,
          onPressed: () => Navigator.pop(context, true),
          child: Text(confirmar),
        ),
      ],
    ),
  );
  return r == true;
}

/// Aviso único para todo lo que se guarda sin conexión.
Future<void> avisarGuardadoSinConexion(BuildContext context) => showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.cloud_off, color: AppColors.tertiary, size: 36),
        content: const Text('Guardado en el teléfono. Se enviará cuando haya conexión.', textAlign: TextAlign.center, style: TextStyle(height: 1.45)),
        actions: [
          SizedBox(width: double.infinity, child: FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Entendido'))),
        ],
      ),
    );

/// Confirma antes de eliminar una ficha del catálogo. En la BD queda INACTIVA (no se pierde).
Future<bool> confirmarEliminar(BuildContext context, TipoCatalogo tipo, FichaCatalogo ficha) {
  return confirmarAccion(
    context,
    titulo: '¿Eliminar ${tipo.conArticulo}?',
    mensaje: '"${ficha.nombreComun}" dejará de verse en la app.',
    confirmar: 'Eliminar',
    icono: Icons.delete_outline,
    peligro: true,
  );
}
