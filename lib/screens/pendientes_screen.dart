import 'package:material_ui/material_ui.dart';
import '../models/afectacion_enfermedad.dart';
import '../models/estado_sanidad.dart';
import '../models/plazos_reinspeccion.dart';
import '../models/registro_pendiente.dart';
import '../models/tarea.dart';
import '../services/cambios.dart';
import '../services/carga_local_primero.dart';
import '../services/erp_service.dart';
import '../services/sanidad_service.dart';
import '../theme/app_theme.dart';
import '../utils/fecha.dart';
import '../utils/pendientes.dart';
import '../utils/severidad_hoy.dart';
import '../utils/planta.dart';
import '../widgets/error_reintentar.dart';
import '../widgets/botones_barra.dart';
import '../widgets/seccion_info.dart';
import '../widgets/vista_carga.dart';
import 'registrar_seguimiento_screen.dart';
import 'registrar_tratamiento_screen.dart';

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
  final _claveReinspecciones = GlobalKey(); // para llevar la vista hasta esa sección desde el aviso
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
    // LENT-01: las consultas a la vez (antes, una detrás de otra).
    // Las labores son un complemento: sin ellas la lista igual se muestra.
    // DEF-29: la cola del teléfono entra en la carga para no volver a pedir lo que ya se registró sin conexión.
    final r = await Future.wait<dynamic>([
      _sanidad.afectacionesActivas(),
      _erp.laboresVigentes(_sanidad).catchError((Object e) {
        if (e is SinCopiaLocal) throw e; // en el paso local no se dice «sin labor» por no tenerlas guardadas
        return const <TareaSanidad>[];
      }),
      _sanidad.obtenerPendientes().catchError((Object _) => const <RegistroPendiente>[]),
      // Plazos por severidad: sin ellos (nunca descargados) las reinspecciones quedan «sin plazo definido».
      _sanidad.plazosReinspeccion().catchError((Object e) => e is SinCopiaLocal ? null : throw e),
    ]);
    return construirPendientes(
      r[0] as List<AfectacionEnfermedad>,
      r[1] as List<TareaSanidad>,
      hoyEcuador(),
      plazos: r[3] as PlazosReinspeccion?,
      enCola: r[2] as List<RegistroPendiente>,
    );
  }

  Future<void> _recargar() async {
    setState(() => _carga = CargaLocalPrimero(_cargar, usarLocal: false));
    await _carga.listo;
  }

  /// MEJ-02: el botón abre lo que dice. Antes, «Registrar reinspección» abría la labor entera del lote
  /// con todas sus afectaciones (tratadas, revisadas y pendientes) y había que buscar la planta entre
  /// ellas. Ahora va directo al formulario de esa afectación; la labor sigue abierta y se finaliza desde
  /// Labores fitosanitarias, que es donde se cierra.
  Future<void> _abrir(ItemPendiente i) async {
    final labor = i.labor!;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => labor.esTratamiento
            ? RegistrarTratamientoScreen(tarea: labor)
            : RegistrarSeguimientoScreen(afectacion: i.afectacion, tarea: labor),
      ),
    );
    if (mounted) _recargar();
  }

  /// Lleva el listado hasta las reinspecciones cuando se toca el aviso de arriba.
  void _irAReinspecciones() {
    final ctx = _claveReinspecciones.currentContext;
    // Sin animación si el teléfono pide reducir movimiento.
    final quieto = MediaQuery.disableAnimationsOf(context);
    if (ctx != null) {
      Scrollable.ensureVisible(ctx,
          duration: quieto ? Duration.zero : const Duration(milliseconds: 320), curve: Curves.easeOut, alignment: 0.08);
    }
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
    // MEJ-03: el aviso solo aparece si hay reinspecciones que el usuario puede registrar ahora,
    // es decir, con una labor asignada. Si no las tiene, no hay nada que avisar.
    final reinspeccionables = reinspecciones.where((i) => i.labor != null).length;
    // Una columna y no un ListView: el ListView solo construye lo que está cerca de la pantalla, y con muchas
    // tarjetas por tratar la sección de reinspecciones no existía aún cuando se tocaba el aviso (no hacía nada).
    return SingleChildScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text('Primero lo más urgente.', style: TextStyle(fontSize: 13, color: AppColors.textMuted)),
        if (reinspeccionables > 0)
          _AvisoReinspecciones(cantidad: reinspeccionables, onTocar: _irAReinspecciones),
        if (items.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 48),
            child: Column(children: [
              Icon(Icons.task_alt, size: 48, color: AppColors.secondaryDark),
              SizedBox(height: 10),
              Text('No hay pendientes', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            ]),
          ),
        // Primero lo que se puede hacer ahora: los grupos con alguna labor asignada van antes que los que solo
        // informan. Antes «Por tratar» iba siempre arriba aunque ninguna tuviera labor, y las reinspecciones, que sí
        // se podían registrar, quedaban al fondo. Dentro de cada grupo se mantiene su orden.
        for (final g in _ordenarGrupos([
          if (porTratar.isNotEmpty)
            (
              items: porTratar,
              seccion: SeccionInfo(
                titulo: 'Por tratar · ${porTratar.length}',
                icono: EstadoSanidad.porTratar.icono,
                color: EstadoSanidad.porTratar.color, // COLOR-01: los mismos colores del estado en toda la app
                hijo: _grupo(porTratar, 'tratamiento'),
              ),
            ),
          if (reinspecciones.isNotEmpty)
            (
              items: reinspecciones,
              seccion: SeccionInfo(
                key: _claveReinspecciones,
                titulo: 'Reinspecciones pendientes · ${reinspecciones.length}',
                icono: EstadoSanidad.enSeguimiento.icono,
                color: EstadoSanidad.enSeguimiento.color,
                hijo: _grupo(reinspecciones, 'reinspección'),
              ),
            ),
        ]))
          g,
      ]),
    );
  }

  /// Grupos con alguna acción disponible (una labor asignada) primero; los solo informativos después.
  /// El orden entre grupos del mismo tipo se conserva.
  static List<Widget> _ordenarGrupos(List<({List<ItemPendiente> items, Widget seccion})> grupos) {
    bool accionable(List<ItemPendiente> xs) => xs.any((i) => i.labor != null);
    return [
      for (final g in grupos)
        if (accionable(g.items)) g.seccion,
      for (final g in grupos)
        if (!accionable(g.items)) g.seccion,
    ];
  }

  /// MEJ-04: «Sin labor asignada: el docente debe planificarla» se repetía en cada tarjeta y llenaba la
  /// pantalla del mismo aviso. Ahora las tarjetas quedan limpias y el aviso sale una vez por grupo,
  /// diciendo a cuántas les falta.
  Widget _grupo(List<ItemPendiente> items, String queLabor) {
    final sinLabor = items.where((i) => i.labor == null).length;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final i in items) _TarjetaPendiente(item: i, onAbrir: () => _abrir(i)),
      if (sinLabor > 0)
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Icon(Icons.info_outline, size: 16, color: AppColors.textMuted),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                sinLabor == items.length
                    ? 'Ninguna tiene labor de $queLabor asignada todavía: el docente debe planificarla.'
                    : '$sinLabor sin labor de $queLabor asignada todavía: el docente debe planificarla.',
                style: const TextStyle(fontSize: 12.5, color: AppColors.textMuted, height: 1.3),
              ),
            ),
          ]),
        ),
    ]);
  }
}

