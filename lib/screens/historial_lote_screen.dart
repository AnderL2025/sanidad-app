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
import '../widgets/botones_barra.dart';
import '../widgets/filtros_historial.dart';
import '../utils/fecha.dart';
import '../utils/orden.dart';
import '../widgets/seccion_info.dart';
import 'planta_detalle_screen.dart';

/// Historial de un lote ("¿qué pasó?"): panel resumen y lista de plantas en orden, con filtros.
/// La cadena de cada afectación se ve al entrar a la planta. Lo que falta hacer está en Pendientes.
class HistorialLoteScreen extends StatefulWidget {
  final Lote lote;
  const HistorialLoteScreen({super.key, required this.lote});

  @override
  State<HistorialLoteScreen> createState() => _HistorialLoteScreenState();
}

class _Datos {
  _Datos(this.plantas, this.registros, this.pendientes);
  final List<Planta> plantas;
  final List<AfectacionEnfermedad> registros;
  final List<RegistroPendiente> pendientes;
}

enum _Filtro { todas, conRegistros, sinRegistros }

class _HistorialLoteScreenState extends State<HistorialLoteScreen> {
  final _service = SanidadService();
  late CargaLocalPrimero<_Datos> _carga = CargaLocalPrimero(_cargar); // LENT-01
  _Filtro _filtro = _Filtro.todas;
  FiltroHistorial _filtroHistorial = const FiltroHistorial();

  Future<_Datos> _cargar() async {
    final res = await Future.wait([
      _service.obtenerPlantasPorLote(widget.lote.id),
      _service.obtenerHistorialPorLote(widget.lote.id),
      _service.obtenerPendientes(), // LENT-01: la cola del teléfono se lee mientras se espera al servidor
    ]);
    final pend = (res[2] as List<RegistroPendiente>).where((r) => r.esDeteccion && r.loteId == widget.lote.id).toList();
    return _Datos(res[0] as List<Planta>, res[1] as List<AfectacionEnfermedad>, pend);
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
    setState(() => _carga = CargaLocalPrimero(_cargar, usarLocal: false));
    await _carga.listo;
  }

  void _abrirPlanta(Planta p) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => PlantaDetalleScreen(planta: p, lote: widget.lote)))
        .then((_) => _recargar());
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.lote.nombreLote), actions: [
        BotonFiltroHistorial(filtro: _filtroHistorial, onCambio: (f) => setState(() => _filtroHistorial = f)),
        const BotonAyudaEstados(),
      ]),
      body: VistaCarga<_Datos>(
        carga: _carga,
        error: (e) => ErrorReintentar(error: e, onReintentar: _recargar),
        datos: (d) => RefreshIndicator(onRefresh: _recargar, child: _contenido(d)),
      ),
    );
  }

  Widget _contenido(_Datos todo) {
    final d = _Datos(todo.plantas, todo.registros.where((r) => _filtroHistorial.cumple(r.tipo, r.fechaDeteccion)).toList(), todo.pendientes);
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
      final k = '${r.tipo.clave}:${r.enfermedadId ?? r.enfermedad ?? '?'}';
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
          onPlanta: _abrirPlanta,
        ),
        if (enfermedades.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              'En el lote: ${enfermedades.map((e) => '${e.nombre} (${e.n})').join(' · ')}',
              style: const TextStyle(fontSize: 12.5, color: AppColors.textMuted),
            ),
          ),
        SeccionInfo(
          titulo: 'Plantas del lote',
          icono: Icons.local_florist_outlined,
          hijo: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Wrap(spacing: 8, children: [
              ChoiceChip(label: Text('Todas (${d.plantas.length})'), selected: _filtro == _Filtro.todas, onSelected: (_) => setState(() => _filtro = _Filtro.todas)),
              ChoiceChip(label: Text('Con registros (${afectadas.length})'), selected: _filtro == _Filtro.conRegistros, onSelected: (_) => setState(() => _filtro = _Filtro.conRegistros)),
              ChoiceChip(label: Text('Sin registros (${d.plantas.length - afectadas.length})'), selected: _filtro == _Filtro.sinRegistros, onSelected: (_) => setState(() => _filtro = _Filtro.sinRegistros)),
            ]),
            const SizedBox(height: 8),
            const Text(ayudaFilaColumna, style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
            const SizedBox(height: 8),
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
  final void Function(Planta) onPlanta;
  const _Panel({
    required this.lote,
    required this.totalPlantas,
    required this.afectadas,
    required this.ultima,
    required this.plantaUltima,
    required this.onPlanta,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(colors: [AppColors.primary, AppColors.primaryLight], begin: Alignment.topLeft, end: Alignment.bottomRight),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          _Cifra('$totalPlantas', totalPlantas == 1 ? 'Planta' : 'Plantas'),
          _Cifra('${afectadas.length}', 'Con registros'),
          _Cifra('${totalPlantas - afectadas.length}', 'Sin registros'),
        ]),
        const SizedBox(height: 14),
        Divider(color: Colors.white.withAlpha(60), height: 1),
        const SizedBox(height: 12),
        Text('Última registrada', style: TextStyle(color: Colors.white.withAlpha(200), fontSize: 12)),
        const SizedBox(height: 4),
        if (ultima == null)
          const Text('Aún no hay registros en este lote.', style: TextStyle(color: Colors.white, fontSize: 13))
        else
          InkWell(
            onTap: plantaUltima == null ? null : () => onPlanta(plantaUltima!),
            child: Text(
              '${etiquetaPlantaCorta(ultima!.codigoPlanta)} · ${fechaCorta(ultima!.fechaDeteccion)} (${haceCuanto(ultima!.fechaDeteccion)})',
              style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w700),
            ),
          ),
      ]),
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

class _TarjetaPlanta extends StatelessWidget {
  final Planta planta;
  final List<AfectacionEnfermedad> registros;
  final int pendientes;
  final VoidCallback onTap;
  const _TarjetaPlanta({required this.planta, required this.registros, required this.pendientes, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final estado = estadoDesdeAfectaciones(registros.map((r) => r.estado));
    final n = registros.length;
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
              decoration: BoxDecoration(color: estado.fondo, borderRadius: BorderRadius.circular(12)),
              child: Icon(Icons.local_florist, color: estado.color),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(etiquetaPlantaCorta(planta.codigoPlanta), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.primary)),
                const SizedBox(height: 2),
                Text(
                  n == 0 ? 'Sin registros' : '$n ${n == 1 ? 'registro' : 'registros'} · último ${haceCuanto(ultima)}',
                  style: const TextStyle(fontSize: 12.5, color: AppColors.textMuted),
                ),
                const SizedBox(height: 6),
                Wrap(spacing: 6, runSpacing: 4, children: [
                  EstadoPlantaChip(estado),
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
