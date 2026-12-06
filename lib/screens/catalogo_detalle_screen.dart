import 'dart:typed_data';
import 'package:material_ui/material_ui.dart';
import '../models/tipo_catalogo.dart';
import '../services/api_client.dart' show textoError;
import '../services/catalogo_service.dart';
import '../services/imagen_local.dart';
import '../theme/app_theme.dart';
import '../widgets/dialogo_eliminar.dart';
import '../widgets/ficha_imagen.dart';
import '../widgets/nivel_badge.dart';
import 'catalogo_form_screen.dart';

/// Detalle de una ficha. La imagen oficial la pone, cambia o quita solo DOCENTE o ADMIN (desde la galería; se sube al
/// servidor y la ven todos). El estudiante solo la ve. Editar / Eliminar: solo DOCENTE y ADMIN.
/// Al eliminar (definitivo, con confirmación) la pantalla se cierra devolviendo la ficha eliminada.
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
  bool _subiendo = false;

  TipoCatalogo get _t => widget.tipo;
  bool get _esTratamiento => _t == TipoCatalogo.tratamiento;
  bool get _tieneImagen => _f.imagenUrl != null;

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

  /// Solo docente/administrador: elige de la galería, comprime (1200 px, JPEG 80) y sube.
  Future<void> _elegirImagen() async {
    if (!widget.puedeEditar || _subiendo) return;
    Uint8List? jpeg;
    try {
      jpeg = await ImagenLocal.instance.elegirDeGaleria();
    } catch (_) {
      _aviso('No se pudo abrir o procesar la imagen. Prueba con otra foto.');
      return;
    }
    if (jpeg != null) await _subir(jpeg);
  }

  Future<void> _subir(Uint8List jpeg) async {
    if (!mounted) return;
    setState(() => _subiendo = true);
    try {
      final nueva = await _svc.subirImagen(_t.ruta, _f.id, jpeg);
      if (nueva.imagenUrl != null) await ImagenLocal.instance.guardarBytes(nueva.imagenUrl!, jpeg);
      if (!mounted) return;
      setState(() {
        _f = nueva;
        _subiendo = false;
      });
      _aviso('Imagen guardada. Todos la verán en la ficha.');
    } catch (e) {
      if (!mounted) return;
      setState(() => _subiendo = false);
      final m = ScaffoldMessenger.of(context);
      m.hideCurrentSnackBar();
      m.showSnackBar(SnackBar(
        content: Text('No se pudo subir la imagen. ${textoError(e)}'),
        duration: const Duration(seconds: 8),
        action: SnackBarAction(label: 'Reintentar', onPressed: () => _subir(jpeg)),
      ));
    }
  }

  Future<void> _quitarImagen() async {
    if (!widget.puedeEditar) return;
    if (!await confirmarAccion(context,
        titulo: '¿Quitar la imagen?',
        mensaje: 'Dejará de verse en esta ficha para todos los usuarios.',
        confirmar: 'Quitar',
        icono: Icons.hide_image_outlined,
        peligro: true)) {
      return;
    }
    setState(() => _subiendo = true);
    try {
      await _svc.quitarImagen(_t.ruta, _f.id);
      await ImagenLocal.instance.olvidarFicha(_t, _f.id);
      if (!mounted) return;
      setState(() {
        _f = _f.conImagen(null);
        _subiendo = false;
      });
      _aviso('Imagen quitada');
    } catch (e) {
      if (!mounted) return;
      setState(() => _subiendo = false);
      _aviso(textoError(e));
    }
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
      await _svc.eliminar(_t.ruta, _f.id);
      if (mounted) Navigator.pop(context, _f);
    } catch (e) {
      if (mounted) setState(() => _ocupado = false);
      _aviso(textoError(e));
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
                    const Padding(
                      padding: EdgeInsets.only(top: 10),
                      child: Text('Ficha: información técnica de la enfermedad o plaga.', style: TextStyle(fontSize: 12.5, color: AppColors.textMuted)),
                    ),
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
            child: OutlinedButton.icon(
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
        if (widget.puedeEditar)
          IconButton(tooltip: 'Eliminar', icon: const Icon(Icons.delete_outline), onPressed: _eliminar),
        if (widget.puedeEditar)
          PopupMenuButton<String>(
            tooltip: 'Imagen',
            enabled: !_subiendo,
            icon: const Icon(Icons.image_outlined),
            onSelected: (v) {
              switch (v) {
                case 'imagen':
                  _elegirImagen();
                case 'quitar_imagen':
                  _quitarImagen();
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(value: 'imagen', child: Text(_tieneImagen ? 'Cambiar imagen' : 'Agregar imagen')),
              if (_tieneImagen) const PopupMenuItem(value: 'quitar_imagen', child: Text('Quitar imagen')),
            ],
          ),
      ],
      flexibleSpace: FlexibleSpaceBar(
        titlePadding: const EdgeInsetsDirectional.only(start: 56, end: 56, bottom: 14),
        title: Text(_f.nombreComun, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
        background: GestureDetector(
          onTap: widget.puedeEditar ? _elegirImagen : null,
          child: Stack(
            fit: StackFit.expand,
            children: [
              FichaImagen(tipo: _t, imagenUrl: _f.imagenUrl, radio: 0, ancho: double.infinity, alto: 240, cacheWidth: 900),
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
              // El estudiante solo ve la imagen (o el ícono): sin botón de cámara ni invitación a agregar.
              if (widget.puedeEditar && !_subiendo)
                Positioned(
                  right: 14,
                  bottom: 12,
                  child: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: const BoxDecoration(color: Color(0x99000000), shape: BoxShape.circle),
                    child: Icon(_tieneImagen ? Icons.edit_outlined : Icons.add_a_photo_outlined, color: Colors.white, size: 20),
                  ),
                ),
              if (widget.puedeEditar && !_tieneImagen && !_subiendo)
                const Positioned(
                  left: 0,
                  right: 0,
                  top: 158,
                  child: Text(
                    'Toca para agregar una imagen',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppColors.textMuted, fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                ),
              if (_subiendo)
                const ColoredBox(
                  color: Color(0x88000000),
                  child: Center(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      CircularProgressIndicator(color: Colors.white),
                      SizedBox(height: 10),
                      Text('Subiendo imagen…', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                    ]),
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
                  leading: FichaImagen(tipo: tipoDesdeApi(x.tipo), imagenUrl: x.imagenUrl, ancho: 40, alto: 40, radio: 10, cacheWidth: 120),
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
