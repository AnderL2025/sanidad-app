import '../theme/app_theme.dart';
import 'package:flutter/material.dart';
import '../models/lote.dart';
import '../services/sanidad_service.dart';
import '../widgets/estado_async.dart';
import 'seleccionar_planta_screen.dart';
import 'historial_lote_screen.dart';

/// Pantalla compartida: según [modo], al tocar un lote va al siguiente
/// paso del registro o al historial de ese lote.
enum ModoSeleccionLote { registrar, historial }

class SeleccionarLoteScreen extends StatefulWidget {
  final ModoSeleccionLote modo;
  const SeleccionarLoteScreen({super.key, required this.modo});

  @override
  State<SeleccionarLoteScreen> createState() => _SeleccionarLoteScreenState();
}

class _SeleccionarLoteScreenState extends State<SeleccionarLoteScreen> {
  final _service = SanidadService();
  late Future<List<Lote>> _futureLotes;

  @override
  void initState() {
    super.initState();
    _futureLotes = _service.obtenerLotes();
  }

  void _onLoteTap(Lote lote) {
    if (widget.modo == ModoSeleccionLote.registrar) {
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => SeleccionarPlantaScreen(lote: lote)),
      );
    } else {
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => HistorialLoteScreen(lote: lote)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final titulo = widget.modo == ModoSeleccionLote.registrar
        ? 'Registrar Afectación'
        : 'Historial de Registros';

    return Scaffold(
      appBar: AppBar(title: Text(titulo)),
      body: RefreshIndicator(
        onRefresh: () async {
          setState(() => _futureLotes = _service.obtenerLotes());
          await _futureLotes;
        },
        child: FutureBuilder<List<Lote>>(
          future: _futureLotes,
          builder: (context, snapshot) => EstadoAsync<List<Lote>>(
            snapshot: snapshot,
            mensajeVacio: 'No hay lotes registrados en el sistema.',
            estaVacio: (data) => data.isEmpty,
            builder: (lotes) => ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: lotes.length,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (context, i) {
                final lote = lotes[i];
                final activo = lote.estado == 'ACTIVO';
                return _TarjetaLote(lote: lote, activo: activo, onTap: () => _onLoteTap(lote));
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _TarjetaLote extends StatelessWidget {
  final Lote lote;
  final bool activo;
  final VoidCallback onTap;

  const _TarjetaLote({required this.lote, required this.activo, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: activo ? onTap : null,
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
                  color: AppColors.primarySoft,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.grass, color: AppColors.primary),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(lote.nombreLote, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                    Text(
                      '${lote.codigoLote}${lote.ubicacion != null ? ' · ${lote.ubicacion}' : ''}',
                      style: TextStyle(fontSize: 12, color: AppColors.textMuted),
                    ),
                  ],
                ),
              ),
              if (!activo)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppColors.dangerSoft,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Text('Inactivo', style: TextStyle(fontSize: 11, color: AppColors.danger)),
                )
              else
                const Icon(Icons.chevron_right, color: Colors.grey),
            ],
          ),
        ),
      ),
    );
  }
}