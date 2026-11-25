import 'package:material_ui/material_ui.dart';
import '../models/tarea.dart';
import '../services/erp_service.dart';
import '../services/sanidad_service.dart';
import '../theme/app_theme.dart';
import '../utils/fecha.dart';
import '../utils/planta.dart';
import '../widgets/error_reintentar.dart';
import 'registrar_tratamiento_screen.dart';
import 'tarea_inspeccion_screen.dart';

/// Labores fitosanitarias: tareas de Sanidad asignadas por el docente (`app_registro = SANIDAD`).
/// La app las recibe, registra en la bitácora y las finaliza; no crea tareas ni fechas de reinspección.
class MisTareasScreen extends StatefulWidget {
  const MisTareasScreen({super.key});

  @override
  State<MisTareasScreen> createState() => _MisTareasScreenState();
}

class _MisTareasScreenState extends State<MisTareasScreen> {
  final _erp = ErpService();
  final _sanidad = SanidadService();
  late Future<List<TareaSanidad>> _future = _erp.laboresVigentes(_sanidad);

  Future<void> _recargar() async {
    setState(() {
      _future = _erp.laboresVigentes(_sanidad);
    });
    try {
      await _future;
    } catch (_) {}
  }

  Future<void> _abrir(TareaSanidad t) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => t.esTratamiento ? RegistrarTratamientoScreen(tarea: t) : TareaInspeccionScreen(tarea: t)),
    );
    if (mounted) _recargar();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Labores fitosanitarias')),
      body: FutureBuilder<List<TareaSanidad>>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
          if (snap.hasError) return ErrorReintentar(error: snap.error, mensaje: textoErrorLabores(snap.error), onReintentar: _recargar);
          final tareas = snap.data!;
          return RefreshIndicator(
            onRefresh: _recargar,
            child: ListView.separated(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              itemCount: (tareas.isEmpty ? 1 : tareas.length) + 1,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (_, n) {
                if (n == 0) {
                  return const Text('Inspecciones, tratamientos y reinspecciones asignados', style: TextStyle(fontSize: 13, color: AppColors.textMuted));
                }
                final i = n - 1;
                return tareas.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.symmetric(vertical: 48),
                      child: Column(children: [
                        Icon(Icons.task_alt, size: 48, color: AppColors.secondaryDark),
                        SizedBox(height: 10),
                        Text('No tienes labores pendientes', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                      ]),
                    )
                  : _TarjetaTarea(tarea: tareas[i], onTap: () => _abrir(tareas[i]));
              },
            ),
          );
        },
      ),
    );
  }
}

class _TarjetaTarea extends StatelessWidget {
  final TareaSanidad tarea;
  final VoidCallback onTap;
  const _TarjetaTarea({required this.tarea, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final t = tarea;
    final alcance = t.todoElLote
        ? 'Todo el lote'
        : t.plantas.length == 1
            ? (t.plantas.first.codigo == null ? 'Una planta' : etiquetaPlantaCorta(t.plantas.first.codigo))
            : '${t.plantas.length} plantas';
    final fecha = t.fechaFin ?? t.fechaInicio;
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.border)),
          child: Row(children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(color: AppColors.primarySoft, borderRadius: BorderRadius.circular(12)),
              child: Icon(t.esTratamiento ? Icons.science_outlined : Icons.search, color: AppColors.primary),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(t.tipo, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: AppColors.primary)),
                Text('${t.lote ?? 'Lote ${t.loteId}'} · $alcance', style: const TextStyle(fontSize: 12.5, color: AppColors.textMuted)),
                if (fecha != null) Text('Fecha: ${fechaCorta(fecha)}', style: const TextStyle(fontSize: 12.5, color: AppColors.textMuted)),
                if (t.observacion?.trim().isNotEmpty == true)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(t.observacion!.trim(), maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
                  ),
              ]),
            ),
            const Icon(Icons.chevron_right, color: AppColors.textMuted),
          ]),
        ),
      ),
    );
  }
}
