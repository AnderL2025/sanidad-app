import '../config/sanidad_config.dart';
import '../utils/planta.dart';
import '../theme/app_theme.dart';
import '../widgets/dialogo_eliminar.dart';
import 'package:material_ui/material_ui.dart';
import '../utils/fecha.dart';
import '../models/severidad.dart';
import '../services/cambios.dart';
import '../models/lote.dart';
import '../models/planta.dart';
import '../models/enfermedad.dart';
import '../models/tipo_afectacion.dart';
import '../services/sanidad_service.dart';
import '../services/api_client.dart';
import '../widgets/estado_async.dart';
import '../widgets/seccion_fotos.dart';
import '../services/fotos_evidencia.dart';

class RegistrarAfectacionScreen extends StatefulWidget {
  final Lote lote;
  final Planta planta;
  final TipoAfectacion tipoInicial;
  final int? tareaId; // tarea de inspección del ERP; null = hallazgo fuera de una tarea
  final int? fotosMinimasLabor; // fotos_minimas del tipo de la labor (v13); sin labor, la detección pide 1
  const RegistrarAfectacionScreen({super.key, required this.lote, required this.planta, this.tipoInicial = TipoAfectacion.enfermedad, this.tareaId, this.fotosMinimasLabor});

  @override
  State<RegistrarAfectacionScreen> createState() => _RegistrarAfectacionScreenState();
}

class _RegistrarAfectacionScreenState extends State<RegistrarAfectacionScreen> {
  final _formKey = GlobalKey<FormState>();
  final _service = SanidadService();
  final _observacionCtrl = TextEditingController();
  final _fotos = FotosFormulario();
  final _localId = SanidadService.nuevoUuid(); // uuid del evento: sus fotos esperan con este valor

  late TipoAfectacion _tipo = widget.tipoInicial;

  int get _fotosMinimas => fotosMinimasDelEvento(esDeteccion: true, fotosMinimasDeLaLabor: widget.fotosMinimasLabor);
  late Future<List<Enfermedad>> _futureCatalogo;
  Enfermedad? _enfermedadSeleccionada;
  Severidad? _severidad;
  DateTime _fechaDeteccion = hoyEcuador();
  bool _enviando = false;
  String? _errorEnvio;

  @override
  void initState() {
    super.initState();
    _futureCatalogo = _service.obtenerCatalogo(_tipo);
  }

  String get _una => _tipo == TipoAfectacion.plaga ? 'una plaga' : 'una enfermedad';

  void _cambiarTipo(TipoAfectacion nuevo) {
    if (nuevo == _tipo || _enviando) return;
    setState(() {
      _tipo = nuevo;
      _enfermedadSeleccionada = null; // la ficha elegida era del otro catálogo
      _errorEnvio = null;
      _futureCatalogo = _service.obtenerCatalogo(nuevo);
    });
  }

  @override
  void dispose() {
    _observacionCtrl.dispose();
    _fotos.dispose();
    super.dispose();
  }

  Future<void> _seleccionarFecha() async {
    final hoy = hoyEcuador();
    final resultado = await showDatePicker(
      context: context,
      initialDate: _fechaDeteccion.isAfter(hoy) ? hoy : _fechaDeteccion,
      firstDate: hoy.subtract(const Duration(days: SanidadConfig.diasAtrasMaximo)),
      lastDate: hoy, // El backend rechaza fechas futuras.
    );
    if (resultado != null) setState(() => _fechaDeteccion = resultado);
  }

  String get _fechaFormateada {
    return '${_fechaDeteccion.year.toString().padLeft(4, '0')}-'
        '${_fechaDeteccion.month.toString().padLeft(2, '0')}-'
        '${_fechaDeteccion.day.toString().padLeft(2, '0')}';
  }

