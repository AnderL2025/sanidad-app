import 'package:flutter/material.dart';
import '../models/registro_pendiente.dart';
import '../services/almacenamiento_local.dart';
import '../services/cambios.dart';
import '../services/cola_sincronizacion.dart';
import '../services/sanidad_service.dart';
import '../theme/app_theme.dart';
import '../utils/fecha.dart';
import '../utils/planta.dart';
import '../widgets/dialogo_eliminar.dart';

/// Lo guardado en el teléfono que aún no llega al servidor.
class SincronizacionScreen extends StatefulWidget {
  const SincronizacionScreen({super.key});

  @override
  State<SincronizacionScreen> createState() => _SincronizacionScreenState();
}

class _SincronizacionScreenState extends State<SincronizacionScreen> {
  final _service = SanidadService();
  final _cola = ColaSincronizacion();
  List<RegistroPendiente> _lista = [];
  bool _cargando = true;
  bool _sincronizando = false;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    final l = await _service.obtenerPendientes();
    if (!mounted) return;
    setState(() {
      _lista = l;
      _cargando = false;
    });
  }

  Future<void> _sincronizar() async {
    setState(() => _sincronizando = true);
    final r = await _cola.sincronizar();
    avisarCambioDeDatos();
    await _cargar();
    if (!mounted) return;
    setState(() => _sincronizando = false);
    final msg = r.sinConexion
        ? 'Sin conexión con el servidor. Quedan ${r.pendientes} pendientes.'
        : r.rechazados > 0
            ? 'Enviados: ${r.enviados}. Con problema: ${r.rechazados}. Revísalos en la lista.'
            : 'Enviados: ${r.enviados}.';
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _descartar(RegistroPendiente r) async {
    final dependen = await AlmacenamientoLocal.instance.dependientesDe(r.localId);
    if (!mounted) return;
    final seguro = await confirmarAccion(
      context,
      titulo: '¿Descartar registro?',
      mensaje: '${r.operacion.etiqueta} · ${r.codigoPlanta.isEmpty ? r.enfermedadNombre : etiquetaPlantaCorta(r.codigoPlanta)}'
          '${dependen.isEmpty ? '' : '\nTambién se descarta: ${dependen.map((d) => d.operacion.etiqueta).join(', ')}'}',
      confirmar: 'Descartar',
      icono: Icons.delete_outline,
      peligro: true,
    );
    if (!seguro) return;
    await AlmacenamientoLocal.instance.eliminarConDependientes(r.localId);
    avisarCambioDeDatos();
    await _cargar();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Sincronización')),
      body: _cargando
          ? const Center(child: CircularProgressIndicator())
          : _lista.isEmpty
              ? const Center(child: Text('Todo está sincronizado.'))
              : ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: _lista.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (_, i) => _Item(r: _lista[i], ocupado: _sincronizando, onDescartar: () => _descartar(_lista[i])),
                ),
      bottomNavigationBar: _lista.isEmpty
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: ElevatedButton.icon(
                  onPressed: _sincronizando ? null : _sincronizar,
                  icon: const Icon(Icons.sync),
                  label: Text(_sincronizando ? 'Sincronizando...' : 'Sincronizar ahora'),
                ),
              ),
            ),
    );
  }
}

class _Item extends StatelessWidget {
  final RegistroPendiente r;
  final bool ocupado;
  final VoidCallback onDescartar;
  const _Item({required this.r, required this.ocupado, required this.onDescartar});

  @override
  Widget build(BuildContext context) {
    final (estado, fondo) = r.conError
        ? ('Con problema', AppColors.dangerSoft)
        : r.dependeDe != null
            ? ('Esperando el paso anterior', AppColors.tertiarySoft)
            : (r.estado == EstadoCola.enviando ? 'Enviando' : 'Pendiente', AppColors.tertiarySoft);
    final creado = DateTime.tryParse(r.creadoEn);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: fondo, borderRadius: BorderRadius.circular(12)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${r.operacion.etiqueta} · ${r.enfermedadNombre}', style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(
              [if (r.codigoPlanta.isNotEmpty) etiquetaPlantaCorta(r.codigoPlanta), if (creado != null) fechaHoraCorta(creado.toLocal())].join(' · '),
              style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
            ),
            const SizedBox(height: 2),
            if (estado != 'Pendiente') Text(estado, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
            if (r.error != null) ...[
              const SizedBox(height: 4),
              Text(r.error!, style: const TextStyle(color: AppColors.danger, fontSize: 12)),
            ],
          ]),
        ),
        IconButton(tooltip: 'Descartar', icon: const Icon(Icons.delete_outline), onPressed: ocupado ? null : onDescartar),
      ]),
    );
  }
}
