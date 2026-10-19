import 'package:flutter/material.dart';
import '../services/sanidad_service.dart';
import 'historial_screen.dart';

/// Historial fitosanitario de una planta.
class HistorialPlantaScreen extends StatelessWidget {
  final int plantaId;
  final String codigoPlanta;
  final String? nombreLote;
  const HistorialPlantaScreen({super.key, required this.plantaId, required this.codigoPlanta, this.nombreLote});

  @override
  Widget build(BuildContext context) {
    return HistorialScreen(
      titulo: 'Historial de la planta',
      subtitulo: nombreLote == null ? 'Planta $codigoPlanta' : 'Planta $codigoPlanta · $nombreLote',
      icono: Icons.local_florist_outlined,
      cargar: () => SanidadService().obtenerEnfermedadesPorPlanta(plantaId),
      esDeAqui: (_, pid) => pid == plantaId,
      mostrarPlantasAfectadas: false,
    );
  }
}
