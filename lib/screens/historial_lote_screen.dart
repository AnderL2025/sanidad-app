import '../theme/app_theme.dart';
import 'package:flutter/material.dart';
import '../models/lote.dart';
import '../models/afectacion_enfermedad.dart';
import '../services/sanidad_service.dart';
import '../widgets/estado_async.dart';
import 'historial_planta_screen.dart';

class HistorialLoteScreen extends StatefulWidget {
  final Lote lote;
  const HistorialLoteScreen({super.key, required this.lote});

  @override
  State<HistorialLoteScreen> createState() => _HistorialLoteScreenState();
}

class _HistorialLoteScreenState extends State<HistorialLoteScreen> {
  final _service = SanidadService();
  late Future<List<AfectacionEnfermedad>> _future;

  @override
  void initState() {
    super.initState();
    _future = _service.obtenerEnfermedadesPorLote(widget.lote.id);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Historial · ${widget.lote.nombreLote}')),
      body: RefreshIndicator(
        onRefresh: () async {
          setState(() => _future = _service.obtenerEnfermedadesPorLote(widget.lote.id));
          await _future;
        },
        child: FutureBuilder<List<AfectacionEnfermedad>>(
          future: _future,
          builder: (context, snapshot) => EstadoAsync<List<AfectacionEnfermedad>>(
            snapshot: snapshot,
            mensajeVacio: 'Este lote no tiene afectaciones por enfermedad registradas.',
            estaVacio: (data) => data.isEmpty,
            builder: (registros) => ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: registros.length,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (context, i) {
                final r = registros[i];
                return _TarjetaRegistro(
                  registro: r,
                  onTap: r.plantaId == null
                      ? null
                      : () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => HistorialPlantaScreen(
                                plantaId: r.plantaId!,
                                codigoPlanta: r.codigoPlanta ?? 'Planta ${r.plantaId}',
                              ),
                            ),
                          ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _TarjetaRegistro extends StatelessWidget {
  final AfectacionEnfermedad registro;
  final VoidCallback? onTap;

  const _TarjetaRegistro({required this.registro, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.dangerSoft,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.coronavirus_outlined, color: AppColors.danger),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            registro.enfermedad ?? 'Enfermedad no identificada',
                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                          ),
                        ),
                        Text(
                          registro.fechaDeteccion ?? '',
                          style: TextStyle(fontSize: 12, color: AppColors.textMuted),
                        ),
                      ],
                    ),
                    if (registro.codigoPlanta != null) ...[
                      const SizedBox(height: 2),
                      Text('Planta ${registro.codigoPlanta}',
                          style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
                    ],
                    if (registro.observacion != null) ...[
                      const SizedBox(height: 6),
                      Text(registro.observacion!, style: const TextStyle(fontSize: 13)),
                    ],
                  ],
                ),
              ),
              if (onTap != null) const Icon(Icons.chevron_right, color: Colors.grey),
            ],
          ),
        ),
      ),
    );
  }
}