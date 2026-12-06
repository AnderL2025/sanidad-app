import 'package:material_ui/material_ui.dart';
import '../theme/app_theme.dart';

/// Estado de una planta según sus afectaciones. No es el `estado_planta` del ERP, que no se muestra.
enum EstadoSanidad {
  sana('Sana', AppColors.secondaryDark, AppColors.primarySoft, Icons.verified_outlined),
  porTratar('Por tratar', AppColors.danger, AppColors.dangerSoft, Icons.warning_amber_rounded),
  enSeguimiento('En seguimiento', Color(0xFF92400E), Color(0xFFFEF3C7), Icons.track_changes),
  resuelta('Resuelta', AppColors.secondaryDark, AppColors.primarySoft, Icons.task_alt);

  const EstadoSanidad(this.etiqueta, this.color, this.fondo, this.icono);
  final String etiqueta;
  final Color color;
  final Color fondo;
  final IconData icono;
}

/// Única regla del estado de una planta, a partir de lo que calcula la vista del servidor.
EstadoSanidad estadoSanidad({required int abiertas, required int enSeguimiento, required int total}) {
  if (abiertas > 0) return EstadoSanidad.porTratar;
  if (enSeguimiento > 0) return EstadoSanidad.enSeguimiento;
  return total > 0 ? EstadoSanidad.resuelta : EstadoSanidad.sana;
}

/// COLOR-01: el estado de UNA afectación con los mismos colores que el de la planta (antes la tarjeta del historial
/// pintaba «En seguimiento» de azul y «Por tratar» de ámbar). Null si es otro (p. ej. ANULADA).
EstadoSanidad? estadoDeAfectacion(String? e) => switch (e) {
      'ABIERTA' => EstadoSanidad.porTratar,
      'EN_SEGUIMIENTO' => EstadoSanidad.enSeguimiento,
      'RESUELTA' => EstadoSanidad.resuelta,
      _ => null,
    };

/// La misma regla desde los estados de cada afectación (ABIERTA, EN_SEGUIMIENTO, RESUELTA).
EstadoSanidad estadoDesdeAfectaciones(Iterable<String?> estados) => estadoSanidad(
      abiertas: estados.where((e) => e == 'ABIERTA').length,
      enSeguimiento: estados.where((e) => e == 'EN_SEGUIMIENTO').length,
      total: estados.length,
    );
