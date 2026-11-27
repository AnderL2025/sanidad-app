import 'package:material_ui/material_ui.dart';
import '../theme/app_theme.dart';

enum TipoCatalogo { enfermedad, plaga, tratamiento }

/// Convierte el valor `tipo` que manda el backend ('ENFERMEDAD', 'PLAGA', 'TRATAMIENTO').
TipoCatalogo tipoDesdeApi(String t) => switch (t) {
      'PLAGA' => TipoCatalogo.plaga,
      'TRATAMIENTO' => TipoCatalogo.tratamiento,
      _ => TipoCatalogo.enfermedad,
    };

extension TipoCatalogoX on TipoCatalogo {
  String get titulo => switch (this) {
        TipoCatalogo.enfermedad => 'Enfermedades',
        TipoCatalogo.plaga => 'Plagas',
        TipoCatalogo.tratamiento => 'Tratamientos',
      };
  String get singular => switch (this) {
        TipoCatalogo.enfermedad => 'Enfermedad',
        TipoCatalogo.plaga => 'Plaga',
        TipoCatalogo.tratamiento => 'Tratamiento',
      };

  /// "Nueva enfermedad" / "Nuevo tratamiento".
  String get nuevo => this == TipoCatalogo.tratamiento ? 'Nuevo tratamiento' : 'Nueva ${singular.toLowerCase()}';

  /// Artículo + nombre en minúscula, para frases ("la plaga", "el tratamiento").
  String get conArticulo => this == TipoCatalogo.tratamiento ? 'el tratamiento' : 'la ${singular.toLowerCase()}';

  /// Segmento de la ruta del backend: `/catalogo/<ruta>`
  String get ruta => switch (this) {
        TipoCatalogo.enfermedad => 'enfermedades',
        TipoCatalogo.plaga => 'plagas',
        TipoCatalogo.tratamiento => 'tratamientos',
      };

  /// Valor del campo `tipo` en la BD.
  String get tipoApi => switch (this) {
        TipoCatalogo.enfermedad => 'ENFERMEDAD',
        TipoCatalogo.plaga => 'PLAGA',
        TipoCatalogo.tratamiento => 'TRATAMIENTO',
      };

  IconData get icon => switch (this) {
        TipoCatalogo.enfermedad => Icons.coronavirus_outlined,
        TipoCatalogo.plaga => Icons.bug_report_outlined,
        TipoCatalogo.tratamiento => Icons.medication_outlined,
      };

  Color get color => switch (this) {
        TipoCatalogo.enfermedad => AppColors.primaryLight,
        TipoCatalogo.plaga => AppColors.tertiary,
        TipoCatalogo.tratamiento => AppColors.secondaryDark,
      };

  /// Fondo suave del mismo tono (placeholders, chips).
  Color get colorSuave => switch (this) {
        TipoCatalogo.enfermedad => AppColors.primarySoft,
        TipoCatalogo.plaga => AppColors.tertiarySoft,
        TipoCatalogo.tratamiento => const Color(0xFFEAF6E7),
      };
}
