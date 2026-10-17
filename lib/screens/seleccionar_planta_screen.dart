import '../theme/app_theme.dart';
import 'package:flutter/material.dart';
import '../models/lote.dart';
import '../models/planta.dart';
import '../services/sanidad_service.dart';
import '../widgets/estado_async.dart';
import 'registrar_afectacion_screen.dart';

class SeleccionarPlantaScreen extends StatefulWidget {
  final Lote lote;
  const SeleccionarPlantaScreen({super.key, required this.lote});

  @override
  State<SeleccionarPlantaScreen> createState() => _SeleccionarPlantaScreenState();
}

class _SeleccionarPlantaScreenState extends State<SeleccionarPlantaScreen> {
  final _service = SanidadService();
  late Future<List<Planta>> _futurePlantas;

  @override
  void initState() {
    super.initState();
    _futurePlantas = _service.obtenerPlantasPorLote(widget.lote.id);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.lote.nombreLote),
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            color: AppColors.primarySoft,
            child: Row(
              children: [
                const Icon(Icons.info_outline, size: 16, color: AppColors.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Paso 2 de 3 · Selecciona la planta afectada dentro de ${widget.lote.codigoLote}',
                    style: const TextStyle(fontSize: 12, color: AppColors.primary),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: FutureBuilder<List<Planta>>(
              future: _futurePlantas,
              builder: (context, snapshot) => EstadoAsync<List<Planta>>(
                snapshot: snapshot,
                mensajeVacio: 'Este lote no tiene plantas registradas.',
                estaVacio: (data) => data.isEmpty,
                builder: (plantas) => ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: plantas.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (context, i) {
                    final planta = plantas[i];
                    return _TarjetaPlanta(
                      planta: planta,
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => RegistrarAfectacionScreen(lote: widget.lote, planta: planta),
                        ),
                      ),
                    );
                  },
                ),
              ),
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

  const _TarjetaPlanta({required this.planta, required this.onTap});

  Color _colorEstado() {
    switch (planta.estadoPlanta) {
      case 'ENFERMA':
        return AppColors.danger;
      case 'EN_PRODUCCION':
        return AppColors.secondaryDark;
      case 'INACTIVA':
        return Colors.grey;
      default:
        return AppColors.primaryLight;
    }
  }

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
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: _colorEstado().withOpacity(0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(Icons.local_florist, color: _colorEstado()),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(planta.codigoPlanta, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                    if (planta.fechaSiembra != null)
                      Text('Sembrada: ${planta.fechaSiembra}',
                          style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: _colorEstado().withOpacity(0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  planta.estadoPlanta,
                  style: TextStyle(fontSize: 10, color: _colorEstado(), fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}