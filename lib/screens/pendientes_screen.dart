import 'package:flutter/material.dart';
import '../models/tipo_afectacion.dart';
import '../models/registro_pendiente.dart';
import '../services/sanidad_service.dart';
import '../theme/app_theme.dart';
import '../utils/fecha.dart';

/// Registros guardados en el dispositivo que aún no llegan al servidor.
class PendientesScreen extends StatefulWidget {
  const PendientesScreen({super.key});

  @override
  State<PendientesScreen> createState() => _PendientesScreenState();
}

class _PendientesScreenState extends State<PendientesScreen> {
  final _service = SanidadService();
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
    final r = await _service.sincronizarPendientes();
    await _cargar();
    if (!mounted) return;
    setState(() => _sincronizando = false);
    final msg = r.sinConexion
        ? 'Sin conexión con el servidor. Quedan ${r.pendientes} pendientes.'
        : r.rechazados > 0
            ? 'Enviados: ${r.enviados}. Rechazados por el servidor: ${r.rechazados} (revísalos).'
            : 'Enviados: ${r.enviados}.';
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _descartar(RegistroPendiente r) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Descartar registro'),
        content: const Text('Se eliminará del dispositivo y no se enviará al servidor.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Descartar')),
        ],
      ),
    );
    if (ok == true) {
      await _service.descartarPendiente(r.localId);
      await _cargar();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Pendientes de envío')),
      body: _cargando
          ? const Center(child: CircularProgressIndicator())
          : _lista.isEmpty
              ? const Center(child: Text('No hay registros pendientes.'))
              : ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: _lista.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (_, i) {
                    final r = _lista[i];
                    return Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: r.error == null ? AppColors.tertiarySoft : AppColors.dangerSoft,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('${r.tipo.titulo} · ${r.enfermedadNombre}', style: const TextStyle(fontWeight: FontWeight.w700)),
                                const SizedBox(height: 4),
                                Text('Planta ${r.codigoPlanta} · Lote ${r.codigoLote} · ${fechaCorta(fechaEcuador(r.fechaDeteccion))}',
                                    style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
                                const SizedBox(height: 4),
                                Text(r.observacion, maxLines: 3, overflow: TextOverflow.ellipsis),
                                if (r.error != null) ...[
                                  const SizedBox(height: 6),
                                  Text('Rechazado: ${r.error}',
                                      style: const TextStyle(color: AppColors.danger, fontSize: 12)),
                                ],
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: 'Descartar',
                            icon: const Icon(Icons.delete_outline),
                            onPressed: () => _descartar(r),
                          ),
                        ],
                      ),
                    );
                  },
                ),
      bottomNavigationBar: _lista.isEmpty
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: ElevatedButton.icon(
                  onPressed: _sincronizando ? null : _sincronizar,
                  icon: const Icon(Icons.sync),
                  label: Text(_sincronizando ? 'Enviando...' : 'Enviar ahora'),
                ),
              ),
            ),
    );
  }
}
