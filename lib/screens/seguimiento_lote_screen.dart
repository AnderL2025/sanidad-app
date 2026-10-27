import 'package:flutter/material.dart';
import '../models/afectacion_enfermedad.dart';
import '../models/lote.dart';
import '../models/planta.dart';
import '../services/sanidad_service.dart';
import '../theme/app_theme.dart';
import '../utils/fecha.dart';
import '../utils/orden.dart';
import '../utils/seguimiento.dart';
import '../widgets/nivel_badge.dart';
import 'seguimiento_planta_screen.dart';

/// Seguimiento de un lote: las plantas con afectaciones, primero las que tienen algo activo
/// (sin tratar antes que en seguimiento). El estado lo calcula el servidor; las fechas de
/// reinspección las planifica el docente en el ERP.
class SeguimientoLoteScreen extends StatefulWidget {
  final Lote lote;
  const SeguimientoLoteScreen({super.key, required this.lote});

  @override
  State<SeguimientoLoteScreen> createState() => _SeguimientoLoteScreenState();
}

class _Datos {
  _Datos(this.plantas, this.registros);
  final List<Planta> plantas;
  final List<AfectacionEnfermedad> registros;
}

class _Fila {
  _Fila(this.planta, this.registros);
  final Planta planta;
  final List<AfectacionEnfermedad> registros; // del más reciente al más antiguo

  int get sinTratar => registros.where((r) => r.estado == 'ABIERTA').length;
  int get enSeguimiento => registros.where((r) => r.estado == 'EN_SEGUIMIENTO').length;
  int get activas => sinTratar + enSeguimiento;
  String? get ultima => registros.first.fechaDeteccion;
}

class _SeguimientoLoteScreenState extends State<SeguimientoLoteScreen> {
  final _service = SanidadService();
  late Future<_Datos> _future = _cargar();

  Future<_Datos> _cargar() async {
    final r = await Future.wait([
      _service.obtenerPlantasPorLote(widget.lote.id),
      _service.obtenerHistorialPorLote(widget.lote.id),
    ]);
    return _Datos(r[0] as List<Planta>, r[1] as List<AfectacionEnfermedad>);
  }

  Future<void> _recargar() async {
    setState(() => _future = _cargar());
    try {
      await _future;
    } catch (_) {}
  }

  void _abrir(Planta p) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => SeguimientoPlantaScreen(planta: p, lote: widget.lote))).then((_) => _recargar());
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Seguimiento · ${widget.lote.nombreLote}')),
      body: FutureBuilder<_Datos>(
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

  Widget _contenido(_Datos d) {
    final porPlanta = <int, List<AfectacionEnfermedad>>{};
    for (final r in d.registros) {
      if (r.plantaId != null) (porPlanta[r.plantaId!] ??= []).add(r);
    }
    final filas = <_Fila>[];
    for (final p in d.plantas) {
      final regs = porPlanta[p.id];
      if (regs == null || regs.isEmpty) continue;
      regs.sort((a, b) => (b.fechaDeteccion ?? '').compareTo(a.fechaDeteccion ?? ''));
      filas.add(_Fila(p, regs));
    }
    // Más urgente primero: con afectaciones sin tratar, luego en seguimiento, luego las resueltas.
    filas.sort((a, b) {
      var c = b.sinTratar.compareTo(a.sinTratar);
      if (c != 0) return c;
      c = b.enSeguimiento.compareTo(a.enSeguimiento);
      if (c != 0) return c;
      return compararNatural(a.planta.codigoPlanta, b.planta.codigoPlanta);
    });
    final sinTratar = filas.where((f) => f.sinTratar > 0).length;
    final enSeg = filas.where((f) => f.sinTratar == 0 && f.enSeguimiento > 0).length;
    final resueltas = filas.length - sinTratar - enSeg;
    final sinRegistros = d.plantas.length - filas.length;

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            gradient: const LinearGradient(colors: [AppColors.primary, AppColors.primaryLight], begin: Alignment.topLeft, end: Alignment.bottomRight),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Plantas con registros', style: TextStyle(color: Colors.white.withAlpha(215), fontSize: 12.5)),
            const SizedBox(height: 10),
            Row(children: [
              _Cifra('$sinTratar', 'Con algo sin tratar'),
              _Cifra('$enSeg', 'En seguimiento'),
              _Cifra('$resueltas', 'Resueltas'),
            ]),
          ]),
        ),
        const SizedBox(height: 8),
        const Padding(
          padding: EdgeInsets.fromLTRB(2, 6, 2, 8),
          child: Text(
            'El estado de cada afectación lo calcula el sistema; la fecha de la próxima reinspección la planifica el docente en el ERP.',
            style: TextStyle(fontSize: 12, color: AppColors.textMuted),
          ),
        ),
        if (filas.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 40),
            child: Column(children: [
              Icon(Icons.verified_outlined, size: 48, color: AppColors.secondaryDark),
              SizedBox(height: 10),
              Text('Nada que seguir en este lote', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              SizedBox(height: 4),
              Text('Ninguna planta tiene registros.', textAlign: TextAlign.center, style: TextStyle(color: AppColors.textMuted)),
            ]),
          ),
        for (final f in filas)
          Padding(padding: const EdgeInsets.only(bottom: 10), child: _TarjetaSeguimiento(fila: f, onTap: () => _abrir(f.planta))),
        if (filas.isNotEmpty && sinRegistros > 0)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              '$sinRegistros ${sinRegistros == 1 ? 'planta sin registros no requiere' : 'plantas sin registros no requieren'} seguimiento.',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12.5, color: AppColors.textMuted),
            ),
          ),
      ],
    );
  }
}

