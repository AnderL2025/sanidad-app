import 'package:flutter/material.dart';
import '../models/tipo_catalogo.dart';
import '../services/catalogo_service.dart';
import '../theme/app_theme.dart';

/// Confirma antes de eliminar una ficha del catálogo. Devuelve true si el usuario acepta.
Future<bool> confirmarEliminar(BuildContext context, TipoCatalogo tipo, FichaCatalogo ficha) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (_) => AlertDialog(
      icon: const Icon(Icons.delete_outline, color: AppColors.danger, size: 32),
      title: Text('¿Eliminar ${tipo.conArticulo}?'),
      content: Text(
        '"${ficha.nombreComun}" dejará de mostrarse y de poder elegirse al registrar afectaciones.\n\n'
        'Los registros históricos se conservan y podrás restaurarla cuando quieras.',
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Eliminar'),
        ),
      ],
    ),
  );
  return r == true;
}
