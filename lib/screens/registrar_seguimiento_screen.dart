import '../utils/planta.dart';
import '../utils/validar_eventos.dart';
import 'package:material_ui/material_ui.dart';
import '../models/afectacion_enfermedad.dart';
import '../models/severidad.dart';
import '../models/tarea.dart';
import '../services/api_client.dart';
import '../services/cambios.dart';
import '../services/sanidad_service.dart';
import '../theme/app_theme.dart';
import '../utils/fecha.dart';
import '../utils/severidad_hoy.dart';
import '../widgets/campo_fecha.dart';
import '../widgets/dialogo_eliminar.dart';
import '../widgets/seccion_fotos.dart';
import '../services/fotos_evidencia.dart';

/// Reinspección de una afectación: un SEGUIMIENTO con su resultado y, si cambió, la nueva severidad.
/// CONTROLADA y DESCARTADA la cierran; DESCARTADA es una falsa alarma y no necesita tratamiento previo.
class RegistrarSeguimientoScreen extends StatefulWidget {
  final AfectacionEnfermedad afectacion;
  final TareaSanidad tarea;
  const RegistrarSeguimientoScreen({super.key, required this.afectacion, required this.tarea});

  @override
  State<RegistrarSeguimientoScreen> createState() => _RegistrarSeguimientoScreenState();
}

class _RegistrarSeguimientoScreenState extends State<RegistrarSeguimientoScreen> {
  final _service = SanidadService();
  final _idCliente = SanidadService.nuevoUuid(); // reintentar este mismo envío no lo duplica
  final _observacionCtrl = TextEditingController();
  final _fotos = FotosFormulario(); // sus fotos esperan en la cola con el uuid del evento (_idCliente)

  ResultadoSeguimiento? _resultado;
  Severidad? _severidad;
  DateTime _fecha = hoyEcuador();
  bool _enviando = false;
  String? _error;

  AfectacionEnfermedad get _a => widget.afectacion;
  int get _fotosMinimas => fotosMinimasDelEvento(esDeteccion: false, fotosMinimasDeLaLabor: widget.tarea.fotosMinimas);

  @override
  void dispose() {
    _observacionCtrl.dispose();
    _fotos.dispose();
    super.dispose();
  }

