import 'package:flutter/material.dart';
import '../models/lote.dart';
import '../services/sanidad_service.dart';
import 'historial_planta_screen.dart';
import 'historial_screen.dart';

/// Historial fitosanitario de un lote (todas sus plantas).
class HistorialLoteScreen extends StatelessWidget {
  final Lote lote;
  const HistorialLoteScreen({super.key, required this.lote});

  @override
  Widget build(BuildContext context) {
    return HistorialScreen(
      titulo: 'Historial',
      subtitulo: '${lote.nombreLote} · ${lote.codigoLote}',
      icono: Icons.grass,
      cargar: () => SanidadService().obtenerEnfermedadesPorLote(lote.id),
      esDeAqui: (loteId, _) => loteId == lote.id,
      alTocarPlanta: (ctx, item) => Navigator.push(
        ctx,
        MaterialPageRoute(
          builder: (_) => HistorialPlantaScreen(
            plantaId: item.plantaId!,
            codigoPlanta: item.codigoPlanta ?? 'Planta ${item.plantaId}',
            nombreLote: lote.nombreLote,
          ),
        ),
      ),
    );
  }
}
