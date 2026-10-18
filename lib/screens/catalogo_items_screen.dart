import 'package:flutter/material.dart';
import '../models/tipo_catalogo.dart';
import '../services/auth_service.dart';
import '../services/catalogo_service.dart';
import '../services/imagen_local.dart';
import '../theme/app_theme.dart';
import '../widgets/dialogo_eliminar.dart';
import '../widgets/ficha_imagen.dart';
import '../widgets/nivel_badge.dart';
import 'catalogo_detalle_screen.dart';
import 'catalogo_form_screen.dart';

// Los demás archivos importan el enum desde aquí desde siempre; se conserva.
export '../models/tipo_catalogo.dart';

const _ordenNiveles = ['Muy alto', 'Alto', 'Medio - Alto', 'Medio', 'Bajo'];

String _normalizar(String s) {
  const de = 'áàäâéèëêíìïîóòöôúùüûñ';
  const a = 'aaaaeeeeiiiioooouuuun';
  final b = StringBuffer();
  for (final c in s.toLowerCase().runes) {
    final ch = String.fromCharCode(c);
    final i = de.indexOf(ch);
    b.write(i >= 0 ? a[i] : ch);
  }
  return b.toString();
}

/// Lista del catálogo (tabla fito_catalogo). Muestra al instante lo último guardado
/// en el dispositivo y se actualiza en segundo plano.
class CatalogoItemsScreen extends StatefulWidget {
  final TipoCatalogo tipo;

  /// Si es null se calcula con el rol del usuario en sesión (DOCENTE/ADMIN pueden editar).
  final bool? puedeEditar;
  const CatalogoItemsScreen({super.key, required this.tipo, this.puedeEditar});

  @override
  State<CatalogoItemsScreen> createState() => _CatalogoItemsScreenState();
}

class _CatalogoItemsScreenState extends State<CatalogoItemsScreen> {
  final _svc = CatalogoService.instance;
  final _busquedaCtrl = TextEditingController();

  List<FichaCatalogo>? _items;
  bool _actualizando = true;
  bool _sinConexion = false;
  String? _error;
  bool _puedeEditar = false;
  bool _permisoListo = false;
  bool _verEliminados = false;
  String _nivel = 'Todos';
  String _q = '';

  @override
  void initState() {
    super.initState();
    _puedeEditar = widget.puedeEditar ?? false;
    _permisoListo = widget.puedeEditar != null;
    _cargarPermiso();
    ImagenLocal.instance.iniciar().then((_) {
      if (mounted) setState(() {});
    });
    _cargar();
  }

  @override
  void dispose() {
    _busquedaCtrl.dispose();
    super.dispose();
  }

  Future<void> _cargarPermiso() async {
    if (widget.puedeEditar != null) return;
    final u = await AuthService.instance.obtenerUsuarioActual();
    if (mounted) {
      setState(() {
        _puedeEditar = u?.puedeEditarCatalogo ?? false;
        _permisoListo = true;
      });
    }
  }

  Future<void> _cargar() async {
    final ruta = widget.tipo.ruta;
    if (_items == null) {
      final guardado = await _svc.listarDeCache(ruta, inactivos: _verEliminados);
      if (mounted && guardado != null && _items == null) setState(() => _items = guardado);
    }
    if (!mounted) return;
    setState(() {
      _actualizando = true;
      _error = null;
    });
    try {
      final r = await _svc.listarConEstado(ruta, inactivos: _verEliminados);
      if (!mounted) return;
      setState(() {
        _items = r.items;
        _sinConexion = r.desdeCache;
        _actualizando = false;
        if (_nivel != 'Todos' && !r.items.any((f) => f.nivelImportancia == _nivel)) _nivel = 'Todos';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _actualizando = false;
      });
    }
  }

  void _alternarEliminados() {
    setState(() {
      _verEliminados = !_verEliminados;
      _items = null;
    });
    _cargar();
  }

  Future<void> _nuevo() async {
    final creada = await Navigator.push<FichaCatalogo>(
      context,
      MaterialPageRoute(builder: (_) => CatalogoFormScreen(tipo: widget.tipo)),
    );
    if (creada != null) {
      _mensaje('${widget.tipo.singular} "${creada.nombreComun}" creada');
      _cargar();
    }
  }

  Future<void> _abrirDetalle(FichaCatalogo f) async {
    final eliminada = await Navigator.push<FichaCatalogo>(
      context,
      MaterialPageRoute(
        builder: (_) => CatalogoDetalleScreen(tipo: widget.tipo, ficha: f, puedeEditar: _puedeEditar),
      ),
    );
    if (!mounted) return;
    _cargar();
    if (eliminada != null) _avisoEliminada(eliminada);
  }

  Future<void> _editar(FichaCatalogo f) async {
    final actualizada = await Navigator.push<FichaCatalogo>(
      context,
      MaterialPageRoute(builder: (_) => CatalogoFormScreen(tipo: widget.tipo, ficha: f)),
    );
    if (actualizada != null) {
      _mensaje('Cambios guardados en "${actualizada.nombreComun}"');
      _cargar();
    }
  }

