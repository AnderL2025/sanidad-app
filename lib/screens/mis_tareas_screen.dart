import 'package:material_ui/material_ui.dart';
import '../models/afectacion_enfermedad.dart';
import '../models/estado_sanidad.dart';
import '../models/registro_pendiente.dart';
import '../models/tarea.dart';
import '../services/carga_local_primero.dart';
import '../services/erp_service.dart';
import '../services/sanidad_service.dart';
import '../theme/app_theme.dart';
import '../utils/conteo_labor.dart';
import '../utils/fecha.dart';
import '../utils/planta.dart';
import '../widgets/error_reintentar.dart';
import '../widgets/vista_carga.dart';
import 'registrar_tratamiento_screen.dart';
import 'tarea_inspeccion_screen.dart';

/// Labores fitosanitarias: tareas de Sanidad asignadas por el docente (`app_registro = SANIDAD`).
/// La app las recibe, registra en la bitácora y las finaliza; no crea tareas ni fechas de reinspección.
class MisTareasScreen extends StatefulWidget {
  const MisTareasScreen({super.key});

  @override
  State<MisTareasScreen> createState() => _MisTareasScreenState();
}

typedef _Conteo = ({int porReinspeccionar, int porTratar});

class _Datos {
  _Datos(this.tareas, this.conteos);
  final List<TareaSanidad> tareas;
  final Map<int, _Conteo>? conteos; // por id de labor; null = no se pudieron contar (se muestra la lista igual)
}

class _MisTareasScreenState extends State<MisTareasScreen> {
  final _erp = ErpService();
  final _sanidad = SanidadService();
  late CargaLocalPrimero<_Datos> _carga = CargaLocalPrimero(_cargar); // LENT-01

  /// Las labores y, a la vez, lo que hay dentro de cada una. Las afectaciones son un complemento: sin ellas la
  /// lista se muestra igual, solo sin las cifras.
  Future<_Datos> _cargar() async {
    final r = await Future.wait<Object?>([
      _erp.laboresVigentes(_sanidad),
      _sanidad.afectacionesActivas().then<List<AfectacionEnfermedad>?>((x) => x).catchError((Object e) {
        if (e is SinCopiaLocal) throw e;
        return null;
      }),
      _sanidad.obtenerPendientes().catchError((Object _) => const <RegistroPendiente>[]),
    ]);
    final tareas = r[0] as List<TareaSanidad>;
    final afectaciones = r[1] as List<AfectacionEnfermedad>?;
    final cola = r[2] as List<RegistroPendiente>;
    return _Datos(tareas, afectaciones == null ? null : {for (final t in tareas) t.id: pendientesDeLabor(t, afectaciones, cola)});
  }

  Future<void> _recargar() async {
    setState(() => _carga = CargaLocalPrimero(_cargar, usarLocal: false));
    await _carga.listo;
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
      body: VistaCarga<_Datos>(
        carga: _carga,
        error: (e) => ErrorReintentar(error: e, mensaje: textoErrorLabores(e), onReintentar: _recargar),
        datos: (d) {
          final tareas = d.tareas;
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
                  : _TarjetaTarea(tarea: tareas[i], conteo: d.conteos?[tareas[i].id], onTap: () => _abrir(tareas[i]));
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
  final _Conteo? conteo;
  final VoidCallback onTap;
  const _TarjetaTarea({required this.tarea, required this.onTap, this.conteo});

  @override
  Widget build(BuildContext context) {
    final t = tarea;
    final alcance = t.todoElLote
        ? 'Todo el lote'
        : t.plantas.length == 1
            ? (t.plantas.first.codigo == null ? 'Una planta' : etiquetaPlantaCorta(t.plantas.first.codigo))
            : '${t.plantas.length} plantas';
    final fecha = t.fechaFin ?? t.fechaInicio;
    return DecoratedBox(
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(AppForma.tarjeta), boxShadow: AppForma.sombra),
      child: Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(AppForma.tarjeta),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppForma.tarjeta),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(AppForma.tarjeta), border: Border.all(color: AppColors.border)),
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
                // Qué hay dentro de la labor, con los colores de estado de toda la app: así se entiende por qué
                // varias reinspecciones de Pendientes caen en una sola labor.
                if (conteo case final c? when c.porReinspeccionar > 0 || c.porTratar > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Wrap(spacing: 6, runSpacing: 6, children: [
                      if (c.porReinspeccionar > 0)
                        _Cifra(estado: EstadoSanidad.enSeguimiento, texto: '${c.porReinspeccionar} por reinspeccionar'),
                      if (c.porTratar > 0) _Cifra(estado: EstadoSanidad.porTratar, texto: '${c.porTratar} por tratar'),
                    ]),
                  ),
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
      ),
    );
  }
}

/// Una cifra de la labor con el color e ícono de su estado (el texto la dice entera: no depende del color).
class _Cifra extends StatelessWidget {
  const _Cifra({required this.estado, required this.texto});
  final EstadoSanidad estado;
  final String texto;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(color: estado.fondo, borderRadius: BorderRadius.circular(999)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(estado.icono, size: 14, color: estado.color),
          const SizedBox(width: 4),
          Flexible(child: Text(texto, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: estado.color))),
        ]),
      );
}
