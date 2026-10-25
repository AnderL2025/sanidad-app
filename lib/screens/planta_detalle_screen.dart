import 'package:flutter/material.dart';
import '../models/lote.dart';
import '../models/planta.dart';
import '../models/tipo_afectacion.dart';
import '../services/cambios.dart';
import '../services/sanidad_service.dart';
import '../theme/app_theme.dart';
import '../utils/agrupar_enfermedades.dart';
import '../utils/fecha.dart';
import '../utils/seguimiento.dart';
import '../widgets/nivel_badge.dart';
import '../widgets/seccion_info.dart';
import '../widgets/tarjeta_registro.dart';
import 'enfermedad_planta_screen.dart';
import 'plagas_screen.dart';
import 'seguimiento_planta_screen.dart';

/// Ficha de una planta. Separa dos cosas:
///  - Datos generales de la planta (siembra, estado general).
///  - Historial fitosanitario: los EVENTOS registrados (fecha — enfermedad). El estado
///    general no reemplaza al historial: los eventos se conservan aunque la planta se recupere.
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

  Future<_Datos> _cargar() async {
    await _service.cargarReinspeccion();
    final pend = (await _service.obtenerPendientes(tipo: TipoAfectacion.enfermedad))
        .where((r) => r.plantaId == widget.planta.id)
        .map(ItemHistorial.dePendiente)
        .toList();
    final srv = (await _service.obtenerEnfermedadesPorPlanta(widget.planta.id)).map(ItemHistorial.deServidor).toList();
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
    setState(() => _future = _cargar());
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
          registros: g.items,
        ),
      ),
    );
  }

  void _abrirPlagas() {
    Navigator.push(context, MaterialPageRoute(builder: (_) => PlagasScreen(lote: widget.lote, planta: widget.planta)));
  }

  void _abrirSeguimiento() {
    Navigator.push(context, MaterialPageRoute(builder: (_) => SeguimientoPlantaScreen(planta: widget.planta, lote: widget.lote)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Planta ${widget.planta.codigoPlanta}')),
      body: FutureBuilder<_Datos>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
          if (snap.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.wifi_off, size: 44, color: AppColors.textMuted),
                  const SizedBox(height: 12),
                  Text(snap.error.toString(), textAlign: TextAlign.center, style: const TextStyle(color: AppColors.danger)),
                  const SizedBox(height: 16),
                  OutlinedButton.icon(onPressed: _recargar, icon: const Icon(Icons.refresh), label: const Text('Reintentar')),
                ]),
              ),
            );
          }
          return RefreshIndicator(onRefresh: _recargar, child: _contenido(snap.data!));
        },
      ),
    );
  }

  Widget _contenido(_Datos d) {
    final grupos = agruparPorEnfermedad(d.servidor);
    final ultima = d.servidor.isEmpty ? null : d.servidor.first.fecha;
    final reins = calcularReinspeccion(ultima);
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
      children: [
        _DatosPlanta(planta: widget.planta, lote: widget.lote),
        const SizedBox(height: 12),
        Row(children: [
          _Tile(icono: Icons.fact_check_outlined, valor: '${d.servidor.length}', etiqueta: d.servidor.length == 1 ? 'Registro' : 'Registros'),
          const SizedBox(width: 10),
          _Tile(icono: Icons.coronavirus_outlined, valor: '${grupos.length}', etiqueta: grupos.length == 1 ? 'Enfermedad' : 'Enfermedades'),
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
        _AccesoPlagas(total: widget.planta.totalPlagas, ultima: widget.planta.ultimaPlaga, onTap: _abrirPlagas),
        if (reins != null) _ReinspeccionCard(r: reins, onSeguimiento: _abrirSeguimiento),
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
              const Text(
                'Eventos registrados. Se conservan siempre, aunque la planta se recupere.',
                style: TextStyle(fontSize: 12, color: AppColors.textMuted),
              ),
              const SizedBox(height: 12),
              _Eventos(
                items: d.servidor,
                onTap: (i) {
                  final g = grupos.where((x) => x.clave == (i.codigo ?? i.enfermedad)).firstOrNull;
                  if (g != null) _abrirEnfermedad(g);
                },
              ),
            ]),
          ),
        if (grupos.isNotEmpty)
          SeccionInfo(
            titulo: 'Resumen por enfermedad',
            icono: Icons.coronavirus_outlined,
            hijo: Column(children: [
              for (final g in grupos) Padding(padding: const EdgeInsets.only(bottom: 10), child: _TarjetaGrupo(grupo: g, onTap: () => _abrirEnfermedad(g))),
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
  const _DatosPlanta({required this.planta, required this.lote});

  static (Color, Color, String) _estilo(String estado) {
    switch (estado) {
      case 'ENFERMA':
        return (AppColors.danger, AppColors.dangerSoft, 'Enferma');
      case 'EN_PRODUCCION':
        return (AppColors.secondaryDark, AppColors.primarySoft, 'En producción');
      case 'INACTIVA':
        return (AppColors.textMuted, AppColors.surfaceTonal, 'Inactiva');
      default:
        return (AppColors.primaryLight, AppColors.primarySoft, 'Activa');
    }
  }

  @override
  Widget build(BuildContext context) {
    final (fg, bg, etiqueta) = _estilo(planta.estadoPlanta);
    final edad = edadDesde(planta.fechaSiembra);
    return Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(14)),
            child: Icon(Icons.local_florist, color: fg, size: 28),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(planta.codigoPlanta, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: AppColors.primary)),
              Text('${lote.nombreLote} · ${lote.codigoLote}', style: const TextStyle(fontSize: 12.5, color: AppColors.textMuted)),
            ]),
          ),
        ]),
        const SizedBox(height: 14),
        const Divider(height: 1, color: AppColors.border),
        const SizedBox(height: 12),
        _Fila('Fecha de siembra', planta.fechaSiembra == null ? 'Sin dato' : '${fechaCorta(planta.fechaSiembra)}${edad.isEmpty ? '' : ' · $edad'}'),
        const SizedBox(height: 8),
        Row(children: [
          const SizedBox(width: 120, child: Text('Estado general', style: TextStyle(fontSize: 13, color: AppColors.textMuted))),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)),
            child: Text(etiqueta, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: fg)),
          ),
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