  Future<void> _guardar() async {
    if (_enviando) return; // evita registros duplicados por doble toque
    if (_enfermedadSeleccionada == null) {
      setState(() => _errorEnvio = 'Selecciona $_una del catálogo.');
      return;
    }
    if (_severidad == null) {
      setState(() => _errorEnvio = 'Indica la severidad observada.');
      return;
    }
    if (!_formKey.currentState!.validate()) return;

    final nombre = _enfermedadSeleccionada!.nombreComun;
    final planta = etiquetaPlantaCorta(widget.planta.codigoPlanta);
    // La confirmación de siempre; si faltan fotos, lo dice ahí mismo (sin un toque más).
    final n = _fotos.fotos.length;
    // DEF-13: dentro de una labor la foto mínima es obligatoria; fuera de labor solo se avisa.
    final bloqueo = bloqueoPorFotos(tiene: n, minimo: _fotosMinimas, conLabor: widget.tareaId != null);
    if (bloqueo != null) {
      setState(() => _errorEnvio = bloqueo);
      return;
    }
    final aviso = avisoFaltanFotos(tiene: n, minimo: _fotosMinimas);
    final seguro = await confirmarAccion(
      context,
      titulo: '¿Guardar registro?',
      mensaje: '$nombre · $planta · ${_severidad!.etiqueta}${n == 0 ? '' : ' · $n ${n == 1 ? 'foto' : 'fotos'}'}${aviso == null ? '' : '\n\n$aviso'}',
      icono: Icons.save_outlined,
    );
    if (!seguro || !mounted) return;
    setState(() {
      _enviando = true;
      _errorEnvio = null;
    });

    try {
      // Las fotos quedan en la cola del teléfono ANTES de enviar el evento: si se corta, no se pierden.
      await _fotos.encolar(eventoLocalId: _localId, tareaId: widget.tareaId, descripcion: 'Detección · $nombre · $planta');
      final resultado = await _service.registrarAfectacion(
        loteId: widget.lote.id,
        plantaId: widget.planta.id,
        catalogoId: _enfermedadSeleccionada!.catalogoId,
        enfermedadId: _enfermedadSeleccionada!.id,
        severidad: _severidad!,
        fechaDeteccion: instanteParaServidor(_fechaDeteccion),
        observacion: _observacionCtrl.text.trim(),
        enfermedadNombre: _enfermedadSeleccionada!.nombreComun,
        codigoLote: widget.lote.codigoLote,
        codigoPlanta: widget.planta.codigoPlanta,
        tipo: _tipo,
        tareaId: widget.tareaId,
        localId: _localId,
      );
      avisarCambioDeDatos();
      if (!mounted) return;
      _mostrarExito(guardadoLocal: resultado == ResultadoRegistro.guardadoLocal);
    } catch (e) {
      await _fotos.devolver(); // el evento no se guardó: las fotos siguen en el formulario
      if (mounted) setState(() => _errorEnvio = textoError(e));
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  /// Tras guardar: dentro de una labor se vuelve a ella; si no, al inicio.
  void _volver() {
    final nav = Navigator.of(context);
    if (widget.tareaId != null) {
      nav.pop();
    } else {
      nav.popUntil((route) => route.isFirst);
    }
  }

  Future<void> _mostrarExito({bool guardadoLocal = false}) async {
    if (guardadoLocal) {
      await avisarGuardadoSinConexion(context);
      if (mounted) _volver();
      return;
    }
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.check_circle, color: AppColors.primaryLight, size: 40),
        title: const Text('Registro guardado', textAlign: TextAlign.center),
        content: Text(
          '${_enfermedadSeleccionada!.nombreComun} · ${etiquetaPlantaCorta(widget.planta.codigoPlanta)}'
          '${_fotos.fotos.isEmpty ? '' : '\n${_fotos.fotos.length == 1 ? 'La foto se sube' : 'Las fotos se suben'} en segundo plano.'}',
          textAlign: TextAlign.center,
        ),
        actions: [
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(widget.tareaId != null ? 'Volver a la labor' : 'Volver al inicio'),
            ),
          ),
        ],
      ),
    );
    if (mounted) _volver();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Registrar afectación')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _resumenSeleccion(),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: SegmentedButton<TipoAfectacion>(
                  showSelectedIcon: false,
                  segments: [
                    for (final t in TipoAfectacion.values) ButtonSegment(value: t, icon: Icon(t.icono, size: 18), label: Text(t.titulo)),
                  ],
                  selected: {_tipo},
                  onSelectionChanged: (v) => _cambiarTipo(v.first),
                ),
              ),
              const SizedBox(height: 20),

              Text('${_tipo.titulo} *', style: Theme.of(context).textTheme.labelLarge),
              const SizedBox(height: 6),
              FutureBuilder<List<Enfermedad>>(
                future: _futureCatalogo,
                builder: (context, snapshot) => EstadoAsync<List<Enfermedad>>(
                  snapshot: snapshot,
                  builder: (catalogo) => DropdownButtonFormField<Enfermedad>(
                    key: ValueKey(_tipo), // al cambiar de tipo se reconstruye con su propio catálogo
                    initialValue: _enfermedadSeleccionada,
                    isExpanded: true,
                    decoration: InputDecoration(prefixIcon: Icon(_tipo.icono)),
                    hint: const Text('Selecciona del catálogo validado'),
                    items: catalogo
                        .map((e) => DropdownMenuItem(
                              value: e,
                              child: Text(e.nivelImportancia.isEmpty ? e.nombreComun : '${e.nombreComun} · ${e.nivelImportancia}', overflow: TextOverflow.ellipsis),
                            ))
                        .toList(),
                    onChanged: (v) => setState(() {
                      _enfermedadSeleccionada = v;
                      _errorEnvio = null;
                    }),
                  ),
                ),
              ),
              if (_enfermedadSeleccionada != null) ...[
                const SizedBox(height: 6),
                Text(
                  _enfermedadSeleccionada!.nombreCientifico,
                  style: TextStyle(fontStyle: FontStyle.italic, fontSize: 12, color: AppColors.textMuted),
                ),
              ],

              const SizedBox(height: 20),
              Text('Severidad *', style: Theme.of(context).textTheme.labelLarge),
              const SizedBox(height: 6),
              SizedBox(
                width: double.infinity,
                child: SegmentedButton<Severidad>(
                  showSelectedIcon: false,
                  emptySelectionAllowed: true,
                  segments: [for (final v in Severidad.values) ButtonSegment(value: v, label: Text(v.etiqueta))],
                  selected: _severidad == null ? <Severidad>{} : {_severidad!},
                  onSelectionChanged: (v) => setState(() {
                    _severidad = v.isEmpty ? null : v.first;
                    _errorEnvio = null;
                  }),
                ),
              ),

              const SizedBox(height: 20),
              Text('Fecha de detección *', style: Theme.of(context).textTheme.labelLarge),
              const SizedBox(height: 6),
              InkWell(
                onTap: _seleccionarFecha,
                borderRadius: BorderRadius.circular(12),
                child: InputDecorator(
                  decoration: const InputDecoration(prefixIcon: Icon(Icons.calendar_today_outlined)),
                  child: Text(_fechaFormateada),
                ),
              ),

              const SizedBox(height: 20),
              Text('Observación *', style: Theme.of(context).textTheme.labelLarge),
              const SizedBox(height: 6),
              TextFormField(
                controller: _observacionCtrl,
                maxLines: 4,
                maxLength: 1000,
                decoration: const InputDecoration(
                  hintText: 'Describe lo observado: síntomas, extensión, partes afectadas...',
                  alignLabelWithHint: true,
                ),
                validator: (v) {
                  if (v == null || v.trim().length < 3) {
                    return 'Describe la observación (mínimo 3 caracteres)';
                  }
                  return null;
                },
              ),

              SeccionFotos(
                control: _fotos,
                minimo: _fotosMinimas,
                habilitado: !_enviando,
                onError: (m) => setState(() => _errorEnvio = m),
              ),

              if (_errorEnvio != null) ...[
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.dangerSoft,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(_errorEnvio!, style: const TextStyle(color: AppColors.danger)),
                  ),
                ),
              ],

              const SizedBox(height: 28),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: _enviando ? null : _guardar,
                  icon: _enviando
                      ? const SizedBox(
                          width: 18, height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.save_outlined),
                  label: Text(_enviando ? 'Guardando...' : 'Guardar Registro'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _resumenSeleccion() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.primarySoft,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          const Icon(Icons.check_circle, size: 16, color: AppColors.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '${widget.tareaId != null ? 'Labor de inspección' : 'Paso 3 de 3'} · ${widget.lote.nombreLote} (${widget.lote.codigoLote}) · '
              '${etiquetaPlanta(widget.planta.codigoPlanta)}',
              style: const TextStyle(fontSize: 12, color: AppColors.primary, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}