import 'package:flutter/material.dart';
import '../models/afectacion_enfermedad.dart';
import '../models/condicion_ambiental.dart';
import '../models/lote.dart';
import '../models/planta.dart';
import '../models/registro_pendiente.dart';
import '../models/tipo_afectacion.dart';
import '../services/cambios.dart';
import '../services/sanidad_service.dart';
import '../theme/app_theme.dart';
import '../utils/fecha.dart';
import '../utils/orden.dart';
import '../widgets/condiciones_card.dart';
import '../widgets/nivel_badge.dart';
import '../widgets/seccion_info.dart';
import 'planta_detalle_screen.dart';
import 'plagas_screen.dart';

/// Historial de un lote: panel resumen (plantas, con registros, última registrada) y la
/// lista de plantas en orden. La enfermedad se ve al entrar a cada planta.
class HistorialLoteScreen extends StatefulWidget {
  final Lote lote;
  const HistorialLoteScreen({super.key, required this.lote});

  @override
  State<HistorialLoteScreen> createState() => _HistorialLoteScreenState();
}

class _Datos {
  _Datos(this.plantas, this.registros, this.pendientes, this.condiciones);
  final List<Planta> plantas;
  final List<AfectacionEnfermedad> registros;
  final List<RegistroPendiente> pendientes;
  final List<CondicionAmbiental> condiciones;
}

enum _Filtro { todas, conRegistros, sinRegistros }

class _HistorialLoteScreenState extends State<HistorialLoteScreen> {
  final _service = SanidadService();
  late Future<_Datos> _future = _cargar();
  _Filtro _filtro = _Filtro.todas;

  Future<_Datos> _cargar() async {
    final pend = (await _service.obtenerPendientes(tipo: TipoAfectacion.enfermedad)).where((r) => r.loteId == widget.lote.id).toList();
    final res = await Future.wait([
      _service.obtenerPlantasPorLote(widget.lote.id),
      _service.obtenerEnfermedadesPorLote(widget.lote.id),
    ]);
    // Los sensores son un extra: si fallan o no existen, el historial sigue funcionando.
    List<CondicionAmbiental> cond = const [];
    try {
      cond = await _service.obtenerCondiciones(widget.lote.id);
    } catch (_) {}
    return _Datos(res[0] as List<Planta>, res[1] as List<AfectacionEnfermedad>, pend, cond);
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

  void _abrirPlanta(Planta p) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => PlantaDetalleScreen(planta: p, lote: widget.lote)))
        .then((_) => _recargar());
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.lote.nombreLote),
        actions: [
          IconButton(
            tooltip: 'Plagas del lote',
            icon: Icon(TipoAfectacion.plaga.icono),
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => PlagasScreen(lote: widget.lote))),
          ),
        ],
      ),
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
    // Registros por planta (el servidor ya los entrega del más reciente al más antiguo).
    final porPlanta = <int, List<AfectacionEnfermedad>>{};
    for (final r in d.registros) {
      if (r.plantaId != null) (porPlanta[r.plantaId!] ??= []).add(r);
    }
    final pendPorPlanta = <int, int>{};
    for (final p in d.pendientes) {
      pendPorPlanta[p.plantaId] = (pendPorPlanta[p.plantaId] ?? 0) + 1;
    }
    final afectadas = d.plantas.where((p) => (porPlanta[p.id]?.isNotEmpty ?? false)).toList();

    // Última planta registrada: la detección más reciente del lote.
    AfectacionEnfermedad? ultima;
    for (final r in d.registros) {
      if (ultima == null ||
          (r.fechaDeteccion ?? '').compareTo(ultima.fechaDeteccion ?? '') > 0 ||
          ((r.fechaDeteccion ?? '') == (ultima.fechaDeteccion ?? '') && r.registroId > ultima.registroId)) {
        ultima = r;
      }
    }
    final plantaUltima = ultima == null ? null : d.plantas.where((p) => p.id == ultima!.plantaId).firstOrNull;

    // Enfermedades del lote por prioridad.
    final porEnf = <String, ({String nombre, String? nivel, int n})>{};
    for (final r in d.registros) {
      final k = r.enfermedadId ?? r.enfermedad ?? '?';
      final prev = porEnf[k];
      porEnf[k] = (nombre: r.enfermedad ?? 'No identificada', nivel: r.nivelImportancia, n: (prev?.n ?? 0) + 1);
    }
    final enfermedades = porEnf.values.toList()
      ..sort((a, b) {
        final c = rangoNivel(a.nivel).compareTo(rangoNivel(b.nivel));
        return c != 0 ? c : b.n.compareTo(a.n);
      });

    final visibles = d.plantas.where((p) {
      final tiene = (porPlanta[p.id]?.isNotEmpty ?? false) || (pendPorPlanta[p.id] ?? 0) > 0;
      switch (_filtro) {
        case _Filtro.todas:
          return true;
        case _Filtro.conRegistros:
          return tiene;
        case _Filtro.sinRegistros:
          return !tiene;
      }
    }).toList();

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
      children: [
        _Panel(
          lote: widget.lote,
          totalPlantas: d.plantas.length,
          afectadas: afectadas,
          ultima: ultima,
          plantaUltima: plantaUltima,
          pendientes: d.pendientes.length,
          onPlanta: _abrirPlanta,
        ),
        if (enfermedades.isNotEmpty)
          SeccionInfo(
            titulo: 'Enfermedades en el lote',
            icono: Icons.coronavirus_outlined,
            hijo: Wrap(spacing: 8, runSpacing: 8, children: [
              for (final e in enfermedades) _ChipEnfermedad(nombre: e.nombre, nivel: e.nivel, n: e.n),
            ]),
          ),
        CondicionesCard(condiciones: d.condiciones),
        SeccionInfo(
          titulo: 'Plantas del lote',
          icono: Icons.local_florist_outlined,
          hijo: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Wrap(spacing: 8, children: [
              ChoiceChip(label: Text('Todas (${d.plantas.length})'), selected: _filtro == _Filtro.todas, onSelected: (_) => setState(() => _filtro = _Filtro.todas)),
              ChoiceChip(label: Text('Con registros (${afectadas.length})'), selected: _filtro == _Filtro.conRegistros, onSelected: (_) => setState(() => _filtro = _Filtro.conRegistros)),
              ChoiceChip(label: Text('Sin registros (${d.plantas.length - afectadas.length})'), selected: _filtro == _Filtro.sinRegistros, onSelected: (_) => setState(() => _filtro = _Filtro.sinRegistros)),
            ]),
            const SizedBox(height: 12),
            if (visibles.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(child: Text('No hay plantas en esta vista.', style: TextStyle(color: AppColors.textMuted))),
              ),
            for (final p in visibles)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _TarjetaPlanta(
                  planta: p,
                  registros: porPlanta[p.id] ?? const [],
                  pendientes: pendPorPlanta[p.id] ?? 0,
                  onTap: () => _abrirPlanta(p),
                ),
              ),
          ]),
        ),
      ],
    );
  }
}

