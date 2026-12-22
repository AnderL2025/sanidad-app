import 'dart:math' show max;
import '../utils/planta.dart';
import 'package:material_ui/material_ui.dart';
import '../models/afectacion_enfermedad.dart';
import '../models/estado_sanidad.dart';
import '../models/foto_evidencia.dart';
import '../models/lote.dart';
import '../models/planta.dart';
import '../models/registro_pendiente.dart';
import '../models/severidad.dart';
import '../models/tarea.dart';
import '../services/api_client.dart';
import '../services/cambios.dart';
import '../services/carga_local_primero.dart';
import '../services/erp_service.dart';
import '../services/fotos_evidencia.dart';
import '../services/sanidad_service.dart';
import '../theme/app_theme.dart';
import '../utils/conteo_labor.dart';
import '../widgets/dialogo_eliminar.dart';
import '../widgets/error_reintentar.dart';
import '../widgets/seccion_fotos.dart';
import '../widgets/seccion_info.dart';
import '../widgets/vista_carga.dart';
import 'registrar_afectacion_screen.dart';
import 'registrar_seguimiento_screen.dart';
import 'registrar_tratamiento_screen.dart';

class _Datos {
  _Datos(this.lote, this.plantas, this.afectaciones, this.detectadas, this.pendientes, this.hallazgosEnCola, this.fotosFaltan, this.faltantesErp, this.fotosLoteEnCola,
      this.labores);
  final Lote lote;
  final List<Planta> plantas; // las de la tarea, o todas las del lote
  final List<AfectacionEnfermedad> afectaciones; // a reinspeccionar en esta tarea
  final int detectadas; // hallazgos nuevos ya registrados en esta tarea
  final List<RegistroPendiente> pendientes; // lo de esta labor que aún no llega al servidor
  final int hallazgosEnCola;
  final int fotosFaltan; // DEF-19: fotos que pide el ERP para cerrar, sin contar las que esperan en el teléfono
  final int? faltantesErp; // `fotos_faltantes` recién pedido al ERP (null = sin respuesta)
  final int fotosLoteEnCola; // DEF-22: fotos del lote de esta labor que esperan en el teléfono
  final List<TareaSanidad> labores; // las asignadas al usuario: dicen si una afectación se puede tratar ya
  final bool deCopiaLocal = enLecturaSoloLocal; // LENT-01: aún no llega lo del servidor; no se finaliza con esto
}

/// Tarea «Inspeccion Fitosanitaria». Sirve para inspeccionar (una DETECCION por planta afectada;
/// las sanas no se registran) y para reinspeccionar (un SEGUIMIENTO por cada afectación activa).
class TareaInspeccionScreen extends StatefulWidget {
  final TareaSanidad tarea;

  const TareaInspeccionScreen({super.key, required this.tarea});

  @override
  State<TareaInspeccionScreen> createState() => _TareaInspeccionScreenState();
}

class _TareaInspeccionScreenState extends State<TareaInspeccionScreen> {
  final _sanidad = SanidadService();
  final _erp = ErpService();
  late CargaLocalPrimero<_Datos> _carga = CargaLocalPrimero(_cargar); // LENT-01
  bool _finalizando = false;
  String? _error;

  TareaSanidad get _t => widget.tarea;

