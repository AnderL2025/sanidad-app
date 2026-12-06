import 'dart:typed_data';
import 'package:material_ui/material_ui.dart';
import '../models/tipo_catalogo.dart';
import '../services/api_client.dart' show textoError;
import '../services/catalogo_service.dart';
import '../services/imagen_local.dart';
import '../theme/app_theme.dart';
import '../widgets/dialogo_eliminar.dart';
import '../widgets/ficha_imagen.dart';

const _niveles = ['Bajo', 'Medio', 'Medio - Alto', 'Alto', 'Muy alto'];

/// Crear o editar una ficha. Guarda en la BD vía POST/PATCH `/catalogo/<ruta>`
/// (solo DOCENTE/ADMIN: lo exige el backend). Devuelve la ficha guardada.
/// La imagen oficial es opcional: se comprime en el teléfono y se sube al servidor después de guardar la ficha.
class CatalogoFormScreen extends StatefulWidget {
  final TipoCatalogo tipo;
  final FichaCatalogo? ficha;
  const CatalogoFormScreen({super.key, required this.tipo, this.ficha});

  @override
  State<CatalogoFormScreen> createState() => _CatalogoFormScreenState();
}

class _CatalogoFormScreenState extends State<CatalogoFormScreen> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _nombre, _cientifico, _clasif, _descripcion, _ingrediente, _dosis, _modoUso;
  String? _nivel;
  late List<String> _sintomas, _organos, _condiciones;

  // Imagen oficial: [_fotoNueva] es una elegida (ya comprimida) y aún no subida; [_quitarFoto] pide quitar la existente.
  Uint8List? _fotoNueva;
  bool _quitarFoto = false;

  // Tratamientos: a qué enfermedades/plagas aplica
  final Set<int> _relacionados = {};
  List<FichaCatalogo> _opciones = [];
  bool _cargandoOpciones = false;

  bool _guardando = false;
  bool _sucio = false;

  bool get _esTratamiento => widget.tipo == TipoCatalogo.tratamiento;
  bool get _editando => widget.ficha != null;

  @override
  void initState() {
    super.initState();
    final f = widget.ficha;
    _nombre = TextEditingController(text: f?.nombreComun);
    _cientifico = TextEditingController(text: f?.nombreCientifico);
    _clasif = TextEditingController(text: f?.clasificacion);
    _descripcion = TextEditingController(text: f?.descripcion);
    _ingrediente = TextEditingController(text: f?.ingredienteActivo);
    _dosis = TextEditingController(text: f?.dosis);
    _modoUso = TextEditingController(text: f?.modoUso);
    _nivel = _niveles.contains(f?.nivelImportancia) ? f!.nivelImportancia : null;
    _sintomas = [...?f?.sintomas];
    _organos = [...?f?.organosAfectados];
    _condiciones = [...?f?.condicionesFavorables];
    if (f != null) _relacionados.addAll(f.relacionados);
    ImagenLocal.instance.iniciar().then((_) {
      if (mounted) setState(() {});
    });
    if (_esTratamiento) _cargarOpciones();
  }

  Future<void> _cargarOpciones() async {
    setState(() => _cargandoOpciones = true);
    try {
      final r = await Future.wait([
        CatalogoService.instance.listar('enfermedades'),
        CatalogoService.instance.listar('plagas'),
      ]);
      if (mounted) setState(() => _opciones = [...r[0], ...r[1]]);
    } catch (_) {
      // Sin la lista no se puede vincular; el resto del formulario sigue funcionando.
    }
    if (mounted) setState(() => _cargandoOpciones = false);
  }

  @override
  void dispose() {
    for (final c in [_nombre, _cientifico, _clasif, _descripcion, _ingrediente, _dosis, _modoUso]) {
      c.dispose();
    }
    super.dispose();
  }

  void _marcarSucio() {
    if (!_sucio) setState(() => _sucio = true);
  }

  Future<void> _elegirFoto() async {
    try {
      final p = await ImagenLocal.instance.elegirDeGaleria();
      if (p == null || !mounted) return;
      setState(() {
        _fotoNueva = p;
        _quitarFoto = false;
        _sucio = true;
      });
    } catch (_) {
      _aviso('No se pudo abrir o procesar la imagen. Prueba con otra foto.');
    }
  }

  void _aviso(String t) {
    if (!mounted) return;
    final m = ScaffoldMessenger.of(context);
    m.hideCurrentSnackBar();
    m.showSnackBar(SnackBar(content: Text(t)));
  }

  Future<void> _guardar() async {
    if (_guardando) return;
    if (!_form.currentState!.validate()) {
      _aviso('Revisa los campos marcados.');
      return;
    }
    FocusScope.of(context).unfocus();
    final nombre = _nombre.text.trim();
    final seguro = await confirmarAccion(
      context,
      titulo: _editando ? '¿Guardar cambios?' : '¿Guardar ${widget.tipo.conArticulo}?',
      mensaje: nombre,
      icono: Icons.save_outlined,
    );
    if (!seguro || !mounted) return;
    setState(() => _guardando = true);

    // En edición se envían todos los campos (vacío = borrar el dato).
    final body = <String, dynamic>{
      'nombreComun': _nombre.text.trim(),
      'descripcion': _descripcion.text.trim(),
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
      body['sintomas'] = _sintomas;
      body['organosAfectados'] = _organos;
      body['condicionesFavorables'] = _condiciones;
    }

    try {
      final guardada = _editando
          ? await CatalogoService.instance.editar(widget.tipo.ruta, widget.ficha!.id, body)
          : await CatalogoService.instance.crear(widget.tipo.ruta, body);
      // La ficha ya está en la BD: si la imagen falla, se avisa y se cierra igual (se puede subir desde el detalle).
      var resultado = guardada;
      try {
        if (_fotoNueva != null) {
          resultado = await CatalogoService.instance.subirImagen(widget.tipo.ruta, guardada.id, _fotoNueva!);
          if (resultado.imagenUrl != null) await ImagenLocal.instance.guardarBytes(resultado.imagenUrl!, _fotoNueva!);
        } else if (_quitarFoto && guardada.imagenUrl != null) {
          await CatalogoService.instance.quitarImagen(widget.tipo.ruta, guardada.id);
          await ImagenLocal.instance.olvidarFicha(widget.tipo, guardada.id);
          resultado = guardada.conImagen(null);
        }
      } catch (e) {
        if (mounted) {
          await showDialog<void>(
            context: context,
            builder: (c) => AlertDialog(
              title: const Text('La ficha se guardó, la imagen no'),
              content: Text('${textoError(e)}\n\nPuedes intentarlo de nuevo desde el detalle de la ficha, en el botón de imagen.'),
              actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Entendido'))],
            ),
          );
        }
      }
      if (!mounted) return;
      _sucio = false;
      Navigator.pop(context, resultado);
    } catch (e) {
      if (!mounted) return;
      setState(() => _guardando = false);
      _aviso(textoError(e));
    }
  }

  Future<bool> _confirmarSalir() async {
    final r = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('¿Descartar los cambios?'),
        content: const Text('Tienes cambios sin guardar.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Seguir editando')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Descartar')),
        ],
      ),
    );
    return r == true;
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.tipo;
    return PopScope(
      canPop: !_sucio || _guardando,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final salir = await _confirmarSalir();
        if (salir && context.mounted) Navigator.pop(context);
      },
      child: Scaffold(
        appBar: AppBar(title: Text(_editando ? 'Editar ${t.singular.toLowerCase()}' : t.nuevo)),
        body: Form(
          key: _form,
          onChanged: _marcarSucio,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            children: [
              _bloqueFoto(),
              _Grupo(
                titulo: 'Datos principales',
                hijos: [
                  _campo('Nombre común', _nombre, requerido: true, max: 200, ayuda: _esTratamiento ? 'Ej. Difenoconazol 250 EC' : 'Ej. Antracnosis'),
                  if (!_esTratamiento) _campo('Nombre científico', _cientifico, max: 255, ayuda: 'Ej. Colletotrichum gloeosporioides'),
                  _campo('Clasificación', _clasif, max: 255, ayuda: _esTratamiento ? 'Ej. Fungicida sistémico' : 'Ej. Enfermedad fungosa'),
                  if (!_esTratamiento) _selectorNivel(),
                ],
              ),
              if (_esTratamiento)
                _Grupo(
                  titulo: 'Ficha técnica',
                  hijos: [
                    _campo('Ingrediente activo', _ingrediente, max: 200),
                    _campo('Dosis', _dosis, max: 200, ayuda: 'Ej. 1 L por 200 L de agua'),
                    _campo('Modo de uso', _modoUso, lineas: 3, max: 4000),
                  ],
                ),
              _Grupo(
                titulo: 'Descripción',
                hijos: [_campo('Descripción', _descripcion, lineas: 4, max: 4000)],
              ),
              if (!_esTratamiento) ...[
                _Grupo(titulo: 'Síntomas', hijos: [
                  _ListaEditable(items: _sintomas, etiqueta: 'Agregar síntoma', alCambiar: _marcarSucio),
                ]),
                _Grupo(titulo: 'Órganos afectados', hijos: [
                  _ListaEditable(items: _organos, etiqueta: 'Agregar órgano (hojas, frutos…)', alCambiar: _marcarSucio),
                ]),
                _Grupo(titulo: 'Condiciones favorables', hijos: [
                  _ListaEditable(items: _condiciones, etiqueta: 'Agregar condición', alCambiar: _marcarSucio),
                ]),
              ] else
                _Grupo(titulo: 'Aplica para', hijos: [_selectorRelacionados()]),
            ],
          ),
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: ElevatedButton.icon(
              onPressed: _guardando ? null : _guardar,
              icon: _guardando
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Icon(Icons.save_outlined),
              label: Text(_guardando ? 'Guardando...' : (_editando ? 'Guardar cambios' : 'Crear')),
            ),
          ),
        ),
      ),
    );
  }

  Widget _bloqueFoto() {
    final t = widget.tipo;
    final hayExistente = _editando && widget.ficha!.imagenUrl != null && !_quitarFoto;
    Widget imagen;
    if (_fotoNueva != null) {
      imagen = ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Image.memory(_fotoNueva!, width: 96, height: 96, fit: BoxFit.cover, cacheWidth: 288),
      );
    } else if (hayExistente) {
      imagen = FichaImagen(tipo: t, imagenUrl: widget.ficha!.imagenUrl, ancho: 96, alto: 96, radio: 16, cacheWidth: 288);
    } else {
      imagen = Container(
        width: 96,
        height: 96,
        decoration: BoxDecoration(color: t.colorSuave, borderRadius: BorderRadius.circular(16)),
        child: Icon(Icons.add_a_photo_outlined, color: t.color, size: 34),
      );
    }
    final tieneFoto = _fotoNueva != null || hayExistente;
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.border)),
      child: Row(children: [
        InkWell(borderRadius: BorderRadius.circular(16), onTap: _elegirFoto, child: imagen),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Imagen (opcional)', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
            const SizedBox(height: 2),
            const Text('Se sube al servidor y la verán todos en la ficha. Usa fotos propias o de uso permitido.',
                style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
            const SizedBox(height: 6),
            Wrap(spacing: 8, children: [
              OutlinedButton.icon(
                onPressed: _elegirFoto,
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 36), padding: const EdgeInsets.symmetric(horizontal: 12)),
                icon: const Icon(Icons.photo_library_outlined, size: 18),
                label: Text(tieneFoto ? 'Cambiar' : 'Galería'),
              ),
              if (tieneFoto)
                TextButton(
                  onPressed: () => setState(() {
                    _fotoNueva = null;
                    _quitarFoto = true;
                    _sucio = true;
                  }),
                  child: const Text('Quitar'),
                ),
            ]),
          ]),
        ),
      ]),
    );
  }

  Widget _campo(String etiqueta, TextEditingController c, {int lineas = 1, int? max, String? ayuda, bool requerido = false}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextFormField(
        controller: c,
        minLines: lineas,
        maxLines: lineas == 1 ? 1 : lineas + 3,
        maxLength: max,
        textCapitalization: TextCapitalization.sentences,
        textInputAction: lineas == 1 ? TextInputAction.next : TextInputAction.newline,
        decoration: InputDecoration(
          labelText: etiqueta + (requerido ? ' *' : ''),
          hintText: ayuda,
          counterText: '',
          alignLabelWithHint: lineas > 1,
        ),
        validator: requerido
            ? (v) {
                final s = v?.trim() ?? '';
                if (s.isEmpty) return 'Campo obligatorio';
                if (s.length < 3) return 'Escribe al menos 3 caracteres';
                return null;
              }
            : null,
      ),
    );
  }

  Widget _selectorNivel() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Nivel de importancia', style: TextStyle(fontSize: 12, color: AppColors.textMuted, fontWeight: FontWeight.w600)),
        const SizedBox(height: 6),
        Wrap(spacing: 8, runSpacing: 4, children: [
          for (final n in _niveles)
            ChoiceChip(
              label: Text(n, style: const TextStyle(fontSize: 12)),
              selected: _nivel == n,
              onSelected: (s) => setState(() {
                _nivel = s ? n : null;
                _sucio = true;
              }),
            ),
        ]),
      ]),
    );
  }

  Widget _selectorRelacionados() {
    if (_cargandoOpciones) {
      return const Padding(padding: EdgeInsets.all(8), child: Center(child: CircularProgressIndicator()));
    }
    if (_opciones.isEmpty) {
      return const Text('No se pudo cargar la lista de enfermedades y plagas.', style: TextStyle(color: AppColors.textMuted));
    }
    return Wrap(spacing: 8, runSpacing: 4, children: [
      for (final e in _opciones)
        FilterChip(
          label: Text(e.nombreComun, style: const TextStyle(fontSize: 12)),
          avatar: Icon(e.tipo == 'PLAGA' ? Icons.bug_report_outlined : Icons.coronavirus_outlined, size: 16),
          selected: _relacionados.contains(e.id),
          onSelected: (s) => setState(() {
            s ? _relacionados.add(e.id) : _relacionados.remove(e.id);
            _sucio = true;
          }),
        ),
    ]);
  }
}