  Future<void> _guardar() async {
    if (_enviando) return;
    final r = _resultado;
    if (r == null) {
      setState(() => _error = 'Indica el resultado de la reinspección.');
      return;
    }
    // DEF-23: la pantalla solo ofrece «falsa alarma» si no hay tratamiento; se valida también al guardar.
    if (bloqueoSeguimiento(_a, r) case final motivo?) {
      setState(() => _error = motivo);
      return;
    }
    // DEF-13: la reinspección es de una labor: sin la foto mínima no se guarda.
    final bloqueo = bloqueoPorFotos(tiene: _fotos.fotos.length, minimo: _fotosMinimas, conLabor: true);
    if (bloqueo != null) {
      setState(() => _error = bloqueo);
      return;
    }
    if (r.cierra) {
      final seguro = await confirmarAccion(
        context,
        titulo: '¿Cerrar afectación?',
        mensaje: '${_a.enfermedad ?? _a.tipo.titulo} · ${etiquetaPlantaCorta(_a.codigoPlanta)} · ${r.etiqueta}',
        confirmar: 'Cerrar',
        icono: Icons.task_alt,
      );
      if (!seguro || !mounted) return;
    }
    setState(() {
      _enviando = true;
      _error = null;
    });
    final fecha = instanteParaServidor(_fecha);
    final observacion = _observacionCtrl.text.trim();
    Future<void> guardarEnCola() async {
      await _service.encolarSeguimiento(afectacion: _a, tareaId: widget.tarea.id, resultado: r, severidad: _severidad, fecha: fecha, observacion: observacion, idCliente: _idCliente);
      avisarCambioDeDatos();
      if (!mounted) return;
      await avisarGuardadoSinConexion(context);
      if (mounted) Navigator.pop(context, true);
    }

    try {
      await _fotos.encolar(eventoLocalId: _idCliente, tareaId: widget.tarea.id, descripcion: 'Reinspección · ${_a.enfermedad ?? _a.tipo.titulo} · ${etiquetaPlantaCorta(_a.codigoPlanta)}');
      if (_a.idLocal != null || sanidadSinConexion.value) {
        await guardarEnCola(); // la detección aún no llegó o ya se sabe que no hay conexión
        return;
      }
      final eventoId = await _service.registrarSeguimiento(afectacionId: _a.registroId, tareaId: widget.tarea.id, resultado: r, severidad: _severidad, fecha: fecha, observacion: observacion, idCliente: _idCliente);
      await FotosEvidencia.instance.eventoGuardado(_idCliente, eventoId); // las fotos suben en segundo plano
      avisarCambioDeDatos();
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (ApiClient.esReintentable(e)) {
        await guardarEnCola();
      } else {
        await _fotos.devolver();
        if (mounted) setState(() => _error = textoError(e));
      }
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  Widget _titulo(String t) => Padding(
        padding: const EdgeInsets.only(top: 18, bottom: 6),
        child: Text(t, style: Theme.of(context).textTheme.labelLarge),
      );

  @override
  Widget build(BuildContext context) {
    // Acabado: junto a «Detectada el …» va la severidad de ese día; si hoy es otra, se dice debajo.
    final s = severidadDeRegistro(inicial: _a.severidadInicial, actual: _a.severidad, eventos: _a.eventos, estado: _a.estado);
    final alDetectar = s.alDetectar;
    return Scaffold(
      appBar: AppBar(title: const Text('Reinspección')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: AppColors.primarySoft, borderRadius: BorderRadius.circular(12)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_a.enfermedad ?? _a.tipo.titulo, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.primary)),
              Text(
                '${etiquetaPlanta(_a.codigoPlanta)} · Detectada el ${fechaCorta(_a.fechaDeteccion)}'
                '${alDetectar == null ? '' : ' · Severidad ${alDetectar.etiqueta.toLowerCase()}'}',
                style: const TextStyle(fontSize: 12.5, color: AppColors.primary),
              ),
              if (s.notaHoy != null) Text(s.notaHoy!, style: const TextStyle(fontSize: 11.5, color: AppColors.primary)),
            ]),
          ),
          _titulo('Resultado *'),
          // DEF-23: sin tratamiento, la única reinspección posible es cerrarla como falsa alarma.
          if (_a.porTratar)
            const Padding(
              padding: EdgeInsets.only(bottom: 6),
              child: Text(
                'Esta afectación todavía no tiene tratamiento: aquí solo puedes cerrarla como falsa alarma. '
                'Si sigue, regístrale el tratamiento en su labor de tratamiento.',
                style: TextStyle(fontSize: 12.5, color: AppColors.textMuted, height: 1.35),
              ),
            ),
          Wrap(spacing: 8, runSpacing: 4, children: [
            for (final r in ResultadoSeguimiento.values.where((r) => !_a.porTratar || r == ResultadoSeguimiento.descartada))
              ChoiceChip(
                label: Text(r.etiqueta),
                selected: _resultado == r,
                onSelected: _enviando
                    ? null
                    : (s) => setState(() {
                          _resultado = s ? r : null;
                          _error = null;
                        }),
              ),
          ]),
          _titulo('Nueva severidad (solo si cambió)'),
          SegmentedButton<Severidad>(
            showSelectedIcon: false,
            emptySelectionAllowed: true,
            segments: [for (final v in Severidad.values) ButtonSegment(value: v, label: Text(v.etiqueta))],
            selected: _severidad == null ? <Severidad>{} : {_severidad!},
            onSelectionChanged: _enviando ? null : (v) => setState(() => _severidad = v.isEmpty ? null : v.first),
          ),
          _titulo('Fecha de la reinspección *'),
          CampoFecha(
            valor: _fecha,
            desde: parseFecha(_a.fechaUltimoEvento ?? _a.fechaDeteccion),
            habilitado: !_enviando,
            onCambio: (f) => setState(() => _fecha = f),
          ),
          _titulo('Observación'),
          TextFormField(
            controller: _observacionCtrl,
            enabled: !_enviando,
            maxLines: 3,
            maxLength: 1000,
            decoration: const InputDecoration(hintText: 'Qué se observó en esta visita...', alignLabelWithHint: true),
          ),
          SeccionFotos(control: _fotos, minimo: _fotosMinimas, habilitado: !_enviando, onError: (m) => setState(() => _error = m)),
          if (_error != null)
            Container(
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: AppColors.dangerSoft, borderRadius: BorderRadius.circular(10)),
              child: Semantics(liveRegion: true, child: Text(_error!, style: const TextStyle(color: AppColors.danger))),
            ),
          const SizedBox(height: 20),
          ElevatedButton.icon(
            onPressed: _enviando ? null : _guardar,
            icon: const Icon(Icons.save_outlined),
            label: Text(_enviando ? 'Guardando...' : 'Guardar reinspección'),
          ),
        ]),
      ),
    );
  }
}