  Future<_Datos> _cargar() async {
    // LENT-01: todo a la vez; antes las fotos faltantes se pedían al ERP después de lo demás (una espera más).
    // Solo con el dato recién pedido al ERP: el de la lista guardada puede ser viejo (en el paso local queda null).
    final r = await Future.wait<Object?>([
      _sanidad.obtenerLotes(),
      _sanidad.obtenerPlantasPorLote(_t.loteId),
      _sanidad.afectacionesDelLote(_t.loteId),
      _sanidad.obtenerPendientes(),
      _erp.fotosFaltantes(_t.id),
      // Las labores son un complemento: sin ellas la labor se muestra igual, solo sin «Registrar tratamiento».
      _erp.laboresVigentes(_sanidad).catchError((Object e) {
        if (e is SinCopiaLocal) throw e;
        return const <TareaSanidad>[];
      }),
    ]);
    final lote = (r[0] as List<Lote>).where((l) => l.id == _t.loteId).firstOrNull;
    if (lote == null) throw ApiException('El lote de esta labor no está disponible.');
    final ids = _t.plantas.map((p) => p.id).toSet();
    final plantas = (r[1] as List<Planta>).where((p) => _t.todoElLote || ids.contains(p.id)).toList();
    final delLote = r[2] as List<AfectacionEnfermedad>;
    final pendientes = (r[3] as List<RegistroPendiente>).where((p) => p.tareaId == _t.id).toList();
    final hallazgos = pendientes.where((p) => p.esDeteccion).length;
    final faltantesErp = r[4] as int?;
    final fotosFaltan = fotosQueFaltanParaCerrar(faltantesErp: faltantesErp, enCola: await FotosEvidencia.instance.porSubirDeLabor(_t.id));
    final fotosLote = (await FotosEvidencia.instance.enTelefono(eventoLocalId: eventoLocalDeLabor(_t.id))).where((f) => !f.rechazada).length;
    return _Datos(lote, plantas, afectacionesDeTarea(_t, delLote), delLote.where((a) => a.tareaId == _t.id && a.idLocal == null).length, pendientes, hallazgos,
        fotosFaltan, faltantesErp, fotosLote, r[5] as List<TareaSanidad>);
  }

  /// Eventos de esta labor: hallazgos y reinspecciones, enviados o en la cola.
  int _eventosDeLabor(_Datos d) =>
      d.detectadas + d.hallazgosEnCola + d.afectaciones.where((a) => a.eventoDeTarea(_t.id, tipo: 'SEGUIMIENTO') != null || _reinspeccionEnCola(d, a)).length;

  bool _pideFotoDelLote(_Datos d) => necesitaFotoDelLote(eventos: _eventosDeLabor(d), faltantesErp: d.faltantesErp, fotosLoteEnCola: d.fotosLoteEnCola);