/// MEJ-03: aviso de que hay reinspecciones esperando. Entra con un movimiento corto y suave, una sola
/// vez, y lleva a su sección al tocarlo. Si el teléfono tiene activado «reducir movimiento», aparece
/// sin animación: el aviso no debe estorbar a quien lo pidió así.
class _AvisoReinspecciones extends StatelessWidget {
  const _AvisoReinspecciones({required this.cantidad, required this.onTocar});

  final int cantidad;
  final VoidCallback onTocar;

  @override
  Widget build(BuildContext context) {
    final texto = cantidad == 1 ? 'Tienes 1 reinspección por hacer' : 'Tienes $cantidad reinspecciones por hacer';
    final sinMovimiento = MediaQuery.disableAnimationsOf(context);
    final aviso = Semantics(
      button: true,
      label: '$texto. Toca para verlas.',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Material(
          color: EstadoSanidad.enSeguimiento.fondo,
          borderRadius: BorderRadius.circular(AppForma.tarjeta),
          child: InkWell(
            borderRadius: BorderRadius.circular(AppForma.tarjeta),
            onTap: onTocar,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
              child: Row(children: [
                Icon(EstadoSanidad.enSeguimiento.icono, size: 20, color: EstadoSanidad.enSeguimiento.color),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(texto, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: EstadoSanidad.enSeguimiento.color)),
                ),
                Icon(Icons.arrow_downward, size: 18, color: EstadoSanidad.enSeguimiento.color),
              ]),
            ),
          ),
        ),
      ),
    );
    if (sinMovimiento) return aviso;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeOutCubic,
      builder: (_, t, hijo) => Opacity(
        opacity: t.clamp(0, 1),
        child: Transform.translate(offset: Offset(0, (1 - t) * -8), child: hijo),
      ),
      child: aviso,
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
    // Acabado: la severidad junto a la detección es la de ese día; si hoy es otra, va debajo («hoy: moderada (…)»).
    final s = severidadDeRegistro(inicial: a.severidadInicial, actual: a.severidad, eventos: a.eventos, estado: a.estado);
    final sev = s.alDetectar;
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
          if (s.notaHoy != null) Text(s.notaHoy!, style: const TextStyle(fontSize: 11.5, color: AppColors.textMuted)),
          // MEJ-05: antes decía «Fecha sugerida: 21 dic» y no se entendía si tocaba ya o no. Ahora lo
          // primero que se lee es cuánto se ha pasado, y la fecha queda como dato de apoyo.
          Text(
            tratar ? 'Detectada el ${fechaCorta(a.fechaDeteccion)} (${haceCuanto(a.fechaDeteccion)})' : cuandoToca(item, hoyEcuador()),
            style: TextStyle(
              fontSize: 12.5,
              color: !tratar && diasDeAtraso(item, hoyEcuador()) > 0 ? AppColors.danger : AppColors.textMuted,
              fontWeight: !tratar && diasDeAtraso(item, hoyEcuador()) > 0 ? FontWeight.w700 : FontWeight.w400,
            ),
          ),
          // MEJ-04: sin labor la tarjeta es solo informativa; el aviso va una vez al pie del grupo.
          if (item.labor != null) ...[
            const SizedBox(height: 8),
            OutlinedButton(onPressed: onAbrir, child: Text(tratar ? 'Registrar tratamiento' : 'Registrar reinspección')),
          ],
        ]),
      ),
    );
  }
}
