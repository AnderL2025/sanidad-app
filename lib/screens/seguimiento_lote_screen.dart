import 'package:flutter/material.dart';
import '../models/afectacion_enfermedad.dart';
import '../models/lote.dart';
import '../models/planta.dart';
import '../services/api_client.dart';
import '../services/auth_service.dart';
import '../services/sanidad_service.dart';
import '../theme/app_theme.dart';
import '../utils/fecha.dart';
import '../utils/orden.dart';
import '../utils/seguimiento.dart';
import '../widgets/dialogo_eliminar.dart';
import '../widgets/nivel_badge.dart';
import 'seguimiento_planta_screen.dart';

/// Seguimiento de un lote: las plantas con registros de enfermedad ordenadas por
/// urgencia de reinspección (vencidas primero).
class SeguimientoLoteScreen extends StatefulWidget {
  final Lote lote;
  const SeguimientoLoteScreen({super.key, required this.lote});

  @override
  State<SeguimientoLoteScreen> createState() => _SeguimientoLoteScreenState();
}

class _Datos {
  _Datos(this.plantas, this.registros);
  final List<Planta> plantas;
  final List<AfectacionEnfermedad> registros;
}

class _Fila {
  _Fila(this.planta, this.registros, this.reins);
  final Planta planta;
  final List<AfectacionEnfermedad> registros; // del más reciente al más antiguo
  final Reinspeccion reins;
}

class _SeguimientoLoteScreenState extends State<SeguimientoLoteScreen> {
  final _service = SanidadService();
  late Future<_Datos> _future = _cargar();
  bool _puedeEditar = false;

  @override
  void initState() {
    super.initState();
    AuthService.instance.obtenerUsuarioActual().then((u) {
      if (mounted && u != null) setState(() => _puedeEditar = u.puedeEditarCatalogo);
    });
  }

  /// Solo docente/administrador: define cada cuántos días se sugiere reinspeccionar.
  Future<void> _definirDias() async {
    final ctrl = TextEditingController(text: '$diasReinspeccion');
    final nuevo = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.event_repeat, color: AppColors.primary, size: 32),
        title: const Text('Días de reinspección', textAlign: TextAlign.center),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('Se sugerirá reinspeccionar cada planta con registros pasados estos días desde su última detección. Aplica a toda la granja.',
              style: TextStyle(fontSize: 13)),
          const SizedBox(height: 12),
          TextField(
            controller: ctrl,
            keyboardType: TextInputType.number,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'Días (1 a 365)', border: OutlineInputBorder()),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(
            onPressed: () {
              final d = int.tryParse(ctrl.text.trim());
              if (d == null || d < 1 || d > 365) return;
              Navigator.pop(ctx, d);
            },
            child: const Text('Continuar'),
          ),
        ],
      ),
    );
    if (nuevo == null || nuevo == diasReinspeccion || !mounted) return;
    final seguro = await confirmarAccion(
      context,
      titulo: '¿Seguro que deseas cambiar la reinspección?',
      mensaje: 'Pasará de $diasReinspeccion a $nuevo días para toda la granja. Queda registrado en la auditoría.',
      icono: Icons.event_repeat,
    );
    if (!seguro || !mounted) return;
    final mensajero = ScaffoldMessenger.of(context);
    try {
      await _service.definirReinspeccion(nuevo);
      if (!mounted) return;
      mensajero.showSnackBar(SnackBar(content: Text('Reinspección cada $nuevo días.')));
      setState(() {});
    } on ApiException catch (e) {
      mensajero.showSnackBar(SnackBar(content: Text(e.message)));
    } catch (_) {
      mensajero.showSnackBar(const SnackBar(content: Text('No se pudo guardar: sin conexión con el servidor.')));
    }
  }

  Future<_Datos> _cargar() async {
    await _service.cargarReinspeccion();
    final r = await Future.wait([
      _service.obtenerPlantasPorLote(widget.lote.id),
      _service.obtenerEnfermedadesPorLote(widget.lote.id),
    ]);
    return _Datos(r[0] as List<Planta>, r[1] as List<AfectacionEnfermedad>);
  }

  Future<void> _recargar() async {
    setState(() => _future = _cargar());
    try {
      await _future;
    } catch (_) {}
  }

  void _abrir(Planta p) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => SeguimientoPlantaScreen(planta: p, lote: widget.lote))).then((_) => _recargar());
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Seguimiento · ${widget.lote.nombreLote}'),
        actions: [
          if (_puedeEditar) IconButton(tooltip: 'Días de reinspección', icon: const Icon(Icons.tune), onPressed: _definirDias),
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
    final porPlanta = <int, List<AfectacionEnfermedad>>{};
    for (final r in d.registros) {
      if (r.plantaId != null) (porPlanta[r.plantaId!] ??= []).add(r);
    }
    final filas = <_Fila>[];
    for (final p in d.plantas) {
      final regs = porPlanta[p.id];
      if (regs == null || regs.isEmpty) continue;
      regs.sort((a, b) => (b.fechaDeteccion ?? '').compareTo(a.fechaDeteccion ?? ''));
      final reins = calcularReinspeccion(regs.first.fechaDeteccion);
      if (reins != null) filas.add(_Fila(p, regs, reins));
    }
    // Más urgente primero: la que lleva más días sin reinspeccionarse.
    filas.sort((a, b) {
      final c = a.reins.diasRestantes.compareTo(b.reins.diasRestantes);
      return c != 0 ? c : compararNatural(a.planta.codigoPlanta, b.planta.codigoPlanta);
    });
    final vencidas = filas.where((f) => f.reins.estado == EstadoReinspeccion.vencida).length;
    final hoy = filas.where((f) => f.reins.estado == EstadoReinspeccion.hoy).length;
    final alDia = filas.length - vencidas - hoy;
    final sinRegistros = d.plantas.length - filas.length;

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            gradient: const LinearGradient(colors: [AppColors.primary, AppColors.primaryLight], begin: Alignment.topLeft, end: Alignment.bottomRight),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Plantas con registros de enfermedad', style: TextStyle(color: Colors.white.withAlpha(215), fontSize: 12.5)),
            const SizedBox(height: 10),
            Row(children: [
              _Cifra('$vencidas', 'Reinspección vencida'),
              _Cifra('$hoy', 'Toca hoy'),
              _Cifra('$alDia', 'Al día'),
            ]),
          ]),
        ),
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 6, 2, 8),
          child: Text(
            'Reinspección sugerida a los $diasReinspeccion días de la última detección.${_puedeEditar ? ' Puedes cambiarlo con el icono de ajustes.' : ' Lo define el docente.'}',
            style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
          ),
        ),
        if (filas.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 40),
            child: Column(children: [
              Icon(Icons.verified_outlined, size: 48, color: AppColors.secondaryDark),
              SizedBox(height: 10),
              Text('Nada que seguir en este lote', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              SizedBox(height: 4),
              Text('Ninguna planta tiene registros de enfermedad.', textAlign: TextAlign.center, style: TextStyle(color: AppColors.textMuted)),
            ]),
          ),
        for (final f in filas)
          Padding(padding: const EdgeInsets.only(bottom: 10), child: _TarjetaSeguimiento(fila: f, onTap: () => _abrir(f.planta))),
        if (filas.isNotEmpty && sinRegistros > 0)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              '$sinRegistros ${sinRegistros == 1 ? 'planta sin registros no requiere' : 'plantas sin registros no requieren'} seguimiento.',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12.5, color: AppColors.textMuted),
            ),
          ),
      ],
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
          Text(etiqueta, style: TextStyle(color: Colors.white.withAlpha(215), fontSize: 12)),
        ]),
      );
}