  /// DEF-22: inspección sin hallazgos. El contrato (28/11) pide una foto del lote, subida con `tarea_id`, como
  /// constancia de que el lote se revisó. Devuelve true si el estudiante la tomó (ya queda en la cola del teléfono).
  Future<bool> _pedirFotoDelLote(_Datos d) async {
    final minimo = max(1, (d.faltantesErp ?? 1) - d.fotosLoteEnCola);
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _HojaFotoDelLote(tarea: _t, lote: d.lote, minimo: minimo),
    );
    return ok == true;
  }

  Future<void> _recargar() async {
    setState(() {
      _error = null;
      _carga = CargaLocalPrimero(_cargar, usarLocal: false);
    });
    await _carga.listo;
  }

  Future<void> _reinspeccionar(AfectacionEnfermedad a) async {
    final ok = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => RegistrarSeguimientoScreen(afectacion: a, tarea: _t)));
    if (ok == true && mounted) _recargar();
  }

  Future<void> _registrarHallazgo(_Datos d) async {
    final planta = d.plantas.length == 1
        ? d.plantas.first
        : await showModalBottomSheet<Planta>(
            context: context,
            isScrollControlled: true,
            showDragHandle: true,
            builder: (_) => _SelectorPlanta(plantas: d.plantas),
          );
    if (planta == null || !mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => RegistrarAfectacionScreen(lote: d.lote, planta: planta, tareaId: _t.id, fotosMinimasLabor: _t.fotosMinimas)),
    );
    if (mounted) _recargar();
  }

  /// Activa y sin reinspeccionar en esta labor (ni enviada ni en la cola). DEF-23: las que están por tratar no cuentan:
  /// no se pueden reinspeccionar (salvo como falsa alarma) y su paso siguiente es la labor de tratamiento.
  bool _sinReinspeccionar(_Datos d, AfectacionEnfermedad a) =>
      a.activa && !a.porTratar && a.eventoDeTarea(_t.id, tipo: 'SEGUIMIENTO') == null && !_reinspeccionEnCola(d, a);

  /// DEF-23: abre la labor de tratamiento asignada a esta planta. Sanidad no crea labores: si no hay, se explica.
  Future<void> _tratar(AfectacionEnfermedad a) async {
    List<TareaSanidad> labores;
    try {
      labores = await _erp.laboresVigentes(_sanidad);
    } catch (e) {
      if (mounted) setState(() => _error = textoErrorLabores(e));
      return;
    }
    // Se vuelve a pedir al tocar: la labor pudo cerrarse o reasignarse desde que se abrió la pantalla.
    final labor = laborDeTratamientoPara(labores, a);
    if (!mounted) return;
    if (labor == null) {
      await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          icon: const Icon(Icons.info_outline, color: AppColors.primary),
          title: const Text('Sin labor de tratamiento'),
          content: Text(
            'Todavía no tienes asignada una labor de tratamiento para ${etiquetaPlantaCorta(a.codigoPlanta)}. '
            'El tratamiento se registra dentro de esa labor; pídesela al docente. Mientras tanto la afectación '
            'sigue en «Por tratar» en Pendientes.',
          ),
          actions: [FilledButton(onPressed: () => Navigator.pop(c), child: const Text('Entendido'))],
        ),
      );
      return;
    }
    await Navigator.push(context, MaterialPageRoute(builder: (_) => RegistrarTratamientoScreen(tarea: labor)));
    if (mounted) _recargar();
  }

  /// MEJ-06: los tres grupos de la labor, en el orden en que hay que atenderlos.
  ///  1. Por reinspeccionar: ya tienen tratamiento y toca ver cómo siguen. Es el trabajo de esta labor.
  ///  2. Por tratar: todavía no tienen tratamiento. Aquí no se pueden tratar (eso va en una labor de
  ///     tratamiento), pero sí se puede cerrar una que resultó falsa alarma.
  ///  3. Ya revisadas en esta labor: quedan a la vista como constancia, sin botones.
  List<Widget> _grupos(_Datos d) {
    final xs = d.afectaciones;
    final porReinspeccionar = xs.where((a) => _sinReinspeccionar(d, a)).toList();
    // Una falsa alarma rechazada por el servidor no la cerró: sigue por tratar, con su aviso de error (DEF-28).
    final porTratar = xs.where((a) => a.activa && a.porTratar && !_reinspeccionEnCola(d, a) && a.eventoDeTarea(_t.id, tipo: 'SEGUIMIENTO') == null).toList();
    final yaRevisadas = xs.where((a) => !porReinspeccionar.contains(a) && !porTratar.contains(a)).toList();

    Widget grupo(String titulo, List<AfectacionEnfermedad> items, {String? nota}) => Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('$titulo · ${items.length}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.primary)),
            if (nota != null)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(nota, style: const TextStyle(fontSize: 12, color: AppColors.textMuted, height: 1.3)),
              ),
            const SizedBox(height: 8),
            for (final a in items)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _TarjetaAfectacion(
                  afectacion: a,
                  tareaId: _t.id,
                  enCola: _reinspeccionGuardada(d, a),
                  onReinspeccionar: () => _reinspeccionar(a),
                  // Solo si hay una labor de tratamiento que alcance a esa planta: el botón hace lo que dice.
                  onTratar: laborDeTratamientoPara(d.labores, a) == null ? null : () => _tratar(a),
                ),
              ),
          ]),
        );

    return [
      if (porReinspeccionar.isNotEmpty) grupo('Por reinspeccionar', porReinspeccionar),
      if (porTratar.isNotEmpty)
        grupo(
          'Por tratar',
          porTratar,
          // MEJ-07: el porqué se explica aquí, una vez, antes de que el usuario lo intente.
          nota: _notaPorTratar(porTratar.where((a) => laborDeTratamientoPara(d.labores, a) == null).length, porTratar.length),
        ),
      if (yaRevisadas.isNotEmpty) grupo('Ya revisadas', yaRevisadas),
    ];
  }

  /// Por qué en «Por tratar» solo se puede cerrar como falsa alarma, y cuándo hay a dónde ir a tratarlas.
  static String _notaPorTratar(int sinLabor, int total) {
    final una = total == 1;
    final base = '${una ? 'Todavía no tiene' : 'Todavía no tienen'} tratamiento, y el tratamiento se registra en una labor de tratamiento, no en esta.';
    if (sinLabor == 0) return '$base «Registrar tratamiento» te lleva a ella.';
    if (sinLabor == total) {
      return una
          ? '$base No tiene una asignada todavía: aquí solo puedes cerrarla si resultó falsa alarma.'
          : '$base Ninguna tiene una asignada todavía: aquí solo puedes cerrarlas si resultaron falsa alarma.';
    }
    return '$base «Registrar tratamiento» te lleva a ella; las que no lo muestran aún no tienen una asignada '
        'y aquí solo se pueden cerrar si resultaron falsa alarma.';
  }

  /// La reinspección guardada en el teléfono para esta afectación, esté esperando turno o rechazada.
  RegistroPendiente? _reinspeccionGuardada(_Datos d, AfectacionEnfermedad a) {
    for (final p in d.pendientes) {
      if (p.operacion == OperacionCola.seguimiento &&
          (a.idLocal != null ? p.dependeDe == a.idLocal : p.carga?['afectacion_id'] == a.registroId)) {
        return p;
      }
    }
    return null;
  }

  /// La reinspección ya está guardada en el teléfono, a la espera de enviarse.
  ///
  /// DEF-28: una que el servidor rechazó no cuenta como hecha. Antes sí, y la labor se daba por reinspeccionada
  /// con un registro que no iba a llegar nunca; hay que quitarlo en Sincronización y volver a registrarlo bien.
  bool _reinspeccionEnCola(_Datos d, AfectacionEnfermedad a) {
    final p = _reinspeccionGuardada(d, a);
    return p != null && !p.conError;
  }

  /// Regla: con plantas concretas no se finaliza sin reinspeccionar sus afectaciones activas.
  /// Si la labor es de todo el lote se piden igual, y finalizar con alguna pendiente exige
  /// una confirmación explícita.
  Future<void> _finalizar(_Datos d) async {
    final faltan = d.afectaciones.where((a) => _sinReinspeccionar(d, a)).length;
    final nFaltan = '$faltan ${faltan == 1 ? 'afectación activa' : 'afectaciones activas'}';
    if (faltan > 0 && !_t.todoElLote) {
      setState(() => _error = 'Falta reinspeccionar $nFaltan.');
      return;
    }
    // DEF-22: sin ningún evento en la labor, la foto del lote es la evidencia (y la hoja sirve de confirmación).
    // Con afectaciones sin reinspeccionar en una labor de todo el lote, primero se confirma eso.
    if (_pideFotoDelLote(d)) {
      final sigue = faltan == 0 ||
          await confirmarAccion(
            context,
            titulo: '¿Finalizar sin reinspeccionar todo?',
            mensaje: 'Quedan $nFaltan del lote sin reinspeccionar.',
            confirmar: 'Finalizar igual',
            icono: Icons.warning_amber_rounded,
            peligro: true,
          );
      if (sigue && mounted && await _pedirFotoDelLote(d) && mounted) await _enviarFinalizar(d);
      return;
    }
    // DEF-19: si al ERP le faltan fotos de esta labor (y no están en camino), se avisa antes en vez de dejar que falle.
    final avisoFotos = avisoFotosLabor(d.fotosFaltan);
    if (avisoFotos != null) {
      setState(() => _error = '$avisoFotos Toma la foto al registrar la afectación o la reinspección.');
      return;
    }
    final hallazgos = d.detectadas + d.hallazgosEnCola;
    final reinspecciones = d.afectaciones.where((a) => a.eventoDeTarea(_t.id, tipo: 'SEGUIMIENTO') != null || _reinspeccionEnCola(d, a)).length;
    final seguro = faltan > 0
        ? await confirmarAccion(
            context,
            titulo: '¿Finalizar sin reinspeccionar todo?',
            mensaje: 'Quedan $nFaltan del lote sin reinspeccionar.',
            confirmar: 'Finalizar igual',
            icono: Icons.warning_amber_rounded,
            peligro: true,
          )
        : await confirmarAccion(
            context,
            titulo: '¿Finalizar labor?',
            mensaje: hallazgos == 0 && reinspecciones == 0
                ? 'Sin hallazgos: las plantas quedan como sanas.'
                : '${hallazgos == 1 ? '1 hallazgo' : '$hallazgos hallazgos'} · ${reinspecciones == 1 ? '1 reinspección' : '$reinspecciones reinspecciones'}',
            confirmar: 'Finalizar',
            icono: Icons.task_alt,
          );
    if (!seguro || !mounted) return;
    await _enviarFinalizar(d);
  }

  /// Sube las fotos de la labor y la finaliza; sin conexión (o con algo de la labor aún en la cola) queda en la cola.
  Future<void> _enviarFinalizar(_Datos d) async {
    setState(() {
      _finalizando = true;
      _error = null;
    });
    Future<void> guardarEnCola() async {
      await _sanidad.encolarFinalizar(_t);
      avisarCambioDeDatos();
      if (!mounted) return;
      await avisarGuardadoSinConexion(context);
      if (mounted) Navigator.pop(context, true);
    }

    try {
      if (d.pendientes.isNotEmpty || sanidadSinConexion.value) {
        await guardarEnCola(); // debe llegar después de lo que esta labor tiene en la cola
        return;
      }
      await FotosEvidencia.instance.subir(forzar: true, tareaId: _t.id); // contrato: las fotos antes de finalizar
      await _erp.finalizarTarea(_t.id);
      avisarCambioDeDatos();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Labor finalizada.')));
      Navigator.pop(context, true);
    } catch (e) {
      if (ApiClient.esReintentable(e)) {
        await guardarEnCola();
      } else if (e is FinalizarEsperaFotos) {
        // DEF-18: las fotos de la labor aún suben: «finalizar» queda en la cola y se reintenta cuando terminen.
        await _sanidad.encolarFinalizar(_t);
        avisarCambioDeDatos();
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message), duration: const Duration(seconds: 6)));
        Navigator.pop(context, true);
      } else if (mounted) {
        setState(() => _error = textoErrorEnvioLabor(e));
      }
    } finally {
      if (mounted) setState(() => _finalizando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_t.tipo)),
      body: VistaCarga<_Datos>(
        carga: _carga,
        error: (e) => ErrorReintentar(error: e, mensaje: textoErrorLabores(e), onReintentar: _recargar),
        datos: (d) => RefreshIndicator(onRefresh: _recargar, child: _contenido(d)),
      ),
    );
  }

  Widget _contenido(_Datos d) {
    final alcance = _t.todoElLote ? 'todo el lote (${d.plantas.length} plantas)' : '${d.plantas.length} ${d.plantas.length == 1 ? 'planta' : 'plantas'}';
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
      children: [
        Panel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${d.lote.nombreLote} · ${d.lote.codigoLote}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.primary)),
            Text('Alcance: $alcance', style: const TextStyle(fontSize: 12.5, color: AppColors.textMuted)),
            if (_t.observacion?.trim().isNotEmpty == true) ...[
              const SizedBox(height: 6),
              Text(_t.observacion!.trim(), style: const TextStyle(fontSize: 13)),
            ],
          ]),
        ),
        // MEJ-06: el título decía «Afectaciones a reinspeccionar» pero la lista traía de todo mezclado:
        // las que faltan por revisar, las que ni siquiera tienen tratamiento y las ya revisadas. Ahora
        // van en tres grupos con su contador, en el orden en que hay que atenderlas, y los vacíos no se
        // muestran.
        if (d.afectaciones.isNotEmpty)
          SeccionInfo(
            titulo: '${_t.todoElLote ? 'Afectaciones del lote' : 'Afectaciones de esta labor'} · ${d.afectaciones.length}',
            icono: Icons.track_changes,
            hijo: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Text(
                  _t.todoElLote ? 'Labor de todo el lote: reinspecciona las activas antes de finalizar.' : 'Reinspecciona cada una antes de finalizar.',
                  style: const TextStyle(fontSize: 12.5, color: AppColors.textMuted),
                ),
              ),
              ..._grupos(d),
            ]),
          ),
        SeccionInfo(
          titulo: 'Nuevas afectaciones',
          icono: Icons.add_circle_outline,
          hijo: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(
              'Registra solo las plantas afectadas; las sanas no se registran. '
              'Registrados en esta labor: ${d.detectadas}${d.hallazgosEnCola == 0 ? '' : ' · sin enviar: ${d.hallazgosEnCola}'}.',
              style: const TextStyle(fontSize: 12.5, color: AppColors.textMuted, height: 1.35),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: d.plantas.isEmpty ? null : () => _registrarHallazgo(d),
              icon: const Icon(Icons.add),
              label: const Text('Registrar afectación'), // mismo nombre que en la portada y en Anona
            ),
          ]),
        ),
        if (_error != null)
          Container(
            margin: const EdgeInsets.only(top: 16),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: AppColors.dangerSoft, borderRadius: BorderRadius.circular(10)),
            child: Semantics(liveRegion: true, child: Text(_error!, style: const TextStyle(color: AppColors.danger))),
          ),
        if (_pideFotoDelLote(d)
                ? 'Sin hallazgos: al finalizar se pide una foto del lote como constancia de la revisión.'
                : avisoFotosLabor(d.fotosFaltan)
            case final aviso?)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Row(children: [
              const Icon(Icons.photo_camera_outlined, size: 18, color: AppColors.textMuted),
              const SizedBox(width: 6),
              Expanded(child: Text(aviso, style: const TextStyle(fontSize: 12.5, color: AppColors.textMuted))),
            ]),
          ),
        // MEJ-08: antes de finalizar se dice qué queda por revisar, sin cambiar la regla para finalizar:
        // la labor se puede cerrar igual, pero el usuario ya sabe qué deja sin hacer.
        // Misma cuenta que la tarjeta de la labor en Labores fitosanitarias.
        if (pendientesDeLabor(_t, d.afectaciones, d.pendientes).porReinspeccionar case final faltan when faltan > 0)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(EstadoSanidad.enSeguimiento.icono, size: 18, color: EstadoSanidad.enSeguimiento.color),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  faltan == 1 ? 'Queda 1 afectación por reinspeccionar.' : 'Quedan $faltan afectaciones por reinspeccionar.',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: EstadoSanidad.enSeguimiento.color),
                ),
              ),
            ]),
          ),
        const SizedBox(height: 20),
        ElevatedButton.icon(
          onPressed: _finalizando || d.deCopiaLocal ? null : () => _finalizar(d),
          icon: const Icon(Icons.task_alt),
          label: Text(_finalizando ? 'Finalizando...' : 'Finalizar labor'),
        ),
      ],
    );
  }
}

