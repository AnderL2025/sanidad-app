import 'package:flutter/material.dart';
import '../models/condicion_ambiental.dart';
import '../theme/app_theme.dart';
import '../utils/fecha.dart';
import 'seccion_info.dart';

/// Última lectura de cada sensor del lote, tal como está en la base de datos, comparada
/// SOLO con el umbral configurado para ese sensor (umbral_min / umbral_max). Aquí no se
/// interpreta ni se estima riesgo: eso le corresponde al módulo de monitoreo ambiental.
class CondicionesCard extends StatelessWidget {
  final List<CondicionAmbiental> condiciones;
  const CondicionesCard({super.key, required this.condiciones});

  static const _orden = ['TEMPERATURA', 'HUMEDAD', 'PH', 'LUMINOSIDAD'];

  static String _nombre(String tipo) {
    switch (tipo) {
      case 'TEMPERATURA':
        return 'Temperatura';
      case 'HUMEDAD':
        return 'Humedad';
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
      case 'PH':
        return Icons.science_outlined;
      default:
        return Icons.sensors;
    }
  }

  static String _num(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

  @override
  Widget build(BuildContext context) {
    if (condiciones.isEmpty) return const SizedBox.shrink();
    final lista = [...condiciones]..sort((a, b) {
        int idx(String t) {
          final i = _orden.indexOf(t);
          return i < 0 ? 99 : i;
        }

        return idx(a.tipo).compareTo(idx(b.tipo));
      });
    return SeccionInfo(
      titulo: 'Sensores del lote',
      icono: Icons.sensors,
      hijo: Column(children: [
        for (final c in lista) Padding(padding: const EdgeInsets.only(bottom: 8), child: _fila(c)),
        const Align(
          alignment: Alignment.centerLeft,
          child: Text(
            'Última lectura registrada por cada sensor. Los umbrales los define el módulo de monitoreo ambiental.',
            style: TextStyle(fontSize: 11.5, color: AppColors.textMuted, height: 1.3),
          ),
        ),
      ]),
    );
  }

  Widget _fila(CondicionAmbiental c) {
    final v = c.ultimoValor;
    final sinUmbral = c.umbralMin == null && c.umbralMax == null;
    final fuera = v != null && ((c.umbralMin != null && v < c.umbralMin!) || (c.umbralMax != null && v > c.umbralMax!));
    final (etiqueta, fg, bg) = v == null
        ? ('Sin lectura', AppColors.textMuted, AppColors.surfaceTonal)
        : sinUmbral
            ? ('Sin umbral', AppColors.textMuted, AppColors.surfaceTonal)
            : fuera
                ? ('Fuera del umbral', AppColors.danger, AppColors.dangerSoft)
                : ('Dentro del umbral', AppColors.secondaryDark, AppColors.primarySoft);
    final u = c.unidad.isEmpty ? '' : ' ${c.unidad}';
    final umbral = sinUmbral
        ? null
        : 'Umbral: ${c.umbralMin == null ? '—' : _num(c.umbralMin!)} a ${c.umbralMax == null ? '—' : _num(c.umbralMax!)}$u';
    final fecha = c.fechaLectura == null ? 'Sin lecturas registradas' : 'Lectura del ${fechaCorta(c.fechaLectura)} (${haceCuanto(c.fechaLectura)})';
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
              Expanded(child: Text('${_nombre(c.tipo)}: ${v == null ? '—' : _num(v)}$u', style: const TextStyle(fontWeight: FontWeight.w800))),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)),
                child: Text(etiqueta, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: fg)),
              ),
            ]),
            const SizedBox(height: 3),
            if (umbral != null) Text(umbral, style: const TextStyle(fontSize: 12, color: AppColors.textMuted)),
            Text(fecha, style: const TextStyle(fontSize: 12, color: AppColors.textMuted)),
          ]),
        ),
      ]),
    );
  }
}
