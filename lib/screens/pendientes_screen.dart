import 'package:material_ui/material_ui.dart';
import '../models/afectacion_enfermedad.dart';
import '../models/estado_sanidad.dart';
import '../models/severidad.dart';
import '../models/tarea.dart';
import '../services/cambios.dart';
import '../services/carga_local_primero.dart';
import '../services/erp_service.dart';
import '../services/sanidad_service.dart';
import '../theme/app_theme.dart';
import '../utils/fecha.dart';
import '../utils/pendientes.dart';
import '../utils/planta.dart';
import '../widgets/error_reintentar.dart';
import '../widgets/botones_barra.dart';
import '../widgets/seccion_info.dart';
import '../widgets/vista_carga.dart';
import 'registrar_tratamiento_screen.dart';
import 'tarea_inspeccion_screen.dart';

/// "¿Qué falta hacer?": afectaciones por tratar y reinspecciones vencidas, por prioridad.
/// Lo que ya pasó se consulta en Historial.
class PendientesScreen extends StatefulWidget {
  const PendientesScreen({super.key});

  @override
  State<PendientesScreen> createState() => _PendientesScreenState();
}

class _PendientesScreenState extends State<PendientesScreen> {
  final _sanidad = SanidadService();
  final _erp = ErpService();
  late CargaLocalPrimero<List<ItemPendiente>> _carga = CargaLocalPrimero(_cargar); // LENT-01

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

  Future<List<ItemPendiente>> _cargar() async {
    // LENT-01: las dos consultas a la vez (antes, una detrás de otra).
    // Las labores son un complemento: sin ellas la lista igual se muestra.
    final r = await Future.wait<dynamic>([
      _sanidad.afectacionesActivas(),
      _erp.laboresVigentes(_sanidad).catchError((Object e) {
        if (e is SinCopiaLocal) throw e; // en el paso local no se dice «sin labor» por no tenerlas guardadas
        return const <TareaSanidad>[];
      }),
    ]);
    return construirPendientes(r[0] as List<AfectacionEnfermedad>, r[1] as List<TareaSanidad>, hoyEcuador());
  }

  Future<void> _recargar() async {
    setState(() => _carga = CargaLocalPrimero(_cargar, usarLocal: false));
    await _carga.listo;
  }

  Future<void> _abrir(ItemPendiente i) async {
    final labor = i.labor!;
    await Navigator.push(
      context,
      // La labor se cierra entera, así que se abre completa; pero la afectación que se tocó va primero,
      // para no tener que buscarla entre las demás de la labor.
      MaterialPageRoute(
        builder: (_) => labor.esTratamiento
            ? RegistrarTratamientoScreen(tarea: labor)
            : TareaInspeccionScreen(tarea: labor, afectacionDestacada: i.afectacion.registroId),
      ),
    );
    if (mounted) _recargar();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Pendientes'), actions: const [BotonAyudaEstados()]),
      body: VistaCarga<List<ItemPendiente>>(
        carga: _carga,
        error: (e) => ErrorReintentar(error: e, onReintentar: _recargar),
        datos: (items) => RefreshIndicator(onRefresh: _recargar, child: _contenido(items)),
      ),
    );
  }

  Widget _contenido(List<ItemPendiente> items) {
    final porTratar = items.where((i) => i.tipo == TipoPendiente.porTratar).toList();
    final reinspecciones = items.where((i) => i.tipo == TipoPendiente.reinspeccion).toList();
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
      children: [
        const Text('Primero lo más urgente.', style: TextStyle(fontSize: 13, color: AppColors.textMuted)),
        if (items.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 48),
            child: Column(children: [
              Icon(Icons.task_alt, size: 48, color: AppColors.secondaryDark),
              SizedBox(height: 10),
              Text('No hay pendientes', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            ]),
          ),
        if (porTratar.isNotEmpty)
          SeccionInfo(
            titulo: 'Por tratar · ${porTratar.length}',
            icono: EstadoSanidad.porTratar.icono,
            color: EstadoSanidad.porTratar.color, // COLOR-01: los mismos colores del estado en toda la app
            hijo: Column(children: [for (final i in porTratar) _TarjetaPendiente(item: i, onAbrir: () => _abrir(i))]),
          ),
        if (reinspecciones.isNotEmpty)
          SeccionInfo(
            titulo: 'Reinspecciones pendientes · ${reinspecciones.length}',
            icono: EstadoSanidad.enSeguimiento.icono,
            color: EstadoSanidad.enSeguimiento.color,
            hijo: Column(children: [for (final i in reinspecciones) _TarjetaPendiente(item: i, onAbrir: () => _abrir(i))]),
          ),
      ],
    );
  }
}

class _TarjetaPendiente extends StatelessWidget {
  final ItemPendiente item;
  final VoidCallback onAbrir;
  const _TarjetaPendiente({required this.item, required this.onAbrir});

  @override
  Widget build(BuildContext context) {
    final a = item.afectacion;
    final sev = Severidad.deClave(a.severidad);
    final tratar = item.tipo == TipoPendiente.porTratar;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(
            [etiquetaPlantaCorta(a.codigoPlanta), if (a.nombreLote != null) a.nombreLote!].join(' · '),
            style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: AppColors.primary),
          ),
          const SizedBox(height: 2),
          Text('${a.enfermedad ?? a.tipo.titulo}${sev == null ? '' : ' · Severidad ${sev.etiqueta.toLowerCase()}'}', style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
          Text(
            tratar
                ? 'Detectada el ${fechaCorta(a.fechaDeteccion)} (${haceCuanto(a.fechaDeteccion)})'
                : '${item.fechaSugerida ? 'Fecha sugerida' : 'Reinspección'}: ${fechaCortaDt(item.fecha!)}',
            style: const TextStyle(fontSize: 12.5, color: AppColors.textMuted),
          ),
          const SizedBox(height: 8),
          if (item.labor != null)
            OutlinedButton(onPressed: onAbrir, child: Text(tratar ? 'Registrar tratamiento' : 'Registrar reinspección'))
          else
            const Text('Sin labor asignada: el docente debe planificarla.', style: TextStyle(fontSize: 12.5, color: AppColors.textMuted)),
        ]),
      ),
    );
  }
}