class _Grupo extends StatelessWidget {
  final String titulo;
  final List<Widget> hijos;
  const _Grupo({required this.titulo, required this.hijos});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.border)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(titulo, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14, color: AppColors.primary)),
        const SizedBox(height: 12),
        ...hijos,
      ]),
    );
  }
}

/// Lista de textos cortos: se escribe, se agrega con "+" o con Enter y se quita con la "x".
class _ListaEditable extends StatefulWidget {
  final List<String> items; // se modifica en el sitio
  final String etiqueta;
  final VoidCallback alCambiar;
  const _ListaEditable({required this.items, required this.etiqueta, required this.alCambiar});

  @override
  State<_ListaEditable> createState() => _ListaEditableState();
}

class _ListaEditableState extends State<_ListaEditable> {
  final _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _agregar() {
    final t = _ctrl.text.trim();
    if (t.isEmpty) return;
    if (widget.items.length >= 60) return;
    if (!widget.items.any((x) => x.toLowerCase() == t.toLowerCase())) {
      setState(() => widget.items.add(t.length > 500 ? t.substring(0, 500) : t));
      widget.alCambiar();
    }
    _ctrl.clear();
  }

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(
          child: TextField(
            controller: _ctrl,
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _agregar(),
            decoration: InputDecoration(hintText: widget.etiqueta),
          ),
        ),
        const SizedBox(width: 8),
        IconButton.filled(
          tooltip: 'Agregar',
          onPressed: _agregar,
          icon: const Icon(Icons.add),
        ),
      ]),
      if (widget.items.isNotEmpty) ...[
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 6, children: [
          for (var i = 0; i < widget.items.length; i++)
            InputChip(
              label: Text(widget.items[i], style: const TextStyle(fontSize: 12.5)),
              onDeleted: () {
                setState(() => widget.items.removeAt(i));
                widget.alCambiar();
              },
            ),
        ]),
      ],
    ]);
  }
}