/// Aviso de reinspección con acceso directo al apartado de seguimiento.
class _ReinspeccionCard extends StatelessWidget {
  final Reinspeccion r;
  final VoidCallback onSeguimiento;
  const _ReinspeccionCard({required this.r, required this.onSeguimiento});

  @override
  Widget build(BuildContext context) {
    final urgente = r.estado != EstadoReinspeccion.alDia;
    const ambar = Color(0xFF92400E);
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Panel(
        fondo: urgente ? const Color(0xFFFFFBEB) : AppColors.primarySoft,
        borde: urgente ? const Color(0xFFFCD34D) : AppColors.primarySoft,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(urgente ? Icons.notification_important_outlined : Icons.event_available_outlined, color: urgente ? ambar : AppColors.primaryLight),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Reinspección sugerida: ${fechaCortaDt(r.proxima)}', style: TextStyle(fontWeight: FontWeight.w800, color: urgente ? ambar : AppColors.primary)),
                const SizedBox(height: 2),
                Text('${r.texto} · última detección ${haceCuanto(r.ultima)}', style: const TextStyle(fontSize: 12.5, height: 1.35)),
              ]),
            ),
          ]),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: onSeguimiento,
              icon: const Icon(Icons.track_changes, size: 18),
              label: const Text('Ver seguimiento de la planta'),
            ),
          ),
        ]),
      ),
    );
  }
}

/// Historial como lista de eventos: "17 oct 2026 — Alternariosis".
class _Eventos extends StatelessWidget {
  final List<ItemHistorial> items;
  final void Function(ItemHistorial) onTap;
  const _Eventos({required this.items, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (var k = 0; k < items.length; k++)
          InkWell(
            onTap: () => onTap(items[k]),
            child: IntrinsicHeight(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                SizedBox(
                  width: 24,
                  child: Column(children: [
                    Container(
                      margin: const EdgeInsets.only(top: 5),
                      width: 12,
                      height: 12,
                      decoration: BoxDecoration(
                        color: k == 0 ? AppColors.primaryLight : Colors.white,
                        border: Border.all(color: AppColors.primaryLight, width: 2),
                        shape: BoxShape.circle,
                      ),
                    ),
                    if (k < items.length - 1) Expanded(child: Container(width: 2, color: AppColors.border)),
                  ]),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text.rich(TextSpan(children: [
                        TextSpan(text: '${fechaCorta(items[k].fecha)} — ', style: const TextStyle(color: AppColors.textMuted, fontWeight: FontWeight.w600)),
                        TextSpan(text: items[k].enfermedad, style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.primary)),
                      ]), style: const TextStyle(fontSize: 14.5)),
                      if (items[k].observacion != null && items[k].observacion!.trim().isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(items[k].observacion!.trim(), maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, color: AppColors.textMuted, height: 1.3)),
                        ),
                      if (items[k].registradoPor != null && items[k].registradoPor!.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text('Registrado por ${items[k].registradoPor}', style: const TextStyle(fontSize: 11.5, color: AppColors.textMuted)),
                        ),
                    ]),
                  ),
                ),
              ]),
            ),
          ),
      ],
    );
  }
}

class _TarjetaGrupo extends StatelessWidget {
  final GrupoEnfermedad grupo;
  final VoidCallback onTap;
  const _TarjetaGrupo({required this.grupo, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final g = grupo;
    final (fg, bg) = g.nivel != null && g.nivel!.isNotEmpty ? NivelBadge.colores(g.nivel!) : (AppColors.danger, AppColors.dangerSoft);
    final n = g.items.length;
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
              decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
              child: Icon(Icons.coronavirus_outlined, color: fg),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(g.nombre, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: AppColors.primary)),
                if (g.cientifico != null && g.cientifico!.isNotEmpty)
                  Text(g.cientifico!, style: const TextStyle(fontSize: 12, fontStyle: FontStyle.italic, color: AppColors.textMuted)),
                const SizedBox(height: 6),
                Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  if (g.nivel != null && g.nivel!.isNotEmpty) NivelBadge(g.nivel!),
                  Text(
                    '$n ${n == 1 ? 'detección' : 'detecciones'} · última ${fechaCorta(g.items.first.fecha)}',
                    style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
                  ),
                ]),
              ]),
            ),
            const Icon(Icons.chevron_right, color: AppColors.textMuted),
          ]),
        ),
      ),
    );
  }
}


/// Acceso a las plagas registradas en la planta (se consultan en su propia pantalla).
class _AccesoPlagas extends StatelessWidget {
  final int total;
  final String? ultima;
  final VoidCallback onTap;
  const _AccesoPlagas({required this.total, required this.ultima, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: AppColors.border)),
            child: Row(children: [
              Icon(TipoAfectacion.plaga.icono, color: AppColors.primary),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Plagas de la planta', style: TextStyle(fontWeight: FontWeight.w700)),
                  Text(
                    total == 0 ? 'Sin plagas registradas' : '$total ${total == 1 ? 'registro' : 'registros'} · última ${haceCuanto(ultima)}',
                    style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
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