class _TarjetaSeguimiento extends StatelessWidget {
  final _Fila fila;
  final VoidCallback onTap;
  const _TarjetaSeguimiento({required this.fila, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final r = fila.reins;
    final (fg, bg) = switch (r.estado) {
      EstadoReinspeccion.vencida => (AppColors.danger, AppColors.dangerSoft),
      EstadoReinspeccion.hoy => (const Color(0xFF92400E), const Color(0xFFFEF3C7)),
      EstadoReinspeccion.alDia => (AppColors.secondaryDark, AppColors.primarySoft),
    };
    // Enfermedades distintas de la planta, de la más grave a la más leve.
    final vistos = <String, AfectacionEnfermedad>{};
    for (final x in fila.registros) {
      vistos.putIfAbsent(x.enfermedadId ?? x.enfermedad ?? '?', () => x);
    }
    final enfs = vistos.values.toList()..sort((a, b) => rangoNivel(a.nivelImportancia).compareTo(rangoNivel(b.nivelImportancia)));
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.border)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
                child: Icon(Icons.local_florist, color: fg),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Planta ${fila.planta.codigoPlanta}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.primary)),
                  Text('Última detección: ${fechaCorta(r.ultima)} (${haceCuanto(r.ultima)})', style: const TextStyle(fontSize: 12.5, color: AppColors.textMuted)),
                ]),
              ),
              const Icon(Icons.chevron_right, color: AppColors.textMuted),
            ]),
            const SizedBox(height: 10),
            Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.event_repeat, size: 13, color: fg),
                  const SizedBox(width: 4),
                  Text('Reinspección: ${r.texto}', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: fg)),
                ]),
              ),
              for (final e in enfs.take(3))
                Builder(builder: (_) {
                  final (efg, ebg) = e.nivelImportancia != null && e.nivelImportancia!.isNotEmpty
                      ? NivelBadge.colores(e.nivelImportancia!)
                      : (AppColors.textMuted, AppColors.surfaceTonal);
                  return Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(color: ebg, borderRadius: BorderRadius.circular(8)),
                    child: Text(e.enfermedad ?? 'No identificada', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: efg)),
                  );
                }),
              if (enfs.length > 3) Text('+${enfs.length - 3}', style: const TextStyle(fontSize: 12, color: AppColors.textMuted, fontWeight: FontWeight.w700)),
            ]),
          ]),
        ),
      ),
    );
  }
}