class _TarjetaAfectacion extends StatelessWidget {
  final AfectacionEnfermedad afectacion;
  final int tareaId;
  final RegistroPendiente? enCola;
  final VoidCallback onReinspeccionar;
  final VoidCallback? onTratar; // null = no hay labor de tratamiento para esta planta: no se ofrece
  const _TarjetaAfectacion({required this.afectacion, required this.tareaId, required this.enCola, required this.onReinspeccionar, this.onTratar});

  @override
  Widget build(BuildContext context) {
    final a = afectacion;
    final hecho = a.eventoDeTarea(tareaId, tipo: 'SEGUIMIENTO');
    final sev = Severidad.deClave(a.severidad);
    final cola = enCola;
    return Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(a.enfermedad ?? a.tipo.titulo, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.primary)),
        Text(
          '${etiquetaPlantaCorta(a.codigoPlanta)}${sev == null ? '' : ' · Severidad ${sev.etiqueta.toLowerCase()}'} · ${etiquetaEstadoAfectacion(a.estado)}',
          style: const TextStyle(fontSize: 12.5, color: AppColors.textMuted),
        ),
        const SizedBox(height: 8),
        // DEF-28: una reinspección rechazada decía «se enviará al volver la conexión» para siempre. El motivo
        // solo se veía en Sincronización, así que el usuario esperaba un envío que no iba a ocurrir nunca.
        if (cola != null && cola.conError)
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Icon(Icons.error_outline, size: 18, color: AppColors.danger),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                'No se pudo guardar esta reinspección: ${cola.error ?? 'el servidor no la aceptó'}\n'
                'Quítala desde Sincronización y vuelve a registrarla.',
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.danger),
              ),
            ),
          ])
        else if (cola != null)
          const Text('Reinspección guardada: se enviará al volver la conexión.', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.secondaryDark))
        else if (hecho != null)
          Row(children: [
            const Icon(Icons.check_circle, size: 18, color: AppColors.secondaryDark),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                'Reinspeccionada: ${ResultadoSeguimiento.deClave(hecho.resultado)?.etiqueta ?? hecho.resultado}',
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.secondaryDark),
              ),
            ),
          ])
        else if (a.porTratar) ...[
          // DEF-23: lo que sigue es tratarla; la reinspección solo puede cerrarla como falsa alarma.
          // MEJ-07: el porqué va una vez en la nota del grupo «Por tratar», no repetido en cada tarjeta.
          if (onTratar != null) OutlinedButton(onPressed: onTratar, child: const Text('Registrar tratamiento')),
          TextButton(onPressed: onReinspeccionar, child: const Text('Fue falsa alarma')),
        ] else
          OutlinedButton(onPressed: onReinspeccionar, child: const Text('Registrar reinspección')),
      ]),
    );
  }
}

