import 'dart:async';
import 'dart:math' as math;
import '../widgets/estado_planta_chip.dart';
import '../models/estado_sanidad.dart';
import '../utils/planta.dart';
import 'package:material_ui/material_ui.dart';
import '../models/afectacion_enfermedad.dart';
import '../models/lote.dart';
import '../models/planta.dart';
import '../models/registro_pendiente.dart';
import '../services/cambios.dart';
import '../services/carga_local_primero.dart';
import '../services/sanidad_service.dart';
import '../theme/app_theme.dart';
import '../widgets/error_reintentar.dart';
import '../widgets/vista_carga.dart';
import '../utils/agrupar_enfermedades.dart';
import '../utils/fecha.dart';
import '../utils/linea_de_vida.dart';
import '../widgets/barra_de_vida.dart';
import '../widgets/linea_de_vida.dart';
import '../widgets/botones_barra.dart';
import '../widgets/filtros_historial.dart';
import '../widgets/seccion_info.dart';
import '../widgets/tarjeta_registro.dart';
import 'chatbot_screen.dart';
import 'enfermedad_planta_screen.dart';

/// Ficha de una planta. Separa dos cosas:
///  - Datos generales de la planta (siembra y su estado según las afectaciones).
///  - Historial fitosanitario: los EVENTOS registrados (fecha — enfermedad). El estado
///    no reemplaza al historial: los eventos se conservan aunque la planta se recupere.
class PlantaDetalleScreen extends StatefulWidget {
  final Planta planta;
  final Lote lote;
  const PlantaDetalleScreen({super.key, required this.planta, required this.lote});

  @override
  State<PlantaDetalleScreen> createState() => _PlantaDetalleScreenState();
}

class _Datos {
  _Datos(this.servidor, this.pendientes, this.afectaciones);
  final List<ItemHistorial> servidor; // del más reciente al más antiguo
  final List<ItemHistorial> pendientes;
  final List<AfectacionEnfermedad> afectaciones; // tal como llegan: las necesita la línea de vida
}

class _PlantaDetalleScreenState extends State<PlantaDetalleScreen> {
  final _service = SanidadService();
  late CargaLocalPrimero<_Datos> _carga = CargaLocalPrimero(_cargar); // LENT-01
  FiltroHistorial _filtro = const FiltroHistorial();
  final _pasos = <String, GlobalKey>{}; // clave del paso → su lugar en la línea de vida, para llegar desde la barra
  String? _resaltado; // el paso al que acaba de llevar una marca de la barra
  Timer? _finResalte;

  GlobalKey _claveDe(String clave) => _pasos.putIfAbsent(clave, GlobalKey.new);

  /// Baja hasta el capítulo de esa afectación (su detección). Sin animación si el teléfono pide reducir movimiento.
  void _irACapitulo(int id) => _irAPaso('d$id', alineacion: 0.1);

  /// Baja hasta un paso de la línea de vida. Con [resaltar], lo marca un momento (la marca de la barra lleva aquí).
  void _irAPaso(String clave, {double alineacion = 0.3, bool resaltar = false}) {
    final ctx = _pasos[clave]?.currentContext;
    if (ctx == null) return; // oculto por el filtro
    final quieto = MediaQuery.disableAnimationsOf(context);
    Scrollable.ensureVisible(ctx, alignment: alineacion, duration: quieto ? Duration.zero : const Duration(milliseconds: 350), curve: Curves.easeOut);
    if (!resaltar) return;
    _finResalte?.cancel();
    setState(() => _resaltado = clave);
    _finResalte = Timer(const Duration(milliseconds: 1600), () {
      if (mounted) setState(() => _resaltado = null);
    });
  }

  Future<_Datos> _cargar() async {
    // LENT-01: la cola del teléfono se lee mientras se espera al servidor.
    final r = await Future.wait<List<Object>>([
      _service.obtenerHistorialPorPlanta(widget.planta.id, loteId: widget.planta.loteId),
      _service.obtenerPendientes(),
    ]);
    final pend = r[1]
        .cast<RegistroPendiente>()
        .where((p) => p.esDeteccion && p.plantaId == widget.planta.id)
        .map(ItemHistorial.dePendiente)
        .toList();
    final afectaciones = r[0].cast<AfectacionEnfermedad>();
    final srv = afectaciones.map(ItemHistorial.deServidor).toList();
    return _Datos(srv, pend, afectaciones);
  }