class _Cifra extends StatelessWidget {
  final String valor;
  final String etiqueta;
  const _Cifra(this.valor, this.etiqueta);

  @override
  Widget build(BuildContext context) => Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(valor, style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w800, height: 1.1)),
          Text(etiqueta, style: TextStyle(color: Colors.white.withAlpha(215), fontSize: 12)),
        ]),
      );
}

class _TarjetaSeguimiento extends StatelessWidget {
  final _Fila fila;
  final VoidCallback onTap;
  const _TarjetaSeguimiento({required this.fila, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final (fg, bg, texto) = fila.sinTratar > 0
        ? (AppColors.danger, AppColors.dangerSoft, '${fila.sinTratar} sin tratar')
        : fila.enSeguimiento > 0
            ? (const Color(0xFF92400E), const Color(0xFFFEF3C7), '${fila.enSeguimiento} en seguimiento')
            : (AppColors.secondaryDark, AppColors.primarySoft, 'Resuelta');
    // Enfermedades y plagas distintas de la planta, de la más grave a la más leve.
    final vistos = <String, AfectacionEnfermedad>{};
    for (final x in fila.registros) {
      vistos.putIfAbsent('${x.tipo.clave}:${x.enfermedadId ?? x.enfermedad ?? '?'}', () => x);
    }
    final enfs = vistos.values.toList()..sort((a, b) => rangoNivel(a.nivelImportancia).compareTo(rangoNivel(b.nivelImportancia)));
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.border)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
                child: Icon(Icons.local_florist, color: fg),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Planta ${fila.planta.codigoPlanta}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.primary)),
                  Text('Última detección: ${fechaCorta(fila.ultima)} (${haceCuanto(fila.ultima)})', style: const TextStyle(fontSize: 12.5, color: AppColors.textMuted)),
                ]),
              ),
              const Icon(Icons.chevron_right, color: AppColors.textMuted),
            ]),
            const SizedBox(height: 10),
            Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(estadoActivo(fila.registros.first.estado) ? Icons.track_changes : Icons.task_alt, size: 13, color: fg),
                  const SizedBox(width: 4),
                  Text(texto, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: fg)),
                ]),
              ),
              for (final e in enfs.take(3))
                Builder(builder: (_) {
                  final (efg, ebg) = e.nivelImportancia != null && e.nivelImportancia!.isNotEmpty
                      ? NivelBadge.colores(e.nivelImportancia!)
                      : (AppColors.textMuted, AppColors.surfaceTonal);
                  return Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(color: ebg, borderRadius: BorderRadius.circular(8)),
                    child: Text(e.enfermedad ?? 'No identificada', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: efg)),
                  );
                }),
              if (enfs.length > 3) Text('+${enfs.length - 3}', style: const TextStyle(fontSize: 12, color: AppColors.textMuted, fontWeight: FontWeight.w700)),
            ]),
          ]),
        ),
      ),
    );
  }
}