/// DEF-22: hoja para la foto del lote de una inspección sin hallazgos. Usa la misma sección de fotos que los eventos
/// (cámara, 1600 px, uuid por foto). Al guardar, las fotos quedan en la cola del teléfono con el `tarea_id` de la labor
/// (sin evento) y la pantalla sigue con «finalizar». Si se cierra sin guardar, las fotos tomadas se borran.
class _HojaFotoDelLote extends StatefulWidget {
  const _HojaFotoDelLote({required this.tarea, required this.lote, required this.minimo});
  final TareaSanidad tarea;
  final Lote lote;
  final int minimo;

  @override
  State<_HojaFotoDelLote> createState() => _HojaFotoDelLoteState();
}

class _HojaFotoDelLoteState extends State<_HojaFotoDelLote> {
  final _fotos = FotosFormulario();
  bool _guardando = false;
  String? _error;

  @override
  void dispose() {
    _fotos.dispose();
    super.dispose();
  }

  Future<void> _guardar() async {
    setState(() => _guardando = true);
    try {
      await _fotos.encolar(
        eventoLocalId: eventoLocalDeLabor(widget.tarea.id),
        tareaId: widget.tarea.id,
        descripcion: 'Foto del lote · ${widget.lote.nombreLote}',
      );
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (mounted) setState(() => _error = 'No se pudo guardar la foto en el teléfono. Inténtalo de nuevo.');
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: ListenableBuilder(
          listenable: _fotos,
          builder: (context, _) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            const Text('Inspección sin hallazgos', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: AppColors.primary)),
            const SizedBox(height: 6),
            Text(
              'No registraste afectaciones: las plantas de ${widget.lote.nombreLote} quedan como sanas. '
              'Toma una foto del lote como constancia de la revisión; con ella se cierra la labor.',
              style: const TextStyle(fontSize: 13, height: 1.35),
            ),
            SeccionFotos(control: _fotos, minimo: widget.minimo, habilitado: !_guardando, onError: (m) => setState(() => _error = m)),
            if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: const TextStyle(color: AppColors.danger))),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: _guardando || _fotos.fotos.length < widget.minimo ? null : _guardar,
              icon: const Icon(Icons.task_alt),
              label: Text(_guardando ? 'Guardando...' : 'Guardar foto y finalizar'),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Lista con búsqueda: un lote puede tener cientos de plantas.
class _SelectorPlanta extends StatefulWidget {
  final List<Planta> plantas;
  const _SelectorPlanta({required this.plantas});