class _Panel extends StatelessWidget {
  final Lote lote;
  final int totalPlantas;
  final List<Planta> afectadas;
  final AfectacionEnfermedad? ultima;
  final Planta? plantaUltima;
  final int pendientes;
  final void Function(Planta) onPlanta;
  const _Panel({
    required this.lote,
    required this.totalPlantas,
    required this.afectadas,
    required this.ultima,
    required this.plantaUltima,
    required this.pendientes,
    required this.onPlanta,
  });

  @override
  Widget build(BuildContext context) {
    final detalle = [
      lote.codigoLote,
      if (lote.ubicacion != null && lote.ubicacion!.isNotEmpty) lote.ubicacion!,
      if (lote.areaHectareas != null) '${lote.areaHectareas!.toStringAsFixed(lote.areaHectareas! % 1 == 0 ? 0 : 2)} ha',
    ].join(' · ');
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(colors: [AppColors.primary, AppColors.primaryLight], begin: Alignment.topLeft, end: Alignment.bottomRight),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(detalle, style: TextStyle(color: Colors.white.withAlpha(210), fontSize: 12.5)),
          const SizedBox(height: 12),
          Row(children: [
            _Cifra('$totalPlantas', totalPlantas == 1 ? 'Planta' : 'Plantas'),
            _Cifra('${afectadas.length}', 'Con registros'),
            _Cifra('${totalPlantas - afectadas.length}', 'Sin registros'),
          ]),
          const SizedBox(height: 14),
          Divider(color: Colors.white.withAlpha(60), height: 1),
          const SizedBox(height: 12),
          Text('PLANTAS CON REGISTROS', style: TextStyle(color: Colors.white.withAlpha(200), fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.8)),
          const SizedBox(height: 8),
          if (afectadas.isEmpty)
            const Text('Ninguna planta tiene registros de enfermedad.', style: TextStyle(color: Colors.white, fontSize: 13))
          else
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final p in afectadas)
                InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => onPlanta(p),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(color: Colors.white.withAlpha(36), borderRadius: BorderRadius.circular(10)),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      const Icon(Icons.local_florist, size: 14, color: Colors.white),
                      const SizedBox(width: 5),
                      Text(p.codigoPlanta, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13)),
                    ]),
                  ),
                ),
            ]),
          const SizedBox(height: 14),
          Text('ÚLTIMA REGISTRADA', style: TextStyle(color: Colors.white.withAlpha(200), fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.8)),
          const SizedBox(height: 6),
          if (ultima == null)
            const Text('Aún no hay registros en este lote.', style: TextStyle(color: Colors.white, fontSize: 13))
          else
            InkWell(
              onTap: plantaUltima == null ? null : () => onPlanta(plantaUltima!),
              child: Row(children: [
                const Icon(Icons.event_available_outlined, size: 18, color: Colors.white),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Planta ${ultima!.codigoPlanta ?? ultima!.plantaId} · ${fechaCorta(ultima!.fechaDeteccion)} (${haceCuanto(ultima!.fechaDeteccion)})',
                    style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w700),
                  ),
                ),
              ]),
            ),
          if (pendientes > 0) ...[
            const SizedBox(height: 12),
            Row(children: [
              const Icon(Icons.cloud_upload_outlined, size: 16, color: Color(0xFFFCD34D)),
              const SizedBox(width: 6),
              Expanded(
                child: Text('$pendientes pendiente${pendientes == 1 ? '' : 's'} de enviar (guardado${pendientes == 1 ? '' : 's'} en este teléfono)',
                    style: const TextStyle(color: Color(0xFFFCD34D), fontSize: 12, fontWeight: FontWeight.w600)),
              ),
            ]),
          ],
        ],
      ),
    );
  }
}