  @override
  void initState() {
    super.initState();
    cambiosDeDatos.addListener(_alCambiarDatos);
  }

  @override
  void dispose() {
    cambiosDeDatos.removeListener(_alCambiarDatos);
    _finResalte?.cancel();
    super.dispose();
  }

  void _alCambiarDatos() {
    if (mounted) _recargar();
  }

  Future<void> _recargar() async {
    setState(() => _carga = CargaLocalPrimero(_cargar, usarLocal: false));
    await _carga.listo;
  }

  void _abrirEnfermedad(GrupoEnfermedad g) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => EnfermedadPlantaScreen(
          nombre: g.nombre,
          codigo: g.codigo,
          cientifico: g.cientifico,
          nivel: g.nivel,
          codigoPlanta: widget.planta.codigoPlanta,
          tipo: g.tipo,
          registros: g.items,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: _barraSuperior(context),
      body: VistaCarga<_Datos>(
        carga: _carga,
        error: (e) => ErrorReintentar(error: e, onReintentar: _recargar),
        datos: (d) => RefreshIndicator(onRefresh: _recargar, child: _contenido(d)),
      ),
    );
  }

  /// Acabado: el título se cortaba («Fila 2 · Column…»). Se le da más ancho (menos margen junto a la flecha y a los
  /// iconos, que conservan sus 48 dp) y, si aun así no cabe en una línea, baja a dos y la barra crece. Si una sola
  /// palabra no cabe ni así (letra muy grande o un código sin fila y columna), se achica lo justo para que se vea entera.
  PreferredSizeWidget _barraSuperior(BuildContext context) {
    const espacio = 4.0; // a cada lado del título
    final titulo = etiquetaPlanta(widget.planta.codigoPlanta);
    final tema = Theme.of(context);
    final estilo = (tema.appBarTheme.titleTextStyle ?? tema.textTheme.titleLarge ?? const TextStyle(fontSize: 22)).copyWith(color: Colors.white);
    final escala = MediaQuery.textScalerOf(context);
    final ancho = math.max(40.0, MediaQuery.sizeOf(context).width - kToolbarHeight - 2 * kMinInteractiveDimension - 2 * espacio);
    final tamano = estilo.fontSize ?? 22;
    TextScaler escalaCon(double f) => f == 1 ? escala : TextScaler.linear(escala.scale(tamano) / tamano * f);
    TextPainter medir(double f) =>
        TextPainter(text: TextSpan(text: titulo, style: estilo), textScaler: escalaCon(f), textDirection: TextDirection.ltr, maxLines: 2)
          ..layout(maxWidth: ancho);
    var factor = 1.0;
    var medida = medir(factor);
    // Cabe si ninguna palabra se parte (la más ancha entra en el ancho) y no pasa de dos líneas.
    while ((medida.didExceedMaxLines || medida.minIntrinsicWidth > ancho) && factor > 0.3) {
      medida.dispose();
      factor *= 0.9;
      medida = medir(factor);
    }
    final alto = math.max(kToolbarHeight, medida.height + 16);
    medida.dispose();
    return AppBar(
      toolbarHeight: alto,
      titleSpacing: espacio,
      title: Text(
        titulo,
        maxLines: 2,
        softWrap: true,
        textScaler: escalaCon(factor),
      ),
      actions: [
        BotonFiltroHistorial(filtro: _filtro, onCambio: (f) => setState(() => _filtro = f)),
        const BotonAyudaEstados(),
      ],
    );
  }

  Widget _contenido(_Datos d) {
    final grupos = agruparPorEnfermedad(d.servidor);
    final ultima = d.servidor.isEmpty ? null : d.servidor.first.fecha;
    final visibles = d.servidor.where((i) => _filtro.cumple(i.tipo, i.fecha)).toList();
    // MEJ-01: la línea respeta el filtro de la barra superior, igual que antes las tarjetas. El filtro solo
    // oculta afectaciones: los tramos sanos se cuentan con todas, para no decir «sana» cuando no lo estaba.
    final nodos = construirLineaDeVida(
      d.afectaciones,
      hoyEcuador(),
      fechaSiembra: widget.planta.fechaSiembra,
      fechaInicioRegistro: widget.lote.fechaInicioRegistro,
      incluir: (a) => _filtro.cumple(a.tipo, a.fechaDeteccion),
    );
    final hayPasos = nodos.any((n) => n.registroId != null);
    // La barra cuenta toda la vida de la planta: no se filtra.
    final vida = resumenDeVida(d.afectaciones, hoyEcuador(),
        fechaSiembra: widget.planta.fechaSiembra, fechaInicioRegistro: widget.lote.fechaInicioRegistro);
    // Una columna y no un ListView: el ListView construye solo lo que está cerca de la pantalla, y la barra tiene que
    // poder llevar a un capítulo que aún no se ve.
    return SingleChildScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _DatosPlanta(planta: widget.planta, lote: widget.lote, estado: estadoDesdeAfectaciones(d.servidor.map((i) => i.estadoAfectacion))),
        // Con la barra de vida estas cifras se repetían (y contaban también las anuladas, así que podían no coincidir):
        // solo se muestran si la planta no tiene barra.
        if (vida == null) ...[
          const SizedBox(height: 12),
          Row(children: [
            _Tile(icono: Icons.fact_check_outlined, valor: '${d.servidor.length}', etiqueta: d.servidor.length == 1 ? 'Afectación' : 'Afectaciones'),
            const SizedBox(width: 10),
            _Tile(icono: Icons.event_outlined, valor: ultima == null ? '—' : haceCuanto(ultima), etiqueta: 'Última detección', pequeno: true),
          ]),
        ],
        if (d.pendientes.isNotEmpty)
          SeccionInfo(
            titulo: 'Pendientes de enviar · ${d.pendientes.length}',
            icono: Icons.cloud_upload_outlined,
            color: const Color(0xFF92400E),
            hijo: Column(children: [
              for (final i in d.pendientes) Padding(padding: const EdgeInsets.only(bottom: 10), child: TarjetaRegistro(item: i, mostrarPlanta: false)),
            ]),
          ),
        if (grupos.isEmpty && d.pendientes.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 36),
            child: Column(children: [
              Icon(Icons.verified_outlined, size: 48, color: AppColors.secondaryDark),
              SizedBox(height: 10),
              Text('Sin eventos fitosanitarios', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              SizedBox(height: 4),
              Text('Cuando se registre una afectación aparecerá aquí.', textAlign: TextAlign.center, style: TextStyle(color: AppColors.textMuted)),
            ]),
          ),
        if (d.servidor.isNotEmpty)
          SeccionInfo(
            titulo: 'Historial fitosanitario',
            icono: Icons.history,
            hijo: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (vida != null) ...[
                BarraDeVida(resumen: vida, onTocarAfectacion: _irACapitulo, onTocarMarca: (c) => _irAPaso(c, resaltar: true)),
                const SizedBox(height: 14),
              ],
              const Text(
                'Lo que le ha pasado a esta planta, del primer registro al último. Toca un paso para ver su ficha.',
                style: TextStyle(fontSize: 12, color: AppColors.textMuted, height: 1.35),
              ),
              const SizedBox(height: 12),
              // Las anuladas cuentan en el filtro pero no en la línea: si solo quedan esas, tampoco hay nada que ver.
              if (visibles.isEmpty || !hayPasos)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 20),
                  child: Center(
                    child: Text(
                      _filtro.tipo == null && _filtro.rango == null ? 'Sus registros fueron anulados.' : 'Nada coincide con estos filtros.',
                      style: const TextStyle(color: AppColors.textMuted),
                    ),
                  ),
                )
              else
                LineaDeVida(
                  nodos: nodos,
                  claveDe: _claveDe,
                  resaltado: _resaltado,
                  onTocarAfectacion: (id) {
                    final clave = d.servidor.where((i) => i.afectacionId == id).map((i) => i.clave).firstOrNull;
                    final g = grupos.where((x) => x.clave == clave).firstOrNull;
                    if (g != null) _abrirEnfermedad(g);
                  },
                ),
            ]),
          ),
        if (grupos.isNotEmpty) _asistente(grupos.first),
      ]),
    );
  }

  /// DEF-25: preguntas a Anona sobre la afectación más reciente de esta planta. Antes decía «Próximamente» aunque el
  /// asistente ya existía; ahora cada pregunta abre el chat con el lote de la planta y se envía tal cual.
  Widget _asistente(GrupoEnfermedad g) {
    final preguntas = [
      '¿Cómo manejo ${g.nombre}?',
      '¿Qué productos hay registrados para ${g.nombre}?',
      if (g.items.length > 1) '¿Por qué volvió a aparecer ${g.nombre}?',
      '¿Qué condiciones favorecen ${g.nombre}?',
    ];
    return SeccionInfo(
      titulo: 'Pregúntale a Anona',
      icono: Icons.smart_toy_outlined,
      hijo: Panel(
        fondo: AppColors.surfaceTonal,
        borde: AppColors.surfaceTonal,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text(
            'Toca una pregunta: Anona responde con la base de conocimientos y los datos de este lote. Necesita conexión.',
            style: TextStyle(fontSize: 12.5, height: 1.35),
          ),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final q in preguntas)
              ActionChip(
                label: Text(q, style: const TextStyle(fontSize: 12)),
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => ChatbotScreen(loteInicial: widget.lote, preguntaInicial: q)),
                ),
              ),
          ]),
        ]),
      ),
    );
  }
}

