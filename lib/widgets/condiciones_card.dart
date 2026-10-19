import 'package:flutter/material.dart';
import '../models/condicion_ambiental.dart';
import '../theme/app_theme.dart';
import '../utils/fecha.dart';
import 'seccion_info.dart';

/// Última lectura de los sensores del lote comparada con los rangos de la base de
/// conocimientos del proyecto (06_SENSORES): temperatura óptima 25–28 °C y humedad
/// relativa 65–80 % (por encima de 80 % sostenida sube el riesgo de alternariosis y
/// antracnosis). Es solo una referencia: los sensores no confirman una enfermedad.
class CondicionesCard extends StatelessWidget {
  final List<CondicionAmbiental> condiciones;
  const CondicionesCard({super.key, required this.condiciones});

  static (String, Color, Color, String) evaluar(CondicionAmbiental c) {
    const ok = (AppColors.secondaryDark, AppColors.primarySoft);
    const medio = (Color(0xFF92400E), Color(0xFFFEF3C7));
    const mal = (AppColors.danger, AppColors.dangerSoft);
    final v = c.ultimoValor;
    if (v == null) return ('Sin lectura', AppColors.textMuted, AppColors.surfaceTonal, 'Este sensor aún no tiene lecturas.');
    final min = c.umbralMin ?? 20;
    final max = c.umbralMax ?? 35;
    if (c.tipo == 'TEMPERATURA') {
      if (v < min || v > max) return ('Crítica', mal.$1, mal.$2, 'Fuera del umbral del sistema (${min.toStringAsFixed(0)}–${max.toStringAsFixed(0)} °C). Se recomienda una inspección preventiva.');
      if (v >= 25 && v <= 28) return ('Favorable', ok.$1, ok.$2, 'Dentro del rango óptimo del cultivo (25–28 °C).');
      return ('Aceptable', medio.$1, medio.$2, v > 28 ? 'Sobre el óptimo (25–28 °C); con humedad alta puede favorecer afectaciones.' : 'Bajo el óptimo (25–28 °C); puede frenar el crecimiento.');
    }
    if (c.tipo == 'HUMEDAD') {
      if (v > 85) return ('Crítica', mal.$1, mal.$2, 'Humedad muy alta: riesgo elevado de enfermedades fungosas como alternariosis y antracnosis.');
      if (v > 80) return ('Desfavorable', mal.$1, mal.$2, 'Sobre 80 %: si se mantiene varios días sube el riesgo de alternariosis y antracnosis. Aumenta el monitoreo.');
      if (v >= 65) return ('Favorable', ok.$1, ok.$2, 'Dentro del rango habitual del cultivo (65–80 %).');
      return ('Aceptable', medio.$1, medio.$2, 'Humedad baja; si se prolonga puede afectar el desarrollo normal.');
    }
    // PH, luminosidad, etc.: aún no hay rangos validados en la base de conocimientos.
    if (v < min || v > max) return ('Fuera de umbral', mal.$1, mal.$2, 'Fuera del umbral configurado (${min.toStringAsFixed(0)}–${max.toStringAsFixed(0)}).');
    return ('En umbral', ok.$1, ok.$2, 'Dentro del umbral configurado para este sensor.');
  }

  static String _nombre(String tipo) {
    switch (tipo) {
      case 'TEMPERATURA':
        return 'Temperatura';
      case 'HUMEDAD':
        return 'Humedad relativa';
      case 'PH':
        return 'pH';
      case 'LUMINOSIDAD':
        return 'Luminosidad';
      default:
        return tipo.isEmpty ? 'Sensor' : tipo[0] + tipo.substring(1).toLowerCase();
    }
  }

  static IconData _icono(String tipo) {
    switch (tipo) {
      case 'TEMPERATURA':
        return Icons.thermostat;
      case 'HUMEDAD':
        return Icons.water_drop_outlined;
      case 'LUMINOSIDAD':
        return Icons.wb_sunny_outlined;
      default:
        return Icons.sensors;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (condiciones.isEmpty) return const SizedBox.shrink();
    return SeccionInfo(
      titulo: 'Condiciones ambientales',
      icono: Icons.cloud_outlined,
      hijo: Column(children: [
        for (final c in condiciones)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _fila(c),
          ),
        const Text(
          'Referencia de la base de conocimientos. Los sensores no confirman una enfermedad: sirven de apoyo para decidir cuándo inspeccionar.',
          style: TextStyle(fontSize: 11.5, color: AppColors.textMuted, height: 1.3),
        ),
      ]),
    );
  }

  Widget _fila(CondicionAmbiental c) {
    final (etiqueta, fg, bg, nota) = evaluar(c);
    final valor = c.ultimoValor == null ? '—' : '${c.ultimoValor!.toStringAsFixed(1)} ${c.unidad}';
    final fecha = c.fechaLectura == null ? '' : ' · lectura ${haceCuanto(c.fechaLectura)}';
    return Panel(
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10)),
          child: Icon(_icono(c.tipo), color: fg, size: 22),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text('${_nombre(c.tipo)}: $valor', style: const TextStyle(fontWeight: FontWeight.w800))),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)),
                child: Text(etiqueta, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: fg)),
              ),
            ]),
            const SizedBox(height: 3),
            Text('$nota$fecha', style: const TextStyle(fontSize: 12, color: AppColors.textMuted, height: 1.3)),
          ]),
        ),
      ]),
    );
  }
}