class _Cifra extends StatelessWidget {
  final String valor;
  final String etiqueta;
  const _Cifra(this.valor, this.etiqueta);

  @override
  Widget build(BuildContext context) => Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(valor, style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w800, height: 1.1)),
          Text(etiqueta, style: TextStyle(color: Colors.white.withAlpha(210), fontSize: 12)),
        ]),
      );
}

class _ChipEnfermedad extends StatelessWidget {
  final String nombre;
  final String? nivel;
  final int n;
  const _ChipEnfermedad({required this.nombre, required this.nivel, required this.n});

  @override
  Widget build(BuildContext context) {
    final (fg, bg) = nivel != null && nivel!.isNotEmpty ? NivelBadge.colores(nivel!) : (AppColors.textMuted, AppColors.surfaceTonal);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10)),
      child: Text('$nombre · $n', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: fg)),
    );
  }
}

class _TarjetaPlanta extends StatelessWidget {
  final Planta planta;
  final List<AfectacionEnfermedad> registros;
  final int pendientes;
  final VoidCallback onTap;
  const _TarjetaPlanta({required this.planta, required this.registros, required this.pendientes, required this.onTap});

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
    final n = registros.length;
    String? nivelMax;
    for (final r in registros) {
      if (r.nivelImportancia != null && rangoNivel(r.nivelImportancia) < rangoNivel(nivelMax)) nivelMax = r.nivelImportancia;
    }
    final ultima = n == 0 ? null : registros.first.fechaDeteccion;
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
              child: Icon(Icons.local_florist, color: fg),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Planta ${planta.codigoPlanta}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.primary)),
                const SizedBox(height: 2),
                Text(
                  n == 0 ? 'Sin registros de enfermedad' : '$n ${n == 1 ? 'registro' : 'registros'} · último ${haceCuanto(ultima)}',
                  style: const TextStyle(fontSize: 12.5, color: AppColors.textMuted),
                ),
                const SizedBox(height: 6),
                Wrap(spacing: 6, runSpacing: 4, children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)),
                    child: Text(etiqueta, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: fg)),
                  ),
                  if (nivelMax != null) NivelBadge('Máx. $nivelMax'),
                  if (pendientes > 0)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(color: const Color(0xFFFEF3C7), borderRadius: BorderRadius.circular(8)),
                      child: Text('$pendientes por enviar', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF92400E))),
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
