import 'package:flutter/material.dart';
import '../models/afectacion_enfermedad.dart';
import '../services/sanidad_service.dart';
import '../theme/app_theme.dart';
import '../utils/fecha.dart';
import '../widgets/tarjeta_registro.dart';

/// Historial fitosanitario (de un lote o de una planta): registros ordenados del más
/// reciente al más antiguo, agrupados por mes, con resumen arriba, filtro por enfermedad
/// y los registros guardados sin conexión (pendientes de enviar) al principio.
class HistorialScreen extends StatefulWidget {
  final String titulo;
  final String subtitulo;
  final IconData icono;
  final Future<List<AfectacionEnfermedad>> Function() cargar;
  final bool Function(int loteId, int plantaId) esDeAqui; // para filtrar los pendientes
  final bool mostrarLote;
  final bool mostrarPlantasAfectadas;
  final void Function(BuildContext context, ItemHistorial item)? alTocarPlanta;

  const HistorialScreen({
    super.key,
    required this.titulo,
    required this.subtitulo,
    required this.icono,
    required this.cargar,
    required this.esDeAqui,
    this.mostrarLote = false,
    this.mostrarPlantasAfectadas = true,
    this.alTocarPlanta,
  });

  @override
  State<HistorialScreen> createState() => _HistorialScreenState();
}

class _Datos {
  _Datos(this.servidor, this.pendientes);
  final List<ItemHistorial> servidor;
  final List<ItemHistorial> pendientes;
}

class _HistorialScreenState extends State<HistorialScreen> {
  final _service = SanidadService();
  late Future<_Datos> _future = _cargar();
  String? _filtro; // nombre de la enfermedad; null = todas

  Future<_Datos> _cargar() async {
    final pend = (await _service.obtenerPendientes())
        .where((r) => widget.esDeAqui(r.loteId, r.plantaId))
        .map(ItemHistorial.dePendiente)
        .toList();
    final srv = (await widget.cargar()).map(ItemHistorial.deServidor).toList();
    return _Datos(srv, pend);
  }

  Future<void> _recargar() async {
    setState(() => _future = _cargar());
    try {
      await _future;
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.titulo)),
      body: FutureBuilder<_Datos>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) return _error(snap.error.toString());
          final d = snap.data!;
          return RefreshIndicator(onRefresh: _recargar, child: _lista(d));
        },
      ),
    );
  }

  Widget _error(String msg) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.wifi_off, size: 44, color: AppColors.textMuted),
            const SizedBox(height: 12),
            Text(msg, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.danger)),
            const SizedBox(height: 16),
            OutlinedButton.icon(onPressed: _recargar, icon: const Icon(Icons.refresh), label: const Text('Reintentar')),
          ]),
        ),
      );

  Widget _lista(_Datos d) {
    final servidor = _filtro == null ? d.servidor : d.servidor.where((x) => x.enfermedad == _filtro).toList();
    final pendientes = _filtro == null ? d.pendientes : d.pendientes.where((x) => x.enfermedad == _filtro).toList();
    final enfermedades = {...d.servidor.map((x) => x.enfermedad), ...d.pendientes.map((x) => x.enfermedad)}.toList()..sort();

    // Aplana: cabecera, filtros, pendientes, y por mes: encabezado + tarjetas.
    final filas = <Widget>[
      _Resumen(titulo: widget.subtitulo, icono: widget.icono, servidor: d.servidor, pendientes: d.pendientes, plantas: widget.mostrarPlantasAfectadas),
      if (enfermedades.length > 1) _filtros(enfermedades),
    ];

    if (d.servidor.isEmpty && d.pendientes.isEmpty) {
      filas.add(const _Vacio(
        icono: Icons.fact_check_outlined,
        titulo: 'Sin registros todavía',
        texto: 'Cuando se registre una afectación por enfermedad aparecerá aquí con toda su información.',
      ));
    } else if (servidor.isEmpty && pendientes.isEmpty) {
      filas.add(const _Vacio(icono: Icons.filter_alt_off_outlined, titulo: 'Sin resultados', texto: 'No hay registros de esa enfermedad.'));
    }

    if (pendientes.isNotEmpty) {
      filas.add(_Encabezado('Pendientes de enviar · ${pendientes.length}', color: const Color(0xFF92400E)));
      for (final p in pendientes) {
        filas.add(_conEspacio(TarjetaRegistro(item: p, mostrarLote: widget.mostrarLote, onTapPlanta: _tapPlanta(p))));
      }
    }

    String? mesActual;
    for (final r in servidor) {
      final mes = mesAnio(r.fecha);
      if (mes != mesActual) {
        mesActual = mes;
        filas.add(_Encabezado(mes));
      }
      filas.add(_conEspacio(TarjetaRegistro(item: r, mostrarLote: widget.mostrarLote, onTapPlanta: _tapPlanta(r))));
    }
    filas.add(const SizedBox(height: 24));

    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      itemCount: filas.length,
      itemBuilder: (_, i) => filas[i],
    );
  }

  VoidCallback? _tapPlanta(ItemHistorial item) {
    final f = widget.alTocarPlanta;
    if (f == null || item.plantaId == null || item.pendiente) return null;
    return () => f(context, item);
  }

  Widget _conEspacio(Widget w) => Padding(padding: const EdgeInsets.only(bottom: 10), child: w);

  Widget _filtros(List<String> enfermedades) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: SizedBox(
        height: 40,
        child: ListView(
          scrollDirection: Axis.horizontal,
          children: [
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(label: const Text('Todas'), selected: _filtro == null, onSelected: (_) => setState(() => _filtro = null)),
            ),
            for (final e in enfermedades)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(label: Text(e), selected: _filtro == e, onSelected: (_) => setState(() => _filtro = _filtro == e ? null : e)),
              ),
          ],
        ),
      ),
    );
  }
}

