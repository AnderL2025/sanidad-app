import 'package:flutter/material.dart';
import '../models/lote.dart';
import '../models/planta.dart';
import '../services/cambios.dart';
import '../services/sanidad_service.dart';
import '../theme/app_theme.dart';
import '../utils/fecha.dart';
import 'planta_detalle_screen.dart';
import 'registrar_afectacion_screen.dart';

/// Paso 2 del registro: elegir la planta afectada dentro del lote.
class SeleccionarPlantaScreen extends StatefulWidget {
  final Lote lote;
  const SeleccionarPlantaScreen({super.key, required this.lote});

  @override
  State<SeleccionarPlantaScreen> createState() => _SeleccionarPlantaScreenState();
}

class _SeleccionarPlantaScreenState extends State<SeleccionarPlantaScreen> {
  final _service = SanidadService();
  late Future<List<Planta>> _future = _service.obtenerPlantasPorLote(widget.lote.id);
  String _q = '';

  @override
  void initState() {
    super.initState();
    cambiosDeDatos.addListener(_alCambiarDatos);
  }

  @override
  void dispose() {
    cambiosDeDatos.removeListener(_alCambiarDatos);
    super.dispose();
  }

  void _alCambiarDatos() {
    if (mounted) _recargar();
  }

  Future<void> _recargar() async {
    setState(() => _future = _service.obtenerPlantasPorLote(widget.lote.id));
    try {
      await _future;
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.lote.nombreLote)),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            color: AppColors.primarySoft,
            child: Row(children: [
              const Icon(Icons.info_outline, size: 16, color: AppColors.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text('Paso 2 de 3 · Elige la planta afectada de ${widget.lote.codigoLote}',
                    style: const TextStyle(fontSize: 12.5, color: AppColors.primary, fontWeight: FontWeight.w600)),
              ),
            ]),
          ),
          Expanded(
            child: FutureBuilder<List<Planta>>(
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
                final plantas = snap.data!;
                if (plantas.isEmpty) {
                  return const Center(
                    child: Padding(
                      padding: EdgeInsets.all(40),
                      child: Text('Este lote no tiene plantas registradas.', style: TextStyle(color: AppColors.textMuted)),
                    ),
                  );
                }
                final q = _q.trim().toLowerCase();
                final visibles = q.isEmpty ? plantas : plantas.where((p) => p.codigoPlanta.toLowerCase().contains(q)).toList();
                return Column(children: [
                  if (plantas.length > 6)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                      child: TextField(
                        onChanged: (v) => setState(() => _q = v),
                        decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Buscar planta por código'),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 12, 16, 0),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text('${visibles.length} ${visibles.length == 1 ? 'planta' : 'plantas'}',
                          style: const TextStyle(fontSize: 12.5, color: AppColors.textMuted, fontWeight: FontWeight.w600)),
                    ),
                  ),
                  Expanded(
                    child: RefreshIndicator(
                      onRefresh: _recargar,
                      child: visibles.isEmpty
                          ? ListView(children: const [
                              Padding(
                                padding: EdgeInsets.all(40),
                                child: Center(child: Text('Ninguna planta coincide.', style: TextStyle(color: AppColors.textMuted))),
                              )
                            ])
                          : ListView.separated(
                              physics: const AlwaysScrollableScrollPhysics(),
                              padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
                              itemCount: visibles.length,
                              separatorBuilder: (_, __) => const SizedBox(height: 10),
                              itemBuilder: (_, i) => _TarjetaPlanta(
                                planta: visibles[i],
                                onTap: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(builder: (_) => RegistrarAfectacionScreen(lote: widget.lote, planta: visibles[i])),
                                ),
                                onHistorial: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => PlantaDetalleScreen(planta: visibles[i], lote: widget.lote),
                                  ),
                                ),
                              ),
                            ),
                    ),
                  ),
                ]);
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _TarjetaPlanta extends StatelessWidget {
  final Planta planta;
  final VoidCallback onTap;
  final VoidCallback onHistorial;
  const _TarjetaPlanta({required this.planta, required this.onTap, required this.onHistorial});

  static (Color, Color, String) _estilo(String estado) {
    switch (estado) {
      case 'ENFERMA':
        return (AppColors.danger, AppColors.dangerSoft, 'Enferma');
      case 'EN_PRODUCCION':
        return (AppColors.secondaryDark, AppColors.primarySoft, 'En producción');
      case 'INACTIVA':
        return (AppColors.textMuted, AppColors.surfaceTonal, 'Inactiva');
      default:
        return (AppColors.primaryLight, AppColors.primarySoft, 'Activa');
    }
  }

  @override
  Widget build(BuildContext context) {
    final (fg, bg, etiqueta) = _estilo(planta.estadoPlanta);
    final totalAfectaciones = planta.totalRegistros + planta.totalPlagas;
    final tieneRegistros = totalAfectaciones > 0;
    final ultimo = [planta.ultimoRegistro, planta.ultimaPlaga].whereType<String>().fold<String?>(null, (a, b) => a == null || b.compareTo(a) > 0 ? b : a);
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.border)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
                  child: Icon(Icons.local_florist, color: fg),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(planta.codigoPlanta, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: AppColors.primary)),
                      if (planta.fechaSiembra != null)
                        Text('Sembrada el ${fechaCorta(planta.fechaSiembra)}', style: const TextStyle(fontSize: 12, color: AppColors.textMuted)),
                    ],
                  ),
                ),
                Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)),
                    child: Text(etiqueta, style: TextStyle(fontSize: 11, color: fg, fontWeight: FontWeight.w700)),
                  ),
                  // El estado general no cambia al registrar; esta marca sale de los registros reales.
                  if (tieneRegistros) ...[
                    const SizedBox(height: 4),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(color: const Color(0xFFFEF3C7), borderRadius: BorderRadius.circular(8)),
                      child: const Text('Con afectaciones', style: TextStyle(fontSize: 10.5, color: Color(0xFF92400E), fontWeight: FontWeight.w700)),
                    ),
                  ],
                ]),
              ]),
              const SizedBox(height: 10),
              Row(children: [
                Icon(tieneRegistros ? Icons.fact_check_outlined : Icons.check_circle_outline, size: 15, color: AppColors.textMuted),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    tieneRegistros
                        ? '$totalAfectaciones ${totalAfectaciones == 1 ? 'registro' : 'registros'} · último ${haceCuanto(ultimo)}'
                        : (planta.estadoPlanta == 'ENFERMA' ? 'Marcada como enferma, sin registros' : 'Sin registros'),
                    style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
                  ),
                ),
                TextButton(
                    onPressed: onHistorial,
                    style: TextButton.styleFrom(visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 8)),
                    child: const Text('Ver historial'),
                  ),
              ]),
              const SizedBox(height: 4),
              SizedBox(
                width: double.infinity,
                child: FilledButton.tonalIcon(
                  onPressed: onTap,
                  icon: const Icon(Icons.add_circle_outline, size: 18),
                  label: const Text('Registrar afectación'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
