import '../theme/app_theme.dart';
import 'package:flutter/material.dart';
import '../services/auth_service.dart';
import '../services/catalogo_service.dart';

enum TipoCatalogo { enfermedad, plaga, tratamiento }

extension TipoCatalogoX on TipoCatalogo {
  String get titulo => switch (this) {
        TipoCatalogo.enfermedad => 'Enfermedades',
        TipoCatalogo.plaga => 'Plagas',
        TipoCatalogo.tratamiento => 'Tratamientos',
      };
  String get singular => switch (this) {
        TipoCatalogo.enfermedad => 'Enfermedad',
        TipoCatalogo.plaga => 'Plaga',
        TipoCatalogo.tratamiento => 'Tratamiento',
      };
  /// Segmento de la ruta del backend: /catalogo/<ruta>
  String get ruta => switch (this) {
        TipoCatalogo.enfermedad => 'enfermedades',
        TipoCatalogo.plaga => 'plagas',
        TipoCatalogo.tratamiento => 'tratamientos',
      };
  IconData get icon => switch (this) {
        TipoCatalogo.enfermedad => Icons.coronavirus_outlined,
        TipoCatalogo.plaga => Icons.bug_report_outlined,
        TipoCatalogo.tratamiento => Icons.medication_outlined,
      };
  Color get color => switch (this) {
        TipoCatalogo.enfermedad => AppColors.primaryLight,
        TipoCatalogo.plaga => AppColors.tertiary,
        TipoCatalogo.tratamiento => AppColors.secondaryDark,
      };
}

/// Lista del catálogo leída de la BD (tabla fito_catalogo).
class CatalogoItemsScreen extends StatefulWidget {
  final TipoCatalogo tipo;
  /// Si es null se calcula con el rol del usuario en sesión (DOCENTE/ADMIN pueden editar).
  final bool? puedeEditar;
  const CatalogoItemsScreen({super.key, required this.tipo, this.puedeEditar});

  @override
  State<CatalogoItemsScreen> createState() => _CatalogoItemsScreenState();
}

class _CatalogoItemsScreenState extends State<CatalogoItemsScreen> {
  late Future<List<FichaCatalogo>> _futuro;
  bool _puedeEditar = false;

  @override
  void initState() {
    super.initState();
    _puedeEditar = widget.puedeEditar ?? false;
    _cargarPermiso();
    _futuro = CatalogoService.instance.listar(widget.tipo.ruta);
  }

  Future<void> _cargarPermiso() async {
    if (widget.puedeEditar != null) return;
    final u = await AuthService.instance.obtenerUsuarioActual();
    if (mounted) setState(() => _puedeEditar = u?.puedeEditarCatalogo ?? false);
  }

  void _recargar() => setState(() => _futuro = CatalogoService.instance.listar(widget.tipo.ruta));

