import '../theme/app_theme.dart';
import 'package:flutter/material.dart';
import '../services/sanidad_service.dart';
import '../widgets/estado_async.dart';
import '../models/afectacion_enfermedad.dart';

class HistorialPlantaScreen extends StatefulWidget {
  final int plantaId;
  final String codigoPlanta;
  const HistorialPlantaScreen({super.key, required this.plantaId, required this.codigoPlanta});

  @override
  State<HistorialPlantaScreen> createState() => _HistorialPlantaScreenState();
}

class _HistorialPlantaScreenState extends State<HistorialPlantaScreen> {
  final _service = SanidadService();
  late Future<List<AfectacionEnfermedad>> _future;

  @override
  void initState() {
    super.initState();
    _future = _service.obtenerEnfermedadesPorPlanta(widget.plantaId);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Historial · Planta ${widget.codigoPlanta}')),
      body: FutureBuilder<List<AfectacionEnfermedad>>(
        future: _future,
        builder: (context, snapshot) => EstadoAsync<List<AfectacionEnfermedad>>(
          snapshot: snapshot,
          mensajeVacio: 'Esta planta no tiene afectaciones registradas.',
          estaVacio: (data) => data.isEmpty,
          builder: (registros) => ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: registros.length,
            separatorBuilder: (_, __) => const SizedBox(height: 10),
            itemBuilder: (context, i) {
              final r = registros[i];
              return Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(r.enfermedad ?? 'No identificada',
                            style: const TextStyle(fontWeight: FontWeight.w700)),
                        Text(r.fechaDeteccion ?? '', style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
                      ],
                    ),
                    if (r.observacion != null) ...[
                      const SizedBox(height: 6),
                      Text(r.observacion!),
                    ],
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}