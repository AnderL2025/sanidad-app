import 'package:flutter/material.dart';
import '../models/tipo_catalogo.dart';
import '../services/catalogo_service.dart';
import '../theme/app_theme.dart';

/// Pide confirmación antes de cualquier acción (guardar, crear, quitar, etc.).
/// Devuelve true solo si el usuario acepta.
Future<bool> confirmarAccion(
  BuildContext context, {
  required String titulo,
  required String mensaje,
  String confirmar = 'Sí, guardar',
  IconData icono = Icons.help_outline,
  bool peligro = false,
}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (_) => AlertDialog(
      icon: Icon(icono, color: peligro ? AppColors.danger : AppColors.primary, size: 32),
      title: Text(titulo, textAlign: TextAlign.center),
      content: Text(mensaje),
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

/// Confirma antes de eliminar una ficha del catálogo. En la BD queda INACTIVA (no se pierde).
Future<bool> confirmarEliminar(BuildContext context, TipoCatalogo tipo, FichaCatalogo ficha) {
  return confirmarAccion(
    context,
    titulo: '¿Seguro que deseas eliminar ${tipo.conArticulo}?',
    mensaje: '"${ficha.nombreComun}" dejará de verse en la aplicación (en la base de datos queda como inactiva). Esta acción no se puede deshacer desde la app.',
    confirmar: 'Sí, eliminar',
    icono: Icons.delete_outline,
    peligro: true,
  );
}
