import '../widgets/estado_planta_chip.dart';
import '../utils/planta.dart';
import 'package:material_ui/material_ui.dart';
import '../models/lote.dart';
import '../models/planta.dart';
import '../services/cambios.dart';
import '../services/sanidad_service.dart';
import '../theme/app_theme.dart';
import '../widgets/error_reintentar.dart';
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
    setState(() {
      _future = _service.obtenerPlantasPorLote(widget.lote.id);
    });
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
                child: Text('Paso 2 de 3 · Elige la planta afectada',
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
                  return ErrorReintentar(error: snap.error, onReintentar: _recargar);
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
                      child: Text('${visibles.length} ${visibles.length == 1 ? 'planta' : 'plantas'} · $ayudaFilaColumna',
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
                              separatorBuilder: (_, _) => const SizedBox(height: 10),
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

  @override
  Widget build(BuildContext context) {
    final estado = planta.estadoDeSanidad;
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
                  decoration: BoxDecoration(color: estado.fondo, borderRadius: BorderRadius.circular(12)),
                  child: Icon(Icons.local_florist, color: estado.color),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(etiquetaPlantaCorta(planta.codigoPlanta), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: AppColors.primary)),
                      Text(planta.codigoPlanta, style: const TextStyle(fontSize: 11.5, color: AppColors.textMuted)),
                    ],
                  ),
                ),
                Flexible(child: EstadoPlantaChip(estado)),
              ]),
              const SizedBox(height: 10),
              Row(children: [
                Icon(tieneRegistros ? Icons.fact_check_outlined : Icons.check_circle_outline, size: 15, color: AppColors.textMuted),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    tieneRegistros
                        ? '$totalAfectaciones ${totalAfectaciones == 1 ? 'registro' : 'registros'} · último ${haceCuanto(ultimo)}'
                        : 'Sin registros',
                    style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
                  ),
                ),
                // Flexible: con la letra al 200 % el botón ocupaba 380 px y desbordaba la fila.
                Flexible(child: TextButton(
                    onPressed: onHistorial,
                    style: TextButton.styleFrom(minimumSize: const Size(48, 48), padding: const EdgeInsets.symmetric(horizontal: 8)),
                    child: const Text('Ver historial', textAlign: TextAlign.center),
                  )),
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
