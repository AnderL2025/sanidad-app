import 'package:flutter/material.dart';
import '../models/lote.dart';
import '../models/planta.dart';
import '../models/severidad.dart';
import '../services/sanidad_service.dart';
import '../theme/app_theme.dart';
import '../utils/agrupar_enfermedades.dart';
import '../utils/fecha.dart';
import '../utils/seguimiento.dart';
import '../widgets/nivel_badge.dart';
import '../widgets/seccion_info.dart';
import '../widgets/tarjeta_registro.dart';
import 'enfermedad_planta_screen.dart';

/// Seguimiento de una planta: cuándo conviene reinspeccionarla y, por cada enfermedad,
/// cómo ha evolucionado (primera y última detección, reapariciones y tiempo entre ellas).
/// Todo sale de los registros existentes; el estado general de la planta no interviene.
class SeguimientoPlantaScreen extends StatefulWidget {
  final Planta planta;
  final Lote lote;
  const SeguimientoPlantaScreen({super.key, required this.planta, required this.lote});

  @override
  State<SeguimientoPlantaScreen> createState() => _SeguimientoPlantaScreenState();
}

class _SeguimientoPlantaScreenState extends State<SeguimientoPlantaScreen> {
  final _service = SanidadService();
  late Future<List<ItemHistorial>> _future = _cargar();

  Future<List<ItemHistorial>> _cargar() => _datos();

  Future<List<ItemHistorial>> _datos() async =>
      ((await _service.obtenerHistorialPorPlanta(widget.planta.id)).map(ItemHistorial.deServidor).toList())
        ..sort((a, b) => (b.fecha ?? '').compareTo(a.fecha ?? ''));

  Future<void> _recargar() async {
    setState(() => _future = _cargar());
    try {
      await _future;
    } catch (_) {}
  }

  void _abrirFicha(GrupoEnfermedad g) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => EnfermedadPlantaScreen(
          nombre: g.nombre,
          codigo: g.codigo,
          cientifico: g.cientifico,
          nivel: g.nivel,
          codigoPlanta: widget.planta.codigoPlanta,
          tipo: g.tipo,
          registros: g.items,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Seguimiento · ${widget.planta.codigoPlanta}')),
      body: FutureBuilder<List<ItemHistorial>>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
          if (snap.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.wifi_off, size: 44, color: AppColors.textMuted),
                  const SizedBox(height: 12),
                  Text(snap.error.toString(), textAlign: TextAlign.center, style: const TextStyle(color: AppColors.danger)),
                  const SizedBox(height: 16),
                  OutlinedButton.icon(onPressed: _recargar, icon: const Icon(Icons.refresh), label: const Text('Reintentar')),
                ]),
              ),
            );
          }
          return RefreshIndicator(onRefresh: _recargar, child: _contenido(snap.data!));
        },
      ),
    );
  }

  Widget _contenido(List<ItemHistorial> items) {
    final grupos = agruparPorEnfermedad(items);
    final activas = items.where((i) => estadoActivo(i.estadoAfectacion)).toList();
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
      children: [
        Panel(
          child: Row(children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(color: AppColors.primarySoft, borderRadius: BorderRadius.circular(12)),
              child: const Icon(Icons.local_florist, color: AppColors.primary),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Planta ${widget.planta.codigoPlanta}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.primary)),
                Text('${widget.lote.nombreLote} · ${widget.lote.codigoLote}', style: const TextStyle(fontSize: 12.5, color: AppColors.textMuted)),
              ]),
            ),
          ]),
        ),
        if (items.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 40),
            child: Column(children: [
              Icon(Icons.verified_outlined, size: 48, color: AppColors.secondaryDark),
              SizedBox(height: 10),
              Text('Sin seguimiento pendiente', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              SizedBox(height: 4),
              Text('Esta planta no tiene registros.', textAlign: TextAlign.center, style: TextStyle(color: AppColors.textMuted)),
            ]),
          )
        else ...[
          _Estado(activas: activas, total: items.length),
          SeccionInfo(
            titulo: 'Seguimiento por enfermedad y plaga',
            icono: Icons.track_changes,
            hijo: Column(children: [
              for (final g in grupos) Padding(padding: const EdgeInsets.only(bottom: 12), child: _Evolucion(grupo: g, onFicha: () => _abrirFicha(g))),
            ]),
          ),
          const SeccionInfo(
            titulo: 'Próximamente',
            icono: Icons.upcoming_outlined,
            hijo: Panel(
              fondo: AppColors.surfaceTonal,
              borde: AppColors.surfaceTonal,
              child: Text(
                'Registrar desde la app los tratamientos aplicados y cada reinspección con su resultado (mejoró, sin cambios, empeoró, controlada o descartada). La fecha de la próxima reinspección la planifica el docente en el ERP.',
                style: TextStyle(fontSize: 12.5, height: 1.4),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _Estado extends StatelessWidget {
  final List<ItemHistorial> activas;
  final int total;
  const _Estado({required this.activas, required this.total});

  @override
  Widget build(BuildContext context) {
    final hay = activas.isNotEmpty;
    final sinTratar = activas.where((i) => i.estadoAfectacion == 'ABIERTA').length;
    final enSeg = activas.length - sinTratar;
    final (fg, bg, borde, icono) = hay
        ? (const Color(0xFF92400E), const Color(0xFFFFFBEB), const Color(0xFFFCD34D), Icons.notification_important_outlined)
        : (AppColors.primaryLight, AppColors.primarySoft, AppColors.primarySoft, Icons.task_alt);
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Panel(
        fondo: bg,
        borde: borde,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(icono, color: fg),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                hay ? '${activas.length} ${activas.length == 1 ? 'afectación activa' : 'afectaciones activas'}' : 'Todo controlado',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: fg),
              ),
            ),
          ]),
          const SizedBox(height: 8),
          if (hay) ...[
            if (sinTratar > 0) Text('$sinTratar sin tratar', style: const TextStyle(fontWeight: FontWeight.w700)),
            if (enSeg > 0) Text('$enSeg en seguimiento', style: const TextStyle(fontWeight: FontWeight.w700)),
          ] else
            Text('Las $total ${total == 1 ? 'detección está resuelta' : 'detecciones están resueltas'} (controladas o descartadas).', style: const TextStyle(fontSize: 13)),
          const SizedBox(height: 8),
          const Text(
            'El estado lo calcula el sistema a partir de los tratamientos y reinspecciones registrados. La fecha de la próxima reinspección la define el ERP.',
            style: TextStyle(fontSize: 12, color: AppColors.textMuted, height: 1.35),
          ),
        ]),
      ),
    );
  }
}