/// Datos generales de la planta, separados del historial fitosanitario.
class _DatosPlanta extends StatelessWidget {
  final Planta planta;
  final Lote lote;
  final EstadoSanidad estado;
  const _DatosPlanta({required this.planta, required this.lote, required this.estado});

  @override
  Widget build(BuildContext context) {
    final edad = edadDesde(planta.fechaSiembra);
    return Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(color: estado.fondo, borderRadius: BorderRadius.circular(14)),
            child: Icon(Icons.local_florist, color: estado.color, size: 28),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(etiquetaPlanta(planta.codigoPlanta), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: AppColors.primary)),
              Text('${lote.nombreLote} · ${planta.codigoPlanta}', style: const TextStyle(fontSize: 12.5, color: AppColors.textMuted)),
            ]),
          ),
        ]),
        const SizedBox(height: 14),
        const Divider(height: 1, color: AppColors.border),
        const SizedBox(height: 12),
        _Fila('Fecha de siembra', planta.fechaSiembra == null ? 'Sin dato' : '${fechaCorta(planta.fechaSiembra)}${edad.isEmpty ? '' : ' · $edad'}'),
        const SizedBox(height: 8),
        Row(children: [
          const SizedBox(width: 120, child: Text('Estado', style: TextStyle(fontSize: 13, color: AppColors.textMuted))),
          Flexible(child: EstadoPlantaChip(estado)),
        ]),
      ]),
    );
  }
}

class _Fila extends StatelessWidget {
  final String etiqueta;
  final String valor;
  const _Fila(this.etiqueta, this.valor);

  @override
  Widget build(BuildContext context) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(width: 120, child: Text(etiqueta, style: const TextStyle(fontSize: 13, color: AppColors.textMuted))),
        Expanded(child: Text(valor, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600))),
      ]);
}

class _Tile extends StatelessWidget {
  final IconData icono;
  final String valor;
  final String etiqueta;
  final bool pequeno;
  const _Tile({required this.icono, required this.valor, required this.etiqueta, this.pequeno = false});

  @override
  Widget build(BuildContext context) => Expanded(
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(AppForma.casilla), border: Border.all(color: AppColors.border)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icono, size: 18, color: AppColors.primaryLight),
            const SizedBox(height: 6),
            Text(valor, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: pequeno ? 15 : 22, fontWeight: FontWeight.w800, color: AppColors.primary)),
            Text(etiqueta, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, color: AppColors.textMuted)),
          ]),
        ),
      );
}
