import 'package:flutter/material.dart';
import '../models/tipo_catalogo.dart';
import '../services/catalogo_service.dart';
import '../services/imagen_local.dart';
import '../theme/app_theme.dart';
import '../widgets/dialogo_eliminar.dart';
import '../widgets/ficha_imagen.dart';
import '../widgets/nivel_badge.dart';
import 'catalogo_form_screen.dart';

/// Detalle de una ficha. Cualquier usuario puede ponerle una foto desde su galería
/// (solo se guarda en su teléfono). Editar / Eliminar / Restaurar: solo DOCENTE y ADMIN.
/// Al eliminar, la pantalla se cierra devolviendo la ficha eliminada (la lista ofrece "Deshacer").
class CatalogoDetalleScreen extends StatefulWidget {
  final TipoCatalogo tipo;
  final FichaCatalogo ficha;
  final bool puedeEditar;
  const CatalogoDetalleScreen({super.key, required this.tipo, required this.ficha, required this.puedeEditar});

  @override
  State<CatalogoDetalleScreen> createState() => _CatalogoDetalleScreenState();
}

class _CatalogoDetalleScreenState extends State<CatalogoDetalleScreen> {
  final _svc = CatalogoService.instance;
  late FichaCatalogo _f = widget.ficha;
  Future<List<FichaCatalogo>>? _relacionadas;
  bool _ocupado = false;

  TipoCatalogo get _t => widget.tipo;
  bool get _esTratamiento => _t == TipoCatalogo.tratamiento;
  bool get _inactiva => _f.estado != 'ACTIVO';
  bool get _tieneFoto => ImagenLocal.instance.rutaDe(_t.tipoApi, _f.codigo) != null;

  @override
  void initState() {
    super.initState();
    ImagenLocal.instance.iniciar().then((_) {
      if (mounted) setState(() {});
    });
    _cargarRelacionadas();
  }

  void _cargarRelacionadas() {
    _relacionadas = _esTratamiento ? _aplicaPara() : _svc.tratamientosDe(_t.ruta, _f.id);
  }

  Future<List<FichaCatalogo>> _aplicaPara() async {
    final r = await Future.wait([_svc.listar('enfermedades'), _svc.listar('plagas')]);
    final ids = _f.relacionados.toSet();
    return [...r[0], ...r[1]].where((x) => ids.contains(x.id)).toList();
  }

  void _aviso(String texto) {
    if (!mounted) return;
    final m = ScaffoldMessenger.of(context);
    m.hideCurrentSnackBar();
    m.showSnackBar(SnackBar(content: Text(texto)));
  }

  Future<void> _elegirFoto() async {
    try {
      final origen = await ImagenLocal.instance.elegirDeGaleria();
      if (origen == null) return;
      final ok = await ImagenLocal.instance.guardar(_t.tipoApi, _f.codigo, origen);
      if (!mounted) return;
      if (ok == null) {
        _aviso('No se pudo guardar la foto en este dispositivo.');
      } else {
        setState(() {});
        _aviso('Foto guardada en este dispositivo');
      }
    } catch (_) {
      _aviso('No se pudo abrir la galería.');
    }
  }

  Future<void> _quitarFoto() async {
    await ImagenLocal.instance.quitar(_t.tipoApi, _f.codigo);
    if (mounted) setState(() {});
  }

  Future<void> _editar() async {
    final actualizada = await Navigator.push<FichaCatalogo>(
      context,
      MaterialPageRoute(builder: (_) => CatalogoFormScreen(tipo: _t, ficha: _f)),
    );
    if (actualizada != null && mounted) {
      setState(() {
        _f = actualizada;
        _cargarRelacionadas();
      });
      _aviso('Cambios guardados');
    }
  }

  Future<void> _eliminar() async {
    if (!await confirmarEliminar(context, _t, _f)) return;
    setState(() => _ocupado = true);
    try {
      await _svc.desactivar(_t.ruta, _f.id);
      if (mounted) Navigator.pop(context, _f);
    } catch (e) {
      if (mounted) setState(() => _ocupado = false);
      _aviso(e.toString());
    }
  }

  Future<void> _restaurar() async {
    setState(() => _ocupado = true);
    try {
      final r = await _svc.restaurar(_t.ruta, _f.id);
      if (!mounted) return;
      setState(() {
        _f = r;
        _ocupado = false;
      });
      _aviso('Restaurada');
    } catch (e) {
      if (mounted) setState(() => _ocupado = false);
      _aviso(e.toString());
    }
  }

