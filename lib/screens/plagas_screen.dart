import 'package:flutter/material.dart';
import '../models/lote.dart';
import '../models/planta.dart';
import '../models/tipo_afectacion.dart';
import '../services/cambios.dart';
import '../services/sanidad_service.dart';
import '../theme/app_theme.dart';
import '../utils/fecha.dart';
import '../widgets/tarjeta_registro.dart';
import 'registrar_afectacion_screen.dart';

/// Afectaciones por PLAGA de una planta (si se indica [planta]) o de todo un lote.
/// Incluye los registros que aún están pendientes de enviar desde este teléfono.
class PlagasScreen extends StatefulWidget {
  final Lote lote;
  final Planta? planta;
  const PlagasScreen({super.key, required this.lote, this.planta});

  @override
  State<PlagasScreen> createState() => _PlagasScreenState();
}

class _Datos {
  _Datos(this.servidor, this.pendientes);
  final List<ItemHistorial> servidor; // del más reciente al más antiguo
  final List<ItemHistorial> pendientes;
}

class _PlagasScreenState extends State<PlagasScreen> {
  final _service = SanidadService();
  late Future<_Datos> _future = _cargar();

  Future<_Datos> _cargar() async {
    final planta = widget.planta;
    final pend = (await _service.obtenerPendientes(tipo: TipoAfectacion.plaga))
        .where((r) => planta != null ? r.plantaId == planta.id : r.loteId == widget.lote.id)
        .map(ItemHistorial.dePendiente)
        .toList();
    final srv = (planta != null ? await _service.obtenerPlagasPorPlanta(planta.id) : await _service.obtenerPlagasPorLote(widget.lote.id))
        .map(ItemHistorial.deServidor)
        .toList();
    return _Datos(srv, pend);
  }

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
    setState(() => _future = _cargar());
    try {
      await _future;
    } catch (_) {}
  }

  void _registrar() {
    final p = widget.planta;
    if (p == null) return;
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => RegistrarAfectacionScreen(lote: widget.lote, planta: p, tipoInicial: TipoAfectacion.plaga)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.planta;
    return Scaffold(
      appBar: AppBar(title: Text(p != null ? 'Plagas · planta ${p.codigoPlanta}' : 'Plagas · ${widget.lote.nombreLote}')),
      floatingActionButton: p == null
          ? null
          : FloatingActionButton.extended(onPressed: _registrar, icon: const Icon(Icons.add), label: const Text('Registrar plaga')),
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
    final total = d.servidor.length;
    final distintas = d.servidor.map((i) => i.codigo ?? i.enfermedad).toSet().length;
    final ultima = d.servidor.isEmpty ? null : d.servidor.first.fecha;
    final vacio = d.servidor.isEmpty && d.pendientes.isEmpty;
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 90),
      children: [
        Row(children: [
          _Dato(icono: Icons.fact_check_outlined, valor: '$total', etiqueta: total == 1 ? 'Registro' : 'Registros'),
          const SizedBox(width: 10),
          _Dato(icono: TipoAfectacion.plaga.icono, valor: '$distintas', etiqueta: distintas == 1 ? 'Plaga distinta' : 'Plagas distintas'),
          const SizedBox(width: 10),
          _Dato(icono: Icons.event_outlined, valor: ultima == null ? '—' : haceCuanto(ultima), etiqueta: 'Última detección', pequeno: true),
        ]),
        const SizedBox(height: 16),
        if (vacio)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 36),
            child: Column(children: [
              Icon(Icons.verified_outlined, size: 48, color: AppColors.secondaryDark),
              SizedBox(height: 10),
              Text('Sin plagas registradas', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              SizedBox(height: 4),
              Text('Cuando se registre una plaga aparecerá aquí.', textAlign: TextAlign.center, style: TextStyle(color: AppColors.textMuted)),
            ]),
          ),
        if (d.pendientes.isNotEmpty) ...[
          Text('Pendientes de enviar · ${d.pendientes.length}', style: const TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF92400E))),
          const SizedBox(height: 8),
          for (final i in d.pendientes) Padding(padding: const EdgeInsets.only(bottom: 10), child: TarjetaRegistro(item: i, mostrarPlanta: widget.planta == null)),
          const SizedBox(height: 8),
        ],
        if (d.servidor.isNotEmpty) ...[
          const Text('Historial de plagas', style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.primary)),
          const SizedBox(height: 8),
          for (final i in d.servidor) Padding(padding: const EdgeInsets.only(bottom: 10), child: TarjetaRegistro(item: i, mostrarPlanta: widget.planta == null)),
        ],
      ],
    );
  }
}

class _Dato extends StatelessWidget {
  final IconData icono;
  final String valor;
  final String etiqueta;
  final bool pequeno;
  const _Dato({required this.icono, required this.valor, required this.etiqueta, this.pequeno = false});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: AppColors.border)),
        child: Column(children: [
          Icon(icono, size: 20, color: AppColors.primary),
          const SizedBox(height: 4),
          Text(valor, style: TextStyle(fontSize: pequeno ? 13 : 20, fontWeight: FontWeight.w800, color: AppColors.primary), textAlign: TextAlign.center),
          Text(etiqueta, style: const TextStyle(fontSize: 11, color: AppColors.textMuted), textAlign: TextAlign.center),
        ]),
      ),
    );
  }
}
