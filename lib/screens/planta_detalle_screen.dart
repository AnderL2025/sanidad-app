import '../widgets/estado_planta_chip.dart';
import '../models/estado_sanidad.dart';
import '../utils/planta.dart';
import 'package:material_ui/material_ui.dart';
import '../models/lote.dart';
import '../models/planta.dart';
import '../services/cambios.dart';
import '../services/sanidad_service.dart';
import '../theme/app_theme.dart';
import '../widgets/error_reintentar.dart';
import '../utils/agrupar_enfermedades.dart';
import '../utils/fecha.dart';
import '../widgets/botones_barra.dart';
import '../widgets/filtros_historial.dart';
import '../widgets/seccion_info.dart';
import '../widgets/tarjeta_registro.dart';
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
  _Datos(this.servidor, this.pendientes);
  final List<ItemHistorial> servidor; // del más reciente al más antiguo
  final List<ItemHistorial> pendientes;
}

class _PlantaDetalleScreenState extends State<PlantaDetalleScreen> {
  final _service = SanidadService();
  late Future<_Datos> _future = _cargar();
  FiltroHistorial _filtro = const FiltroHistorial();

  Future<_Datos> _cargar() async {
    final pend = (await _service.obtenerPendientes())
        .where((r) => r.esDeteccion && r.plantaId == widget.planta.id)
        .map(ItemHistorial.dePendiente)
        .toList();
    final srv = (await _service.obtenerHistorialPorPlanta(widget.planta.id, loteId: widget.planta.loteId)).map(ItemHistorial.deServidor).toList();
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
    setState(() {
      _future = _cargar();
    });
    try {
      await _future;
    } catch (_) {}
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
      appBar: AppBar(title: Text(etiquetaPlanta(widget.planta.codigoPlanta)), actions: [
        BotonFiltroHistorial(filtro: _filtro, onCambio: (f) => setState(() => _filtro = f)),
        const BotonAyudaEstados(),
      ]),
      body: FutureBuilder<_Datos>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
          if (snap.hasError) {
            return ErrorReintentar(error: snap.error, onReintentar: _recargar);
          }
          return RefreshIndicator(onRefresh: _recargar, child: _contenido(snap.data!));
        },
      ),
    );
  }

  Widget _contenido(_Datos d) {
    final grupos = agruparPorEnfermedad(d.servidor);
    final ultima = d.servidor.isEmpty ? null : d.servidor.first.fecha;
    final visibles = d.servidor.where((i) => _filtro.cumple(i.tipo, i.fecha)).toList();
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
      children: [
        _DatosPlanta(planta: widget.planta, lote: widget.lote, estado: estadoDesdeAfectaciones(d.servidor.map((i) => i.estadoAfectacion))),
        const SizedBox(height: 12),
        Row(children: [
          _Tile(icono: Icons.fact_check_outlined, valor: '${d.servidor.length}', etiqueta: d.servidor.length == 1 ? 'Afectación' : 'Afectaciones'),
          const SizedBox(width: 10),
          _Tile(icono: Icons.event_outlined, valor: ultima == null ? '—' : haceCuanto(ultima), etiqueta: 'Última detección', pequeno: true),
        ]),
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
              const Text('Toca una tarjeta para ver su ficha.', style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
              const SizedBox(height: 10),
              if (visibles.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 20),
                  child: Center(child: Text('Nada coincide con estos filtros.', style: TextStyle(color: AppColors.textMuted))),
                ),
              for (final i in visibles)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () {
                      final g = grupos.where((x) => x.clave == i.clave).firstOrNull;
                      if (g != null) _abrirEnfermedad(g);
                    },
                    child: TarjetaRegistro(item: i, mostrarPlanta: false),
                  ),
                ),
            ]),
          ),
        if (grupos.isNotEmpty) _asistente(grupos.first),
      ],
    );
  }

  /// Marcador del futuro asistente: muestra preguntas de ejemplo con el contexto de esta planta.
  Widget _asistente(GrupoEnfermedad g) {
    final preguntas = [
      '¿Cómo manejo ${g.nombre}?',
      '¿Qué productos hay registrados para ${g.nombre}?',
      if (g.items.length > 1) '¿Por qué volvió a aparecer ${g.nombre}?',
      '¿Qué condiciones favorecen ${g.nombre}?',
    ];
    return SeccionInfo(
      titulo: 'Asistente fitosanitario',
      icono: Icons.smart_toy_outlined,
      hijo: Panel(
        fondo: AppColors.surfaceTonal,
        borde: AppColors.surfaceTonal,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(color: AppColors.primary, borderRadius: BorderRadius.circular(8)),
            child: const Text('Próximamente', style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
          ),
          const SizedBox(height: 8),
          const Text(
            'Pregunta sobre esta planta y recibe una respuesta basada en la base de conocimientos validada y en su historial.',
            style: TextStyle(fontSize: 12.5, height: 1.35),
          ),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final q in preguntas)
              ActionChip(
                label: Text(q, style: const TextStyle(fontSize: 12)),
                onPressed: () {
                  final m = ScaffoldMessenger.of(context);
                  m.hideCurrentSnackBar();
                  m.showSnackBar(const SnackBar(content: Text('El asistente fitosanitario estará disponible próximamente.')));
                },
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
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.border)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icono, size: 18, color: AppColors.primaryLight),
            const SizedBox(height: 6),
            Text(valor, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: pequeno ? 15 : 22, fontWeight: FontWeight.w800, color: AppColors.primary)),
            Text(etiqueta, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, color: AppColors.textMuted)),
          ]),
        ),
      );
}
