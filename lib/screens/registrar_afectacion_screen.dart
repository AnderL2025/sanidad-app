import '../theme/app_theme.dart';
import '../widgets/dialogo_eliminar.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import '../utils/seguimiento.dart';
import '../services/cambios.dart';
import 'package:http/http.dart' as http;
import '../models/lote.dart';
import '../models/planta.dart';
import '../models/enfermedad.dart';
import '../models/tipo_afectacion.dart';
import '../services/sanidad_service.dart';
import '../services/api_client.dart';
import '../widgets/estado_async.dart';

/// "Hoy" en Ecuador (UTC-5), aunque el reloj del dispositivo o emulador esté en UTC.
DateTime _hoyEcuador() {
  final e = DateTime.now().toUtc().subtract(const Duration(hours: 5));
  return DateTime(e.year, e.month, e.day);
}

class RegistrarAfectacionScreen extends StatefulWidget {
  final Lote lote;
  final Planta planta;
  final TipoAfectacion tipoInicial;
  const RegistrarAfectacionScreen({super.key, required this.lote, required this.planta, this.tipoInicial = TipoAfectacion.enfermedad});

  @override
  State<RegistrarAfectacionScreen> createState() => _RegistrarAfectacionScreenState();
}

class _RegistrarAfectacionScreenState extends State<RegistrarAfectacionScreen> {
  final _formKey = GlobalKey<FormState>();
  final _service = SanidadService();
  final _observacionCtrl = TextEditingController();

  late TipoAfectacion _tipo = widget.tipoInicial;
  late Future<List<Enfermedad>> _futureCatalogo;
  Enfermedad? _enfermedadSeleccionada;
  DateTime _fechaDeteccion = _hoyEcuador();
  bool _enviando = false;
  String? _errorEnvio;

  @override
  void initState() {
    super.initState();
    _service.cargarReinspeccion();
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
    super.dispose();
  }

  Future<void> _seleccionarFecha() async {
    final hoy = _hoyEcuador();
    final resultado = await showDatePicker(
      context: context,
      initialDate: _fechaDeteccion.isAfter(hoy) ? hoy : _fechaDeteccion,
      firstDate: DateTime(hoy.year - 1),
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
    if (!_formKey.currentState!.validate()) return;

    setState(() {
      _enviando = true;
      _errorEnvio = null;
    });
    final nombre = _enfermedadSeleccionada!.nombreComun;
    final previas = await _service.fechasRegistradas(widget.planta.id, _enfermedadSeleccionada!.id, tipo: _tipo);
    if (!mounted) return;

    if (previas.contains(_fechaFormateada)) {
      setState(() => _enviando = false);
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          icon: const Icon(Icons.content_copy_outlined, color: AppColors.danger, size: 32),
          title: const Text('Registro duplicado', textAlign: TextAlign.center),
          content: Text(
            'Ya existe un registro de "$nombre" en la planta ${widget.planta.codigoPlanta} con esa fecha. '
            'Si fue otra detección, cambia la fecha; si es otra ${_tipo.singular}, elígela en la lista.',
          ),
          actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Entendido'))],
        ),
      );
      return;
    }

    final reciente = previas.any((f) => diasEntre(f, _fechaFormateada).abs() <= diasReinspeccion);
    final seguro = reciente
        ? await confirmarAccion(
            context,
            titulo: '¿Es una nueva detección?',
            mensaje: '"$nombre" ya se registró en la planta ${widget.planta.codigoPlanta} hace pocos días. '
                'Guárdalo solo si es una nueva detección de la ${_tipo.singular} (reaparición).',
            confirmar: 'Sí, es nueva',
            icono: Icons.event_repeat,
          )
        : await confirmarAccion(
            context,
            titulo: '¿Seguro que deseas guardar el registro?',
            mensaje: 'Se registrará "$nombre" en la planta ${widget.planta.codigoPlanta}.',
            icono: Icons.save_outlined,
          );
    if (!seguro || !mounted) {
      if (mounted) setState(() => _enviando = false);
      return;
    }

    try {
      final resultado = await _service.registrarAfectacion(
        loteId: widget.lote.id,
        plantaId: widget.planta.id,
        enfermedadId: _enfermedadSeleccionada!.id,
        fechaDeteccion: _fechaFormateada,
        observacion: _observacionCtrl.text.trim(),
        enfermedadNombre: _enfermedadSeleccionada!.nombreComun,
        codigoLote: widget.lote.codigoLote,
        codigoPlanta: widget.planta.codigoPlanta,
        tipo: _tipo,
      );
      avisarCambioDeDatos();
      if (!mounted) return;
      _mostrarExito(guardadoLocal: resultado == ResultadoRegistro.guardadoLocal);
    } on ApiException catch (e) {
      // El servidor respondió con un error: se muestra su mensaje real.
      if (mounted) setState(() => _errorEnvio = e.message);
    } on SocketException {
      if (mounted) setState(() => _errorEnvio = 'No se pudo conectar con el servidor.');
    } on http.ClientException {
      if (mounted) setState(() => _errorEnvio = 'No se pudo conectar con el servidor.');
    } catch (e) {
      if (mounted) setState(() => _errorEnvio = 'Ocurrió un error inesperado: $e');
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  void _mostrarExito({bool guardadoLocal = false}) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        icon: Icon(
          guardadoLocal ? Icons.cloud_off : Icons.check_circle,
          color: guardadoLocal ? AppColors.tertiary : AppColors.primaryLight,
          size: 48,
        ),
        title: Text(
          guardadoLocal ? 'Guardado en el dispositivo' : 'Afectación registrada',
          textAlign: TextAlign.center,
        ),
        content: Text(
          guardadoLocal
              ? 'No hay conexión con el servidor. El registro de '
                  '${_enfermedadSeleccionada!.nombreComun} (planta ${widget.planta.codigoPlanta}, '
                  'lote ${widget.lote.codigoLote}) quedó pendiente y se enviará automáticamente '
                  'cuando vuelva la conexión.'
              : '${_enfermedadSeleccionada!.nombreComun} registrada para la planta '
                  '${widget.planta.codigoPlanta} en el lote ${widget.lote.codigoLote}.',
          textAlign: TextAlign.center,
        ),
        actions: [
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: () {
                // Cierra el diálogo y vuelve hasta el Home (saca las 3 pantallas del flujo).
                Navigator.of(context).popUntil((route) => route.isFirst);
              },
              child: const Text('Volver al inicio'),
            ),
          ),
        ],
      ),
    );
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
                    value: _enfermedadSeleccionada,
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
              'Paso 3 de 3 · ${widget.lote.nombreLote} (${widget.lote.codigoLote}) · '
              'Planta ${widget.planta.codigoPlanta}',
              style: const TextStyle(fontSize: 12, color: AppColors.primary, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}