class _Resumen extends StatelessWidget {
  final String titulo;
  final IconData icono;
  final List<ItemHistorial> servidor;
  final List<ItemHistorial> pendientes;
  final bool plantas;
  const _Resumen({required this.titulo, required this.icono, required this.servidor, required this.pendientes, required this.plantas});

  @override
  Widget build(BuildContext context) {
    final total = servidor.length;
    final ultima = servidor.isEmpty ? null : servidor.first.fecha;
    final afectadas = servidor.map((x) => x.plantaId).whereType<int>().toSet().length;
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(colors: [AppColors.primary, AppColors.primaryLight], begin: Alignment.topLeft, end: Alignment.bottomRight),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(color: Colors.white.withAlpha(36), borderRadius: BorderRadius.circular(10)),
              child: Icon(icono, color: Colors.white, size: 20),
            ),
            const SizedBox(width: 10),
            Expanded(child: Text(titulo, style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w700))),
          ]),
          const SizedBox(height: 14),
          Row(children: [
            _Dato(valor: '$total', etiqueta: total == 1 ? 'Registro' : 'Registros'),
            if (plantas) _Dato(valor: '$afectadas', etiqueta: afectadas == 1 ? 'Planta afectada' : 'Plantas afectadas'),
            _Dato(valor: ultima == null ? '—' : fechaCorta(ultima), etiqueta: ultima == null ? 'Última detección' : 'Última · ${haceCuanto(ultima)}', ancho: true),
          ]),
          if (pendientes.isNotEmpty) ...[
            const SizedBox(height: 12),
            Row(children: [
              const Icon(Icons.cloud_upload_outlined, color: Color(0xFFFCD34D), size: 16),
              const SizedBox(width: 6),
              Text('${pendientes.length} pendiente${pendientes.length == 1 ? '' : 's'} de enviar (guardado${pendientes.length == 1 ? '' : 's'} en este teléfono)',
                  style: const TextStyle(color: Color(0xFFFCD34D), fontSize: 12, fontWeight: FontWeight.w600)),
            ]),
          ],
        ],
      ),
    );
  }
}

class _Dato extends StatelessWidget {
  final String valor;
  final String etiqueta;
  final bool ancho;
  const _Dato({required this.valor, required this.etiqueta, this.ancho = false});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      flex: ancho ? 3 : 2,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(valor, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w800)),
          Text(etiqueta, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Colors.white.withAlpha(200), fontSize: 11.5)),
        ],
      ),
    );
  }
}

class _Encabezado extends StatelessWidget {
  final String texto;
  final Color color;
  const _Encabezado(this.texto, {this.color = AppColors.textMuted});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(2, 10, 0, 8),
        child: Text(texto.toUpperCase(), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 0.8, color: color)),
      );
}

class _Vacio extends StatelessWidget {
  final IconData icono;
  final String titulo;
  final String texto;
  const _Vacio({required this.icono, required this.titulo, required this.texto});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 16),
        child: Column(children: [
          Icon(icono, size: 46, color: AppColors.textMuted),
          const SizedBox(height: 12),
          Text(titulo, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Text(texto, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.textMuted)),
        ]),
      );
}
