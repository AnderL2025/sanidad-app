import 'package:flutter/material.dart';
import '../models/lote.dart';
import '../models/planta.dart';
import '../services/sanidad_service.dart';
import '../theme/app_theme.dart';
import '../utils/fecha.dart';
import '../utils/orden.dart';
import '../widgets/nivel_badge.dart';
import '../widgets/seccion_info.dart';
import '../widgets/tarjeta_registro.dart';
import 'enfermedad_planta_screen.dart';
import 'registrar_afectacion_screen.dart';

/// Ficha de una planta: estado, resumen de sus afectaciones, enfermedades detectadas
/// (de la más grave a la más leve), línea de tiempo y seguimiento sugerido.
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

/// Todas las detecciones de una misma enfermedad en esta planta.
class _Grupo {
  _Grupo(this.clave, this.nombre);
  final String clave;
  final String nombre;
  String? codigo;
  String? cientifico;
  String? nivel;
  final List<ItemHistorial> items = [];
}

class _PlantaDetalleScreenState extends State<PlantaDetalleScreen> {
  final _service = SanidadService();
  late Future<_Datos> _future = _cargar();

  Future<_Datos> _cargar() async {
    final pend = (await _service.obtenerPendientes())
        .where((r) => r.plantaId == widget.planta.id)
        .map(ItemHistorial.dePendiente)
        .toList();
    final srv = (await _service.obtenerEnfermedadesPorPlanta(widget.planta.id)).map(ItemHistorial.deServidor).toList();
    return _Datos(srv, pend);
  }

  Future<void> _recargar() async {
    setState(() => _future = _cargar());
    try {
      await _future;
    } catch (_) {}
  }

  List<_Grupo> _agrupar(List<ItemHistorial> items) {
    final m = <String, _Grupo>{};
    for (final i in items) {
      final k = i.codigo ?? i.enfermedad;
      final g = m.putIfAbsent(k, () => _Grupo(k, i.enfermedad));
      g.codigo ??= i.codigo;
      g.cientifico ??= i.cientifico;
      g.nivel ??= i.nivel;
      g.items.add(i);
    }
    // Las más graves primero; a igual nivel, la más frecuente y luego la más reciente.
    return m.values.toList()
      ..sort((a, b) {
        var c = rangoNivel(a.nivel).compareTo(rangoNivel(b.nivel));
        if (c != 0) return c;
        c = b.items.length.compareTo(a.items.length);
        if (c != 0) return c;
        return (b.items.first.fecha ?? '').compareTo(a.items.first.fecha ?? '');
      });
  }

