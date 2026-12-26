import 'package:material_ui/material_ui.dart';

/// Paleta GuanáSmart (tablero de diseño del proyecto) para el módulo Sanidad.
/// Primary, Secondary, Tertiary y Neutral son los hex del tablero; el resto
/// son derivados (tintes suaves, bordes, estados).
class AppColors {
  AppColors._();

  // --- Del tablero ---
  static const primary = Color(0xFF1B4332); // verde oscuro
  static const secondary = Color(0xFF74C365); // verde claro
  static const tertiary = Color(0xFF5A302F); // marrón
  static const background = Color(0xFFF8F9FA); // neutral

  // --- Derivados ---
  static const primaryLight = Color(0xFF2D6A4F);
  static const primarySoft = Color(0xFFEFF6F1);
  static const secondaryMid = Color(0xFF58AD4B);
  static const secondaryDark = Color(0xFF3E8E3A);
  static const tertiaryLight = Color(0xFF7B4B49);
  static const tertiarySoft = Color(0xFFF4EBEA);
  static const surfaceTonal = Color(0xFFECEEEF);
  static const border = Color(0xFFE5E7EB);
  static const textMuted = Color(0xFF6B7280);
  static const danger = Color(0xFFB91C1C);
  static const dangerSoft = Color(0xFFFEF2F2);
}

/// Esquinas y sombra de las tarjetas. Ronda final: en el inicio convivían 14, 16 y 22 y unas tarjetas tenían sombra
/// y otras no. Las tarjetas usan [tarjeta]; las casillas y cifras dentro de una pantalla, [casilla].
class AppForma {
  AppForma._();

  static const double tarjeta = 16;
  static const double casilla = 12;

  /// Sombra suave y corta, teñida del verde principal: separa la tarjeta del fondo sin ensuciarla.
  static const sombra = [BoxShadow(color: Color(0x141B4332), blurRadius: 14, offset: Offset(0, 4))];
}

ThemeData buildAppTheme() {
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(12));
  return ThemeData(
    useMaterial3: true,
    fontFamily: 'Inter',
    scaffoldBackgroundColor: AppColors.background,
    colorScheme: ColorScheme.fromSeed(
      seedColor: AppColors.primary,
      primary: AppColors.primary,
      secondary: AppColors.secondary,
      tertiary: AppColors.tertiary,
      error: AppColors.danger,
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        minimumSize: const Size.fromHeight(52),
        shape: shape,
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: AppColors.primary,
        side: const BorderSide(color: AppColors.primary),
        shape: shape,
        textStyle: const TextStyle(fontWeight: FontWeight.w600),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFFD1D5DB)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: AppColors.primary, width: 2),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: AppColors.danger, width: 1.5),
      ),
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: AppColors.primary,
      foregroundColor: Colors.white,
      elevation: 0,
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: AppColors.primary,
      linearTrackColor: AppColors.surfaceTonal,
    ),
    chipTheme: ChipThemeData(
      backgroundColor: AppColors.surfaceTonal,
      selectedColor: AppColors.secondary,
      // Texto de los chips en verde oscuro: sobre el verde claro seleccionado el tono por defecto no llegaba a 4,5:1.
      labelStyle: const TextStyle(color: AppColors.primary),
      shape: shape,
    ),
  );
}