  Future<void> _abrirFormulario([FichaCatalogo? ficha]) async {
    final guardado = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => CatalogoFormScreen(tipo: widget.tipo, ficha: ficha)),
    );
    if (guardado == true) _recargar();
  }

  Future<void> _abrirDetalle(FichaCatalogo f) async {
    final cambio = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => CatalogoDetalleScreen(tipo: widget.tipo, ficha: f, puedeEditar: _puedeEditar),
      ),
    );
    if (cambio == true) _recargar();
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.tipo;
    return Scaffold(
      appBar: AppBar(title: Text(t.titulo)),
      floatingActionButton: _puedeEditar
          ? FloatingActionButton.extended(
              onPressed: () => _abrirFormulario(),
              icon: const Icon(Icons.add),
              label: const Text('Nuevo'),
            )
          : null,
      body: FutureBuilder<List<FichaCatalogo>>(
        future: _futuro,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.cloud_off, size: 48, color: Colors.grey.shade500),
                  const SizedBox(height: 12),
                  Text(snap.error.toString(), textAlign: TextAlign.center),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(onPressed: _recargar, icon: const Icon(Icons.refresh), label: const Text('Reintentar')),
                ]),
              ),
            );
          }
          final items = snap.data!;
          if (items.isEmpty) {
            return Center(child: Text('Aún no hay ${t.titulo.toLowerCase()} registrados.'));
          }
          return RefreshIndicator(
            onRefresh: () async => _recargar(),
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
              itemCount: items.length,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (_, i) {
                final f = items[i];
                final sub = f.nombreCientifico?.isNotEmpty == true
                    ? f.nombreCientifico!
                    : (f.ingredienteActivo?.isNotEmpty == true ? f.ingredienteActivo! : (f.clasificacion ?? ''));
                return Card(
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: BorderSide(color: Colors.grey.shade300),
                  ),
                  child: ListTile(
                    onTap: () => _abrirDetalle(f),
                    leading: CircleAvatar(
                      backgroundColor: t.color.withOpacity(0.12),
                      child: Icon(t.icon, color: t.color),
                    ),
                    title: Text(f.nombreComun, style: const TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: sub.isEmpty ? null : Text(sub, style: const TextStyle(fontStyle: FontStyle.italic)),
                    trailing: f.nivelImportancia == null
                        ? const Icon(Icons.chevron_right)
                        : Chip(
                            label: Text(f.nivelImportancia!, style: const TextStyle(fontSize: 11)),
                            visualDensity: VisualDensity.compact,
                          ),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }
}

/// Detalle de una ficha. Editar/Desactivar solo si [puedeEditar].
class CatalogoDetalleScreen extends StatefulWidget {
  final TipoCatalogo tipo;
  final FichaCatalogo ficha;
  final bool puedeEditar;
  const CatalogoDetalleScreen({super.key, required this.tipo, required this.ficha, required this.puedeEditar});

  @override
  State<CatalogoDetalleScreen> createState() => _CatalogoDetalleScreenState();
}

class _CatalogoDetalleScreenState extends State<CatalogoDetalleScreen> {
  late FichaCatalogo _f = widget.ficha;
  bool _cambio = false;
  Future<List<FichaCatalogo>>? _tratamientos;

  @override
  void initState() {
    super.initState();
    if (widget.tipo != TipoCatalogo.tratamiento) {
      _tratamientos = CatalogoService.instance.tratamientosDe(widget.tipo.ruta, _f.id);
    }
  }

  Future<void> _editar() async {
    final guardado = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => CatalogoFormScreen(tipo: widget.tipo, ficha: _f)),
    );
    if (guardado == true && mounted) {
      // Se recarga la lista; aquí volvemos para que se refresque.
      Navigator.pop(context, true);
    }
  }

  Future<void> _desactivar() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text('Desactivar ${widget.tipo.singular.toLowerCase()}'),
        content: Text('"${_f.nombreComun}" dejará de mostrarse en el catálogo. Los registros históricos se conservan.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Desactivar')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await CatalogoService.instance.desactivar(widget.tipo.ruta, _f.id);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  Widget _bloque(String titulo, List<String> items) {
    if (items.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(titulo, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
        const SizedBox(height: 6),
        ...items.map((s) => Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('•  '),
                Expanded(child: Text(s)),
              ]),
            )),
      ]),
    );
  }

  Widget _campo(String etiqueta, String? valor) {
    if (valor == null || valor.trim().isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(etiqueta, style: TextStyle(fontSize: 12, color: AppColors.textMuted, fontWeight: FontWeight.w600)),
        Text(valor),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.tipo;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.pop(context, _cambio);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(t.singular),
          actions: [
            if (widget.puedeEditar) ...[
              IconButton(onPressed: _editar, icon: const Icon(Icons.edit_outlined), tooltip: 'Editar'),
              IconButton(onPressed: _desactivar, icon: const Icon(Icons.delete_outline), tooltip: 'Desactivar'),
            ],
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Row(children: [
              CircleAvatar(radius: 26, backgroundColor: t.color.withOpacity(0.12), child: Icon(t.icon, color: t.color, size: 28)),
              const SizedBox(width: 14),
              Expanded(
                child: Text(_f.nombreComun, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
              ),
            ]),
            _campo('Nombre científico', _f.nombreCientifico),
            _campo('Clasificación', _f.clasificacion),
            _campo('Nivel de importancia', _f.nivelImportancia),
            _campo('Ingrediente activo', _f.ingredienteActivo),
            _campo('Dosis', _f.dosis),
            _campo('Modo de uso', _f.modoUso),
            _campo('Descripción', _f.descripcion),
            _bloque('Síntomas', _f.sintomas),
            _bloque('Órganos afectados', _f.organosAfectados),
            _bloque('Condiciones favorables', _f.condicionesFavorables),
            if (_tratamientos != null)
              FutureBuilder<List<FichaCatalogo>>(
                future: _tratamientos,
                builder: (_, s) {
                  if (!s.hasData || s.data!.isEmpty) return const SizedBox.shrink();
                  return _bloque('Tratamientos asociados', s.data!.map((e) => e.nombreComun).toList());
                },
              ),
          ],
        ),
      ),
    );
  }
}