  void _abrirRelacionada(FichaCatalogo x) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CatalogoDetalleScreen(tipo: tipoDesdeApi(x.tipo), ficha: x, puedeEditar: widget.puedeEditar),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final f = _f;
    return Scaffold(
      bottomNavigationBar: widget.puedeEditar ? _barraAcciones() : null,
      body: Stack(
        children: [
          CustomScrollView(
            slivers: [
              _cabecera(),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
                sliver: SliverList(
                  delegate: SliverChildListDelegate([
                    _etiquetas(),
                    if (_inactiva && widget.puedeEditar) _bannerEliminada(),
                    if (f.nombreCientifico?.isNotEmpty == true)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text(
                          f.nombreCientifico!,
                          style: const TextStyle(fontSize: 15, fontStyle: FontStyle.italic, color: AppColors.textMuted),
                        ),
                      ),
                    if (f.descripcion?.isNotEmpty == true)
                      _Seccion(titulo: 'Descripción', icono: Icons.notes_outlined, hijo: Text(f.descripcion!, style: const TextStyle(height: 1.4))),
                    if (_esTratamiento) _fichaTecnica(),
                    if (f.sintomas.isNotEmpty)
                      _Seccion(titulo: 'Síntomas', icono: Icons.healing_outlined, hijo: _Puntos(f.sintomas, _t.color)),
                    if (f.organosAfectados.isNotEmpty)
                      _Seccion(titulo: 'Órganos afectados', icono: Icons.eco_outlined, hijo: _Etiquetas(f.organosAfectados, _t)),
                    if (f.condicionesFavorables.isNotEmpty)
                      _Seccion(titulo: 'Condiciones favorables', icono: Icons.cloud_outlined, hijo: _Puntos(f.condicionesFavorables, _t.color)),
                    _seccionRelacionadas(),
                  ]),
                ),
              ),
            ],
          ),
          if (_ocupado)
            const Positioned.fill(
              child: ColoredBox(color: Color(0x66FFFFFF), child: Center(child: CircularProgressIndicator())),
            ),
        ],
      ),
    );
  }

  /// Botones grandes y siempre visibles para docentes y administradores.
  Widget _barraAcciones() {
    return SafeArea(
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
        decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: AppColors.border))),
        child: Row(children: [
          Expanded(
            child: _inactiva
                ? OutlinedButton.icon(
                    onPressed: _ocupado ? null : _restaurar,
                    icon: const Icon(Icons.restore),
                    label: const Text('Restaurar'),
                  )
                : OutlinedButton.icon(
                    onPressed: _ocupado ? null : _eliminar,
                    style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger, side: const BorderSide(color: AppColors.danger)),
                    icon: const Icon(Icons.delete_outline),
                    label: const Text('Eliminar'),
                  ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: ElevatedButton.icon(
              onPressed: _ocupado ? null : _editar,
              icon: const Icon(Icons.edit_outlined),
              label: const Text('Editar'),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _cabecera() {
    return SliverAppBar(
      pinned: true,
      expandedHeight: 240,
      backgroundColor: _t.color,
      foregroundColor: Colors.white,
      actions: [
        if (widget.puedeEditar)
          IconButton(tooltip: 'Editar', icon: const Icon(Icons.edit_outlined), onPressed: _editar),
        if (widget.puedeEditar && !_inactiva)
          IconButton(tooltip: 'Eliminar', icon: const Icon(Icons.delete_outline), onPressed: _eliminar),
        if (widget.puedeEditar && _inactiva)
          IconButton(tooltip: 'Restaurar', icon: const Icon(Icons.restore), onPressed: _restaurar),
        PopupMenuButton<String>(
          tooltip: 'Foto',
          onSelected: (v) {
            switch (v) {
              case 'foto':
                _elegirFoto();
              case 'quitar_foto':
                _quitarFoto();
              case 'editar':
                _editar();
              case 'eliminar':
                _eliminar();
              case 'restaurar':
                _restaurar();
            }
          },
          itemBuilder: (_) => [
            PopupMenuItem(value: 'foto', child: Text(_tieneFoto ? 'Cambiar foto' : 'Agregar foto')),
            if (_tieneFoto) const PopupMenuItem(value: 'quitar_foto', child: Text('Quitar foto')),
          ],
        ),
      ],
      flexibleSpace: FlexibleSpaceBar(
        titlePadding: const EdgeInsetsDirectional.only(start: 56, end: 56, bottom: 14),
        title: Text(_f.nombreComun, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
        background: GestureDetector(
          onTap: _elegirFoto,
          child: Stack(
            fit: StackFit.expand,
            children: [
              FichaImagen(tipo: _t, codigo: _f.codigo, radio: 0, ancho: double.infinity, alto: 240, cacheWidth: 900),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x66000000), Color(0x00000000), Color(0xAA000000)],
                    stops: [0, 0.45, 1],
                  ),
                ),
              ),
              Positioned(
                right: 14,
                bottom: 12,
                child: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: const BoxDecoration(color: Color(0x99000000), shape: BoxShape.circle),
                  child: Icon(_tieneFoto ? Icons.edit_outlined : Icons.add_a_photo_outlined, color: Colors.white, size: 20),
                ),
              ),
              if (!_tieneFoto)
                const Positioned(
                  left: 0,
                  right: 0,
                  top: 158,
                  child: Text(
                    'Toca para agregar una foto',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppColors.textMuted, fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _etiquetas() {
    final f = _f;
    return Wrap(
      spacing: 8,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(color: _t.colorSuave, borderRadius: BorderRadius.circular(10)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(_t.icon, size: 14, color: _t.color),
            const SizedBox(width: 4),
            Text(_t.singular, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: _t.color)),
          ]),
        ),
        if (f.nivelImportancia?.isNotEmpty == true) NivelBadge('Importancia: ${f.nivelImportancia}'),
        if (f.clasificacion?.isNotEmpty == true)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(color: AppColors.surfaceTonal, borderRadius: BorderRadius.circular(10)),
            child: Text(f.clasificacion!, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
          ),
      ],
    );
  }

  Widget _bannerEliminada() {
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: AppColors.dangerSoft, borderRadius: BorderRadius.circular(12)),
      child: Row(children: [
        const Icon(Icons.delete_outline, color: AppColors.danger),
        const SizedBox(width: 10),
        const Expanded(child: Text('Esta ficha está eliminada y no se muestra a los usuarios.', style: TextStyle(color: AppColors.danger, fontSize: 13))),
        TextButton(onPressed: _restaurar, child: const Text('Restaurar')),
      ]),
    );
  }

  Widget _fichaTecnica() {
    final f = _f;
    final filas = <(IconData, String, String)>[
      if (f.ingredienteActivo?.isNotEmpty == true) (Icons.science_outlined, 'Ingrediente activo', f.ingredienteActivo!),
      if (f.dosis?.isNotEmpty == true) (Icons.colorize_outlined, 'Dosis', f.dosis!),
      if (f.modoUso?.isNotEmpty == true) (Icons.build_circle_outlined, 'Modo de uso', f.modoUso!),
    ];
    if (filas.isEmpty) return const SizedBox.shrink();
    return _Seccion(
      titulo: 'Ficha técnica',
      icono: Icons.fact_check_outlined,
      hijo: Column(
        children: [
          for (final (icono, etiqueta, valor) in filas)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(icono, size: 20, color: _t.color),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(etiqueta, style: const TextStyle(fontSize: 12, color: AppColors.textMuted, fontWeight: FontWeight.w600)),
                    Text(valor, style: const TextStyle(height: 1.35)),
                  ]),
                ),
              ]),
            ),
        ],
      ),
    );
  }

  Widget _seccionRelacionadas() {
    return FutureBuilder<List<FichaCatalogo>>(
      future: _relacionadas,
      builder: (_, s) {
        if (!s.hasData || s.data!.isEmpty) return const SizedBox.shrink();
        return _Seccion(
          titulo: _esTratamiento ? 'Aplica para' : 'Tratamientos recomendados',
          icono: _esTratamiento ? Icons.link : Icons.medication_outlined,
          hijo: Column(
            children: [
              for (final x in s.data!)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  onTap: () => _abrirRelacionada(x),
                  leading: FichaImagen(tipo: tipoDesdeApi(x.tipo), codigo: x.codigo, ancho: 40, alto: 40, radio: 10, cacheWidth: 120),
                  title: Text(x.nombreComun, style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text(tipoDesdeApi(x.tipo).singular, style: const TextStyle(fontSize: 12)),
                  trailing: const Icon(Icons.chevron_right, size: 20),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _Seccion extends StatelessWidget {
  final String titulo;
  final IconData icono;
  final Widget hijo;
  const _Seccion({required this.titulo, required this.icono, required this.hijo});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 14),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(icono, size: 18, color: AppColors.primary),
            const SizedBox(width: 8),
            Text(titulo, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.primary)),
          ]),
          const SizedBox(height: 10),
          hijo,
        ],
      ),
    );
  }
}

class _Puntos extends StatelessWidget {
  final List<String> items;
  final Color color;
  const _Puntos(this.items, this.color);

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final s in items)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(
                padding: const EdgeInsets.only(top: 6, right: 10),
                child: Icon(Icons.circle, size: 7, color: color),
              ),
              Expanded(child: Text(s, style: const TextStyle(height: 1.35))),
            ]),
          ),
      ],
    );
  }
}

class _Etiquetas extends StatelessWidget {
  final List<String> items;
  final TipoCatalogo tipo;
  const _Etiquetas(this.items, this.tipo);

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final s in items)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(color: tipo.colorSuave, borderRadius: BorderRadius.circular(20)),
            child: Text(s, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: tipo.color)),
          ),
      ],
    );
  }
}