  void _abrirEnfermedad(_Grupo g) {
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
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => RegistrarAfectacionScreen(lote: widget.lote, planta: widget.planta)),
        ).then((_) => _recargar()),
        icon: const Icon(Icons.add),
        label: const Text('Registrar afectación'),
      ),
    );
  }

  Widget _contenido(_Datos d) {
    final p = widget.planta;
    final grupos = _agrupar(d.servidor);
    final ultima = d.servidor.isEmpty ? null : d.servidor.first.fecha;
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 96),
      children: [
        _Cabecera(planta: p, lote: widget.lote),
        const SizedBox(height: 12),
        Row(children: [
          _Tile(icono: Icons.fact_check_outlined, valor: '${d.servidor.length}', etiqueta: d.servidor.length == 1 ? 'Registro' : 'Registros'),
          const SizedBox(width: 10),
          _Tile(icono: Icons.coronavirus_outlined, valor: '${grupos.length}', etiqueta: grupos.length == 1 ? 'Enfermedad' : 'Enfermedades'),
          const SizedBox(width: 10),
          _Tile(icono: Icons.event_outlined, valor: ultima == null ? '—' : haceCuanto(ultima), etiqueta: 'Última detección', pequeno: true),
        ]),
        if (d.pendientes.isNotEmpty) ...[
          SeccionInfo(
            titulo: 'Pendientes de enviar · ${d.pendientes.length}',
            icono: Icons.cloud_upload_outlined,
            color: const Color(0xFF92400E),
            hijo: Column(children: [
              for (final i in d.pendientes)
                Padding(padding: const EdgeInsets.only(bottom: 10), child: TarjetaRegistro(item: i, mostrarPlanta: false)),
            ]),
          ),
        ],
        if (d.servidor.isNotEmpty) _seguimiento(ultima!),
        if (grupos.isEmpty && d.pendientes.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 36),
            child: Column(children: [
              Icon(Icons.verified_outlined, size: 48, color: AppColors.secondaryDark),
              SizedBox(height: 10),
              Text('Sin registros de enfermedad', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              SizedBox(height: 4),
              Text('Cuando se registre una afectación aparecerá aquí.', textAlign: TextAlign.center, style: TextStyle(color: AppColors.textMuted)),
            ]),
          ),
        if (grupos.isNotEmpty)
          SeccionInfo(
            titulo: 'Enfermedades detectadas',
            icono: Icons.coronavirus_outlined,
            hijo: Column(children: [
              for (final g in grupos) Padding(padding: const EdgeInsets.only(bottom: 10), child: _TarjetaGrupo(grupo: g, onTap: () => _abrirEnfermedad(g))),
            ]),
          ),
        if (d.servidor.length > 1)
          SeccionInfo(
            titulo: 'Línea de tiempo',
            icono: Icons.timeline,
            hijo: _Timeline(items: d.servidor, onTap: (i) {
              final g = _agrupar(d.servidor).where((x) => x.clave == (i.codigo ?? i.enfermedad)).firstOrNull;
              if (g != null) _abrirEnfermedad(g);
            }),
          ),
        if (grupos.isNotEmpty) _asistente(grupos.first),
      ],
    );
  }

  /// Seguimiento sugerido: la guía de prácticas preventivas indica monitoreo semanal.
  Widget _seguimiento(String ultima) {
    final dias = diasDesde(ultima);
    final toca = dias >= 7;
    final proxima = parseFecha(ultima)!.add(const Duration(days: 7));
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Panel(
        fondo: toca ? const Color(0xFFFFFBEB) : AppColors.primarySoft,
        borde: toca ? const Color(0xFFFCD34D) : AppColors.primarySoft,
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(toca ? Icons.notification_important_outlined : Icons.event_available_outlined, color: toca ? const Color(0xFF92400E) : AppColors.primaryLight),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(toca ? 'Conviene reinspeccionar' : 'Seguimiento al día',
                  style: TextStyle(fontWeight: FontWeight.w800, color: toca ? const Color(0xFF92400E) : AppColors.primary)),
              const SizedBox(height: 2),
              Text(
                toca
                    ? 'Han pasado $dias días desde la última detección. Las buenas prácticas indican monitoreo semanal para ver si la afectación avanzó o cedió.'
                    : 'Detección ${haceCuanto(ultima)}. Próxima inspección sugerida: ${fechaCortaDt(proxima)} (monitoreo semanal).',
                style: const TextStyle(fontSize: 12.5, height: 1.35),
              ),
            ]),
          ),
        ]),
      ),
    );
  }

  /// Marcador del futuro asistente: muestra preguntas de ejemplo con el contexto de esta planta.
  Widget _asistente(_Grupo g) {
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
          Row(children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(color: AppColors.primary, borderRadius: BorderRadius.circular(8)),
              child: const Text('Próximamente', style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
            ),
          ]),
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

class _Cabecera extends StatelessWidget {
  final Planta planta;
  final Lote lote;
  const _Cabecera({required this.planta, required this.lote});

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
      child: Row(children: [
        Container(
          width: 56,
          height: 56,
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(14)),
          child: Icon(Icons.local_florist, color: fg, size: 28),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text('Planta ${planta.codigoPlanta}', style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: AppColors.primary))),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)),
                child: Text(etiqueta, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: fg)),
              ),
            ]),
            const SizedBox(height: 3),
            Text('${lote.nombreLote} · ${lote.codigoLote}', style: const TextStyle(fontSize: 12.5, color: AppColors.textMuted)),
            if (planta.fechaSiembra != null)
              Text('Sembrada el ${fechaCorta(planta.fechaSiembra)}${edad.isEmpty ? '' : ' · $edad'}',
                  style: const TextStyle(fontSize: 12.5, color: AppColors.textMuted)),
          ]),
        ),
      ]),
    );
  }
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

class _TarjetaGrupo extends StatelessWidget {
  final _Grupo grupo;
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

/// Línea de tiempo compacta: cuándo se detectó cada cosa, sin repetir toda la ficha.
class _Timeline extends StatelessWidget {
  final List<ItemHistorial> items;
  final void Function(ItemHistorial) onTap;
  const _Timeline({required this.items, required this.onTap});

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
                      Text(fechaCorta(items[k].fecha), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.textMuted)),
                      Text(items[k].enfermedad, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                      if (items[k].observacion != null && items[k].observacion!.trim().isNotEmpty)
                        Text(items[k].observacion!.trim(), maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, color: AppColors.textMuted, height: 1.3)),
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