  Future<void> _eliminar(FichaCatalogo f) async {
    if (!await confirmarEliminar(context, widget.tipo, f)) return;
    try {
      await _svc.desactivar(widget.tipo.ruta, f.id);
      if (!mounted) return;
      _cargar();
      _avisoEliminada(f);
    } catch (e) {
      _mensaje(e.toString());
    }
  }

  Future<void> _restaurar(FichaCatalogo f) async {
    try {
      await _svc.restaurar(widget.tipo.ruta, f.id);
      if (!mounted) return;
      _mensaje('"${f.nombreComun}" restaurada');
      _cargar();
    } catch (e) {
      _mensaje(e.toString());
    }
  }

  void _avisoEliminada(FichaCatalogo f) {
    final m = ScaffoldMessenger.of(context);
    m.hideCurrentSnackBar();
    m.showSnackBar(SnackBar(
      content: Text('"${f.nombreComun}" eliminada'),
      action: SnackBarAction(
        label: 'Deshacer',
        onPressed: () async {
          try {
            await _svc.restaurar(widget.tipo.ruta, f.id);
            if (mounted) _cargar();
          } catch (e) {
            _mensaje(e.toString());
          }
        },
      ),
    ));
  }

  void _mensaje(String texto) {
    if (!mounted) return;
    final m = ScaffoldMessenger.of(context);
    m.hideCurrentSnackBar();
    m.showSnackBar(SnackBar(content: Text(texto)));
  }

  List<FichaCatalogo> _filtrados() {
    final q = _normalizar(_q.trim());
    return _items!.where((f) {
      if (_nivel != 'Todos' && f.nivelImportancia != _nivel) return false;
      if (q.isEmpty) return true;
      final texto = _normalizar('${f.nombreComun} ${f.nombreCientifico ?? ''} ${f.clasificacion ?? ''} ${f.ingredienteActivo ?? ''}');
      return texto.contains(q);
    }).toList();
  }

  List<String> _nivelesPresentes() {
    final presentes = _items!.map((f) => f.nivelImportancia).whereType<String>().toSet();
    return _ordenNiveles.where(presentes.contains).toList();
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.tipo;
    return Scaffold(
      appBar: AppBar(
        title: Text(t.titulo),
        actions: [
          if (_puedeEditar)
            IconButton(
              tooltip: _verEliminados ? 'Ocultar eliminadas' : 'Ver eliminadas',
              icon: Icon(_verEliminados ? Icons.visibility : Icons.visibility_off_outlined),
              onPressed: _alternarEliminados,
            ),
        ],
      ),
      floatingActionButton: _puedeEditar
          ? FloatingActionButton.extended(
              onPressed: _nuevo,
              icon: const Icon(Icons.add),
              label: Text(t.nuevo),
            )
          : null,
      body: _cuerpo(),
    );
  }

  Widget _cuerpo() {
    if (_items == null) {
      if (_error != null) return _vistaError();
      return const Center(child: CircularProgressIndicator());
    }
    final lista = _filtrados();
    final niveles = widget.tipo == TipoCatalogo.tratamiento ? <String>[] : _nivelesPresentes();
    return Column(
      children: [
        if (_actualizando) const LinearProgressIndicator(minHeight: 2),
        if (_sinConexion)
          Container(
            width: double.infinity,
            color: AppColors.tertiarySoft,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: const Row(children: [
              Icon(Icons.cloud_off, size: 16, color: AppColors.tertiary),
              SizedBox(width: 8),
              Expanded(
                child: Text('Sin conexión: mostrando los últimos datos guardados',
                    style: TextStyle(fontSize: 12, color: AppColors.tertiary, fontWeight: FontWeight.w600)),
              ),
            ]),
          ),
        if (_permisoListo && !_puedeEditar)
          Container(
            width: double.infinity,
            color: AppColors.primarySoft,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: const Row(children: [
              Icon(Icons.lock_outline, size: 16, color: AppColors.primary),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Modo lectura: para agregar, editar o eliminar necesitas rol Docente o Administrador.',
                  style: TextStyle(fontSize: 12, color: AppColors.primary, fontWeight: FontWeight.w600),
                ),
              ),
            ]),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: TextField(
            controller: _busquedaCtrl,
            onChanged: (v) => setState(() => _q = v),
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: 'Buscar por nombre o clasificación',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _q.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Borrar búsqueda',
                      icon: const Icon(Icons.close),
                      onPressed: () {
                        _busquedaCtrl.clear();
                        setState(() => _q = '');
                      },
                    ),
            ),
          ),
        ),
        if (niveles.length > 1)
          SizedBox(
            height: 46,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              children: [
                for (final n in ['Todos', ...niveles])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(n, style: const TextStyle(fontSize: 12)),
                      selected: _nivel == n,
                      onSelected: (_) => setState(() => _nivel = n),
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 4, 18, 2),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(
              '${lista.length} ${lista.length == 1 ? widget.tipo.singular.toLowerCase() : widget.tipo.titulo.toLowerCase()}',
              style: const TextStyle(fontSize: 12, color: AppColors.textMuted, fontWeight: FontWeight.w600),
            ),
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _cargar,
            child: lista.isEmpty ? _vistaVacia() : _listado(lista),
          ),
        ),
      ],
    );
  }

  Widget _listado(List<FichaCatalogo> lista) {
    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 96),
      itemCount: lista.length,
      itemBuilder: (_, i) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: _FichaCard(
          tipo: widget.tipo,
          ficha: lista[i],
          puedeEditar: _puedeEditar,
          onTap: () => _abrirDetalle(lista[i]),
          onEditar: () => _editar(lista[i]),
          onEliminar: () => _eliminar(lista[i]),
          onRestaurar: () => _restaurar(lista[i]),
        ),
      ),
    );
  }

  Widget _vistaVacia() {
    final t = widget.tipo;
    final hayFiltro = _q.trim().isNotEmpty || _nivel != 'Todos';
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        const SizedBox(height: 56),
        Icon(hayFiltro ? Icons.search_off : t.icon, size: 56, color: AppColors.textMuted),
        const SizedBox(height: 12),
        Text(
          hayFiltro ? 'No hay resultados' : 'Aún no hay ${t.titulo.toLowerCase()}',
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Text(
            hayFiltro
                ? 'Prueba con otra búsqueda o quita el filtro.'
                : (_puedeEditar ? 'Toca "${t.nuevo}" para agregar la primera.' : 'Cuando se agreguen, aparecerán aquí.'),
            textAlign: TextAlign.center,
            style: const TextStyle(color: AppColors.textMuted),
          ),
        ),
      ],
    );
  }

  Widget _vistaError() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.cloud_off, size: 48, color: AppColors.textMuted),
          const SizedBox(height: 12),
          Text(_error ?? 'Error', textAlign: TextAlign.center),
          const SizedBox(height: 12),
          OutlinedButton.icon(onPressed: _cargar, icon: const Icon(Icons.refresh), label: const Text('Reintentar')),
        ]),
      ),
    );
  }
}

