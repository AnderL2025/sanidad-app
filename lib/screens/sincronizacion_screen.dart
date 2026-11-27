import 'dart:io';
import 'package:material_ui/material_ui.dart';
import '../models/foto_evidencia.dart';
import '../models/registro_pendiente.dart';
import '../services/almacenamiento_local.dart';
import '../services/cambios.dart';
import '../services/cola_sincronizacion.dart';
import '../services/fotos_evidencia.dart';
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
  List<FotoPendiente> _fotos = [];
  bool _cargando = true;
  bool _sincronizando = false;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    final l = await _service.obtenerPendientes();
    final f = await FotosEvidencia.instance.enTelefono();
    if (!mounted) return;
    setState(() {
      _lista = l;
      _fotos = f;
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
    await FotosEvidencia.instance.quitarDeEventos([r.localId, ...dependen.map((d) => d.localId)]); // sus fotos también
    await AlmacenamientoLocal.instance.eliminarConDependientes(r.localId);
    avisarCambioDeDatos();
    await _cargar();
  }

  Future<void> _quitarFoto(FotoPendiente f) async {
    final seguro = await confirmarAccion(context, titulo: '¿Quitar la foto del teléfono?', mensaje: f.error ?? 'El servidor no la aceptó.', confirmar: 'Quitar', icono: Icons.delete_outline, peligro: true);
    if (!seguro) return;
    await FotosEvidencia.instance.quitarDelTelefono(f);
    avisarCambioDeDatos();
    await _cargar();
  }

  @override
  Widget build(BuildContext context) {
    final vacio = _lista.isEmpty && _fotos.isEmpty;
    return Scaffold(
      appBar: AppBar(title: const Text('Sincronización')),
      body: _cargando
          ? const Center(child: CircularProgressIndicator())
          : vacio
              ? const Center(child: Text('Todo está sincronizado.'))
              : ListView(padding: const EdgeInsets.all(16), children: [
                  for (final r in _lista) ...[
                    _Item(r: r, ocupado: _sincronizando, onDescartar: () => _descartar(r)),
                    const SizedBox(height: 10),
                  ],
                  if (_fotos.isNotEmpty) ...[
                    Padding(
                      padding: const EdgeInsets.only(top: 8, bottom: 8),
                      child: Semantics(header: true, child: Text('Fotos de evidencia (${_fotos.length})', style: Theme.of(context).textTheme.titleSmall)),
                    ),
                    for (final f in _fotos) ...[
                      _ItemFoto(f: f, ocupado: _sincronizando, onQuitar: f.rechazada ? () => _quitarFoto(f) : null),
                      const SizedBox(height: 10),
                    ],
                  ],
                ]),
      bottomNavigationBar: vacio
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

/// Una foto que sigue en el teléfono: esperando su registro, por subir, o rechazada (con el motivo).
class _ItemFoto extends StatelessWidget {
  final FotoPendiente f;
  final bool ocupado;
  final VoidCallback? onQuitar;
  const _ItemFoto({required this.f, required this.ocupado, this.onQuitar});

  @override
  Widget build(BuildContext context) {
    final estado = f.rechazada
        ? 'No se subió: ${f.error ?? ''}'
        : f.eventoId == null
            ? 'Espera a que se envíe su registro'
            : f.proximoIntento != null && f.proximoIntento!.isAfter(DateTime.now())
                ? 'Por subir · nuevo intento a las ${fechaHoraCorta(f.proximoIntento!).split(' ').last}'
                : 'Por subir';
    // DEF-14: si el ERP no tiene la v13 (503) u otro fallo del servidor, se dice aunque la foto siga en la cola.
    final aviso = !f.rechazada && f.error != null ? ' · ${f.error}' : '';
    return Semantics(
      label: 'Foto de evidencia. ${f.descripcion}. $estado$aviso',
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: f.rechazada ? AppColors.dangerSoft : AppColors.tertiarySoft, borderRadius: BorderRadius.circular(12)),
        child: Row(children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: SizedBox(
              width: 56,
              height: 56,
              child: Image.file(File(f.ruta), fit: BoxFit.cover, cacheWidth: 120, errorBuilder: (_, _, _) => const Icon(Icons.broken_image_outlined)),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: ExcludeSemantics(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(f.descripcion.isEmpty ? 'Foto de evidencia' : f.descripcion, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                Text('$estado$aviso', style: TextStyle(fontSize: 12, color: f.rechazada ? AppColors.danger : AppColors.textMuted)),
              ]),
            ),
          ),
          if (onQuitar != null) IconButton(tooltip: 'Quitar la foto', icon: const Icon(Icons.delete_outline), onPressed: ocupado ? null : onQuitar),
        ]),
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
