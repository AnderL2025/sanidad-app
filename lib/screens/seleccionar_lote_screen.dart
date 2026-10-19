import 'package:flutter/material.dart';
import '../models/lote.dart';
import '../services/sanidad_service.dart';
import '../theme/app_theme.dart';
import '../utils/fecha.dart';
import 'historial_lote_screen.dart';
import 'seleccionar_planta_screen.dart';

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
  late Future<List<Lote>> _future = _service.obtenerLotes();
  String _q = '';

  bool get _registrar => widget.modo == ModoSeleccionLote.registrar;

  void _onLoteTap(Lote lote) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => _registrar ? SeleccionarPlantaScreen(lote: lote) : HistorialLoteScreen(lote: lote),
      ),
    );
  }

  Future<void> _recargar() async {
    setState(() => _future = _service.obtenerLotes());
    try {
      await _future;
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_registrar ? 'Registrar afectación' : 'Historial de registros')),
      body: FutureBuilder<List<Lote>>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
          if (snap.hasError) return _Error(mensaje: snap.error.toString(), onReintentar: _recargar);
          final lotes = snap.data!;
          if (lotes.isEmpty) {
            return const _Mensaje(icono: Icons.grass, texto: 'No hay lotes registrados en el sistema.');
          }
          final q = _q.trim().toLowerCase();
          final visibles = q.isEmpty
              ? lotes
              : lotes.where((l) => '${l.nombreLote} ${l.codigoLote} ${l.ubicacion ?? ''}'.toLowerCase().contains(q)).toList();
          return Column(
            children: [
              _Encabezado(
                texto: _registrar ? 'Paso 1 de 3 · Elige el lote donde está la planta afectada' : 'Elige un lote para ver su historial fitosanitario',
              ),
              if (lotes.length > 5)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: TextField(
                    onChanged: (v) => setState(() => _q = v),
                    decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Buscar lote por nombre o código'),
                  ),
                ),
              Expanded(
                child: RefreshIndicator(
                  onRefresh: _recargar,
                  child: visibles.isEmpty
                      ? ListView(children: const [_Mensaje(icono: Icons.search_off, texto: 'Ningún lote coincide con la búsqueda.')])
                      : ListView.separated(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
                          itemCount: visibles.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 10),
                          itemBuilder: (_, i) => _TarjetaLote(lote: visibles[i], historial: !_registrar, onTap: () => _onLoteTap(visibles[i])),
                        ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _TarjetaLote extends StatelessWidget {
  final Lote lote;
  final bool historial;
  final VoidCallback onTap;
  const _TarjetaLote({required this.lote, required this.historial, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final activo = lote.estado == 'ACTIVO';
    final detalle = [
      lote.codigoLote,
      if (lote.ubicacion != null && lote.ubicacion!.isNotEmpty) lote.ubicacion!,
      if (lote.areaHectareas != null) '${lote.areaHectareas!.toStringAsFixed(lote.areaHectareas! % 1 == 0 ? 0 : 2)} ha',
    ].join(' · ');
    return Material(
      color: activo ? Colors.white : AppColors.surfaceTonal,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: activo ? onTap : null,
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
                  decoration: BoxDecoration(color: AppColors.primarySoft, borderRadius: BorderRadius.circular(12)),
                  child: const Icon(Icons.grass, color: AppColors.primary),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(lote.nombreLote, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: AppColors.primary)),
                      const SizedBox(height: 2),
                      Text(detalle, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: AppColors.textMuted)),
                    ],
                  ),
                ),
                if (!activo)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(color: AppColors.dangerSoft, borderRadius: BorderRadius.circular(8)),
                    child: const Text('Inactivo', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.danger)),
                  )
                else
                  const Icon(Icons.chevron_right, color: AppColors.textMuted),
              ]),
              const SizedBox(height: 12),
              Wrap(spacing: 8, runSpacing: 6, children: [
                _Dato(Icons.local_florist_outlined, '${lote.totalPlantas} ${lote.totalPlantas == 1 ? 'planta' : 'plantas'}'),
                if (lote.plantasEnfermas > 0)
                  _Dato(Icons.warning_amber_rounded, '${lote.plantasEnfermas} ${lote.plantasEnfermas == 1 ? 'enferma' : 'enfermas'}',
                      fg: AppColors.danger, bg: AppColors.dangerSoft),
                if (historial || lote.totalRegistros > 0)
                  _Dato(Icons.fact_check_outlined, '${lote.totalRegistros} ${lote.totalRegistros == 1 ? 'registro' : 'registros'}'),
                if (lote.ultimoRegistro != null) _Dato(Icons.event_outlined, 'Último ${haceCuanto(lote.ultimoRegistro)}'),
              ]),
            ],
          ),
        ),
      ),
    );
  }
}

class _Dato extends StatelessWidget {
  final IconData icono;
  final String texto;
  final Color fg;
  final Color bg;
  const _Dato(this.icono, this.texto, {this.fg = AppColors.primaryLight, this.bg = AppColors.primarySoft});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icono, size: 13, color: fg),
          const SizedBox(width: 4),
          Text(texto, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: fg)),
        ]),
      );
}

class _Encabezado extends StatelessWidget {
  final String texto;
  const _Encabezado({required this.texto});

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        color: AppColors.primarySoft,
        child: Row(children: [
          const Icon(Icons.info_outline, size: 16, color: AppColors.primary),
          const SizedBox(width: 8),
          Expanded(child: Text(texto, style: const TextStyle(fontSize: 12.5, color: AppColors.primary, fontWeight: FontWeight.w600))),
        ]),
      );
}

class _Mensaje extends StatelessWidget {
  final IconData icono;
  final String texto;
  const _Mensaje({required this.icono, required this.texto});

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(40),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icono, size: 46, color: AppColors.textMuted),
            const SizedBox(height: 12),
            Text(texto, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.textMuted)),
          ]),
        ),
      );
}

class _Error extends StatelessWidget {
  final String mensaje;
  final VoidCallback onReintentar;
  const _Error({required this.mensaje, required this.onReintentar});

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.wifi_off, size: 44, color: AppColors.textMuted),
            const SizedBox(height: 12),
            Text(mensaje, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.danger)),
            const SizedBox(height: 16),
            OutlinedButton.icon(onPressed: onReintentar, icon: const Icon(Icons.refresh), label: const Text('Reintentar')),
          ]),
        ),
      );
}