/// Crear o editar. Guarda en la BD vía POST/PATCH /catalogo/<ruta>. Solo DOCENTE/ADMIN (lo exige el backend).
class CatalogoFormScreen extends StatefulWidget {
  final TipoCatalogo tipo;
  final FichaCatalogo? ficha;
  const CatalogoFormScreen({super.key, required this.tipo, this.ficha});

  @override
  State<CatalogoFormScreen> createState() => _CatalogoFormScreenState();
}

class _CatalogoFormScreenState extends State<CatalogoFormScreen> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _nombre, _cientifico, _clasif, _descripcion, _sintomas, _organos, _condiciones, _ingrediente, _dosis, _modoUso;
  String? _nivel;
  bool _guardando = false;

  // Para tratamientos: a qué enfermedades/plagas aplica
  final Set<int> _relacionados = {};
  List<FichaCatalogo> _enfermedades = [];
  List<FichaCatalogo> _plagas = [];

  static const _niveles = ['Bajo', 'Medio', 'Medio - Alto', 'Alto', 'Muy alto'];

  bool get _esTratamiento => widget.tipo == TipoCatalogo.tratamiento;

  @override
  void initState() {
    super.initState();
    final f = widget.ficha;
    String j(List<String>? l) => (l ?? []).join('\n');
    _nombre = TextEditingController(text: f?.nombreComun);
    _cientifico = TextEditingController(text: f?.nombreCientifico);
    _clasif = TextEditingController(text: f?.clasificacion);
    _descripcion = TextEditingController(text: f?.descripcion);
    _sintomas = TextEditingController(text: j(f?.sintomas));
    _organos = TextEditingController(text: j(f?.organosAfectados));
    _condiciones = TextEditingController(text: j(f?.condicionesFavorables));
    _ingrediente = TextEditingController(text: f?.ingredienteActivo);
    _dosis = TextEditingController(text: f?.dosis);
    _modoUso = TextEditingController(text: f?.modoUso);
    _nivel = _niveles.contains(f?.nivelImportancia) ? f!.nivelImportancia : null;
    if (f != null) _relacionados.addAll(f.relacionados);
    if (_esTratamiento) _cargarOpciones();
  }

  Future<void> _cargarOpciones() async {
    try {
      final r = await Future.wait([
        CatalogoService.instance.listar('enfermedades'),
        CatalogoService.instance.listar('plagas'),
      ]);
      if (mounted) setState(() { _enfermedades = r[0]; _plagas = r[1]; });
    } catch (_) {}
  }

  @override
  void dispose() {
    for (final c in [_nombre, _cientifico, _clasif, _descripcion, _sintomas, _organos, _condiciones, _ingrediente, _dosis, _modoUso]) {
      c.dispose();
    }
    super.dispose();
  }

  List<String> _lineas(TextEditingController c) =>
      c.text.split('\n').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();

  String? _opt(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();

  Future<void> _guardar() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _guardando = true);

    final body = <String, dynamic>{
      'nombreComun': _nombre.text.trim(),
      if (_opt(_descripcion) != null) 'descripcion': _opt(_descripcion),
    };
    if (_esTratamiento) {
      body['ingredienteActivo'] = _ingrediente.text.trim();
      body['dosis'] = _dosis.text.trim();
      body['modoUso'] = _modoUso.text.trim();
      body['clasificacion'] = _clasif.text.trim();
      body['relacionados'] = _relacionados.toList();
    } else {
      body['nombreCientifico'] = _cientifico.text.trim();
      body['clasificacion'] = _clasif.text.trim();
      if (_nivel != null) body['nivelImportancia'] = _nivel;
      body['sintomas'] = _lineas(_sintomas);
      body['organosAfectados'] = _lineas(_organos);
      body['condicionesFavorables'] = _lineas(_condiciones);
    }

    try {
      if (widget.ficha == null) {
        await CatalogoService.instance.crear(widget.tipo.ruta, body);
      } else {
        await CatalogoService.instance.editar(widget.tipo.ruta, widget.ficha!.id, body);
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Guardado correctamente')));
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _guardando = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  Widget _txt(String label, TextEditingController c, {int lineas = 1, String? hint, bool requerido = false}) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: TextFormField(
          controller: c,
          minLines: lineas,
          maxLines: lineas == 1 ? 1 : lineas + 3,
          decoration: InputDecoration(labelText: label + (requerido ? ' *' : ''), hintText: hint, border: const OutlineInputBorder()),
          validator: requerido ? (v) => (v == null || v.trim().isEmpty) ? 'Campo obligatorio' : null : null,
        ),
      );

  @override
  Widget build(BuildContext context) {
    final t = widget.tipo;
    final editando = widget.ficha != null;
    return Scaffold(
      appBar: AppBar(title: Text('${editando ? 'Editar' : 'Nueva'} ${t.singular.toLowerCase()}')),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            _txt('Nombre común', _nombre, requerido: true),
            if (!_esTratamiento) ...[
              _txt('Nombre científico', _cientifico),
              _txt('Clasificación', _clasif),
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: DropdownButtonFormField<String>(
                  value: _nivel,
                  decoration: const InputDecoration(labelText: 'Nivel de importancia', border: OutlineInputBorder()),
                  items: _niveles.map((n) => DropdownMenuItem(value: n, child: Text(n))).toList(),
                  onChanged: (v) => setState(() => _nivel = v),
                ),
              ),
              _txt('Descripción', _descripcion, lineas: 3),
              _txt('Síntomas', _sintomas, lineas: 3, hint: 'Uno por línea'),
              _txt('Órganos afectados', _organos, lineas: 2, hint: 'Uno por línea'),
              _txt('Condiciones favorables', _condiciones, lineas: 2, hint: 'Una por línea'),
            ] else ...[
              _txt('Ingrediente activo', _ingrediente),
              _txt('Dosis', _dosis, hint: 'Ej. 1 L por 200 L de agua'),
              _txt('Modo de uso', _modoUso, lineas: 3),
              _txt('Descripción', _descripcion, lineas: 3),
              const Text('Aplica para', style: TextStyle(fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 4, children: [
                for (final e in [..._enfermedades, ..._plagas])
                  FilterChip(
                    label: Text(e.nombreComun, style: const TextStyle(fontSize: 12)),
                    avatar: Icon(e.tipo == 'PLAGA' ? Icons.bug_report_outlined : Icons.coronavirus_outlined, size: 16),
                    selected: _relacionados.contains(e.id),
                    onSelected: (s) => setState(() => s ? _relacionados.add(e.id) : _relacionados.remove(e.id)),
                  ),
              ]),
              const SizedBox(height: 14),
            ],
            const SizedBox(height: 6),
            FilledButton(
              onPressed: _guardando ? null : _guardar,
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
              child: _guardando
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Text('Guardar'),
            ),
          ],
        ),
      ),
    );
  }
}