/// Evolución de una enfermedad en la planta: detecciones, reapariciones e intervalos.
class _Evolucion extends StatelessWidget {
  final GrupoEnfermedad grupo;
  final VoidCallback onFicha;
  const _Evolucion({required this.grupo, required this.onFicha});

  @override
  Widget build(BuildContext context) {
    final g = grupo;
    final n = g.items.length;
    final primera = g.items.last.fecha;
    final ultima = g.items.first.fecha;
    final (fg, bg) = g.nivel != null && g.nivel!.isNotEmpty ? NivelBadge.colores(g.nivel!) : (AppColors.danger, AppColors.dangerSoft);
    // Intervalos entre detecciones consecutivas, de la más antigua a la más reciente.
    final intervalos = <(String, String, int)>[
      for (var k = n - 1; k > 0; k--) (g.items[k].fecha ?? '', g.items[k - 1].fecha ?? '', diasEntre(g.items[k].fecha, g.items[k - 1].fecha)),
    ];
    return Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10)),
            child: Icon(Icons.coronavirus_outlined, color: fg, size: 22),
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(g.nombre, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: AppColors.primary))),
          if (g.nivel != null && g.nivel!.isNotEmpty) NivelBadge(g.nivel!),
        ]),
        const SizedBox(height: 12),
        _Dato('Detecciones', '$n'),
        _Dato('Primera vez', fechaCorta(primera)),
        _Dato('Última vez', '${fechaCorta(ultima)} (${haceCuanto(ultima)})'),
        if (n > 1) _Dato('Reapariciones', '${n - 1}'),
        _Dato('Estado actual', etiquetaEstadoAfectacion(g.items.first.estadoAfectacion)),
        if (g.items.first.severidad != null) _Dato('Severidad', Severidad.deClave(g.items.first.severidad)?.etiqueta ?? g.items.first.severidad!),
        _Dato('Tratamientos', '${g.items.fold<int>(0, (a, i) => a + i.tratamientos)}'),
        if (intervalos.isNotEmpty) ...[
          const SizedBox(height: 10),
          const Text('Tiempo entre detecciones', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.textMuted)),
          const SizedBox(height: 6),
          for (final (desde, hasta, dias) in intervalos)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(children: [
                const Icon(Icons.subdirectory_arrow_right, size: 16, color: AppColors.textMuted),
                const SizedBox(width: 6),
                Expanded(
                  child: Text('${fechaCorta(desde)} → ${fechaCorta(hasta)} · ${_duracion(dias)}', style: const TextStyle(fontSize: 12.5)),
                ),
              ]),
            ),
        ],
        const SizedBox(height: 6),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(onPressed: onFicha, icon: const Icon(Icons.menu_book_outlined, size: 18), label: const Text('Ver ficha')),
        ),
      ]),
    );
  }

  static String _duracion(int dias) {
    if (dias < 60) return '$dias ${dias == 1 ? 'día' : 'días'}';
    final m = dias ~/ 30;
    if (m < 24) return '$m meses ($dias días)';
    final a = dias ~/ 365;
    return '$a ${a == 1 ? 'año' : 'años'} ($dias días)';
  }
}

class _Dato extends StatelessWidget {
  final String etiqueta;
  final String valor;
  const _Dato(this.etiqueta, this.valor);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 110, child: Text(etiqueta, style: const TextStyle(fontSize: 13, color: AppColors.textMuted))),
          Expanded(child: Text(valor, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700))),
        ]),
      );
}