/// Tarjeta de una ficha. Sin sombras ni capas de opacidad para que el
/// desplazamiento sea fluido en teléfonos de gama baja.
class _FichaCard extends StatelessWidget {
  final TipoCatalogo tipo;
  final FichaCatalogo ficha;
  final bool puedeEditar;
  final VoidCallback onTap;
  final VoidCallback onEditar;
  final VoidCallback onEliminar;
  final VoidCallback onRestaurar;
  const _FichaCard({
    required this.tipo,
    required this.ficha,
    required this.puedeEditar,
    required this.onTap,
    required this.onEditar,
    required this.onEliminar,
    required this.onRestaurar,
  });

  @override
  Widget build(BuildContext context) {
    final f = ficha;
    final inactiva = f.estado != 'ACTIVO';
    final sub = f.nombreCientifico?.isNotEmpty == true
        ? f.nombreCientifico!
        : (f.ingredienteActivo?.isNotEmpty == true ? f.ingredienteActivo! : (f.clasificacion ?? ''));
    return Material(
      color: inactiva ? AppColors.surfaceTonal : Colors.white,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            children: [
              FichaImagen(tipo: tipo, codigo: f.codigo, ancho: 64, alto: 64, radio: 12, cacheWidth: 192),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      f.nombreComun,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: inactiva ? AppColors.textMuted : AppColors.primary,
                      ),
                    ),
                    if (sub.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        sub,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12, fontStyle: FontStyle.italic, color: AppColors.textMuted),
                      ),
                    ],
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        if (inactiva)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(color: AppColors.dangerSoft, borderRadius: BorderRadius.circular(8)),
                            child: const Text('Eliminada',
                                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.danger)),
                          ),
                        if (f.nivelImportancia != null && f.nivelImportancia!.isNotEmpty) NivelBadge(f.nivelImportancia!),
                        if (tipo == TipoCatalogo.tratamiento && f.dosis?.isNotEmpty == true)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(color: tipo.colorSuave, borderRadius: BorderRadius.circular(8)),
                            child: Text(f.dosis!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: tipo.color)),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              if (puedeEditar)
                PopupMenuButton<String>(
                  tooltip: 'Acciones',
                  icon: const Icon(Icons.more_vert, color: AppColors.textMuted),
                  onSelected: (v) {
                    if (v == 'editar') onEditar();
                    if (v == 'eliminar') onEliminar();
                    if (v == 'restaurar') onRestaurar();
                  },
                  itemBuilder: (_) => [
                    const PopupMenuItem(
                      value: 'editar',
                      child: ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: Icon(Icons.edit_outlined), title: Text('Editar')),
                    ),
                    if (inactiva)
                      const PopupMenuItem(
                        value: 'restaurar',
                        child: ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: Icon(Icons.restore), title: Text('Restaurar')),
                      )
                    else
                      const PopupMenuItem(
                        value: 'eliminar',
                        child: ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(Icons.delete_outline, color: AppColors.danger),
                          title: Text('Eliminar', style: TextStyle(color: AppColors.danger)),
                        ),
                      ),
                  ],
                )
              else
                const Icon(Icons.chevron_right, color: AppColors.textMuted),
            ],
          ),
        ),
      ),
    );
  }
}