  @override
  State<_SelectorPlanta> createState() => _SelectorPlantaState();
}

class _SelectorPlantaState extends State<_SelectorPlanta> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final q = _q.trim().toLowerCase();
    final visibles = q.isEmpty ? widget.plantas : widget.plantas.where((p) => p.codigoPlanta.toLowerCase().contains(q)).toList();
    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.75,
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: TextField(
              onChanged: (v) => setState(() => _q = v),
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Buscar planta por código'),
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: Align(alignment: Alignment.centerLeft, child: Text(ayudaFilaColumna, style: TextStyle(fontSize: 12, color: AppColors.textMuted))),
          ),
          Expanded(
            child: visibles.isEmpty
                ? const Center(child: Text('Ninguna planta coincide.', style: TextStyle(color: AppColors.textMuted)))
                : ListView.builder(
                    itemCount: visibles.length,
                    itemBuilder: (_, i) => ListTile(
                      leading: const Icon(Icons.local_florist_outlined, color: AppColors.primaryLight),
                      title: Text(etiquetaPlantaCorta(visibles[i].codigoPlanta)),
                      subtitle: visibles[i].afectacionesActivas > 0 ? Text('${visibles[i].afectacionesActivas} afectación(es) activa(s)') : null,
                      onTap: () => Navigator.pop(context, visibles[i]),
                    ),
                  ),
          ),
        ]),
      ),
    );
  }
}
