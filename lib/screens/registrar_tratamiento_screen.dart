import '../utils/planta.dart';
import 'package:material_ui/material_ui.dart';
import '../models/afectacion_enfermedad.dart';
import '../models/insumo.dart';
import '../models/tarea.dart';
import '../services/api_client.dart';
import '../services/cambios.dart';
import '../services/erp_service.dart';
import '../services/sanidad_service.dart';
import '../theme/app_theme.dart';
import '../utils/fecha.dart';
import '../utils/validaciones.dart';
import '../utils/validar_eventos.dart';
import '../widgets/campo_fecha.dart';
import '../widgets/dialogo_eliminar.dart';
import '../widgets/error_reintentar.dart';
import '../widgets/seccion_fotos.dart';
import '../services/fotos_evidencia.dart';

const _unidadesDosis = ['g/L', 'mL/L', 'g/planta', 'mL/planta', 'kg/ha', 'L/ha'];

class _Datos {
  _Datos(this.afectaciones, this.insumos);
  final List<AfectacionEnfermedad> afectaciones;
  final List<Insumo> insumos;
}

/// Tarea «Tratamiento Fitosanitario»: registra el TRATAMIENTO, el gasto de stock y la finaliza.
/// Sin conexión, lo que falte queda en la cola y se envía en orden al volver la red.
class RegistrarTratamientoScreen extends StatefulWidget {
  final TareaSanidad tarea;
  const RegistrarTratamientoScreen({super.key, required this.tarea});

  @override
  State<RegistrarTratamientoScreen> createState() => _RegistrarTratamientoScreenState();
}

class _RegistrarTratamientoScreenState extends State<RegistrarTratamientoScreen> {
  final _formKey = GlobalKey<FormState>();
  final _sanidad = SanidadService();
  final _erp = ErpService();
  final _dosisCtrl = TextEditingController();
  final _gastoCtrl = TextEditingController();
  final _observacionCtrl = TextEditingController();
  late final _flujo = FlujoTratamiento(sanidad: _sanidad, erp: _erp);
  final _fotos = FotosFormulario(); // esperan en la cola con el uuid del TRATAMIENTO (_flujo.idCliente)
  late Future<_Datos> _future = _cargar();

  AfectacionEnfermedad? _afectacion;
  Insumo? _insumo;
  String _unidad = _unidadesDosis.first;
  DateTime _fecha = hoyEcuador();
  bool _enviando = false;
  String? _error;

  @override
  void dispose() {
    _dosisCtrl.dispose();
    _gastoCtrl.dispose();
    _observacionCtrl.dispose();
    _fotos.dispose();
    super.dispose();
  }

  TareaSanidad get _t => widget.tarea;
  int get _fotosMinimas => fotosMinimasDelEvento(esDeteccion: false, fotosMinimasDeLaLabor: _t.fotosMinimas);
  // Si el tratamiento ya se había enviado antes, sus fotos no se pueden agregar desde aquí.
  bool get _pideFotos => !_flujo.tratamientoListo;

  Future<_Datos> _cargar() async {
    final r = await Future.wait([_sanidad.afectacionesDelLote(_t.loteId), _erp.insumos()]);
    final delLote = r[0] as List<AfectacionEnfermedad>;
    final insumos = r[1] as List<Insumo>;
    final lista = afectacionesDeTarea(_t, delLote);

    _afectacion = lista.length == 1 ? lista.first : null;
    final planificado = _t.insumos.isEmpty ? null : _t.insumos.first;
    _insumo = planificado == null ? null : insumos.where((i) => i.id == planificado.insumoId).firstOrNull;

    // Si el tratamiento ya se envió (se cerró la pantalla antes de terminar) se continúa con él, sin duplicarlo.
    for (final a in lista) {
      final previo = a.eventoDeTarea(_t.id, tipo: 'TRATAMIENTO');
      if (previo == null) continue;
      _flujo.tratamientoListo = true;
      _afectacion = a;
      _insumo = insumos.where((i) => i.id == previo.insumoId).firstOrNull ?? _insumo;
      if (previo.dosis != null) _dosisCtrl.text = formatoNumero(previo.dosis!);
      if (previo.dosisUnidad != null) _unidad = previo.dosisUnidad!;
    }
    return _Datos(lista, insumos);
  }

  void _reintentarCarga() => setState(() {
    _future = _cargar();
  });

  Future<void> _guardar() async {
    if (_enviando) return;
    final a = _afectacion;
    final i = _insumo;
    if (a == null || i == null) {
      setState(() => _error = a == null ? 'Elige la afectación que tratas.' : 'Elige el insumo aplicado.');
      return;
    }
    // Se valida también al guardar, no solo con los botones que se muestran.
    if (bloqueoTratamiento(_t, a) case final motivo?) {
      setState(() => _error = motivo);
      return;
    }
    if (!_formKey.currentState!.validate()) return;
    final gasto = leerDecimal(_gastoCtrl.text)!;
    // DEF-13: el tratamiento siempre es de una labor: sin la foto mínima no se registra.
    final bloqueo = _pideFotos ? bloqueoPorFotos(tiene: _fotos.fotos.length, minimo: _fotosMinimas, conLabor: true) : null;
    if (bloqueo != null) {
      setState(() => _error = bloqueo);
      return;
    }
    if (!mounted) return;
    final seguro = await confirmarAccion(
      context,
      titulo: '¿Registrar tratamiento?',
      mensaje: '${etiquetaPlantaCorta(a.codigoPlanta)} · ${i.nombre} · ${_dosisCtrl.text.trim()} $_unidad\n'
          'Gasto: ${formatoNumero(gasto)} ${i.unidad}',
      confirmar: 'Registrar',
      icono: Icons.science_outlined,
    );
    if (!seguro || !mounted) return;

    setState(() {
      _enviando = true;
      _error = null;
    });
    Future<void> guardarEnCola() => _flujo.encolarRestante(
          afectacion: a,
          tareaId: _t.id,
          insumoId: i.id,
          nombreInsumo: i.nombre,
          dosis: leerDecimal(_dosisCtrl.text)!,
          dosisUnidad: _unidad,
          cantidadUsada: gasto,
          fecha: instanteParaServidor(_fecha),
          observacion: _observacionCtrl.text.trim(),
        );
    Future<void> avisarGuardado() async {
      avisarCambioDeDatos();
      await avisarGuardadoSinConexion(context);
      if (mounted) Navigator.pop(context, true);
    }

    try {
      if (_pideFotos) {
        await _fotos.encolar(eventoLocalId: _flujo.idCliente, tareaId: _t.id, descripcion: 'Tratamiento · ${a.enfermedad ?? a.tipo.titulo} · ${etiquetaPlantaCorta(a.codigoPlanta)}');
      }
      if (a.idLocal != null || sanidadSinConexion.value) {
        // La detección aún no llegó al servidor, o ya se sabe que no hay conexión: va a la cola.
        await guardarEnCola();
        if (mounted) await avisarGuardado();
        return;
      }
      await _flujo.ejecutar(
        afectacionId: a.registroId,
        tareaId: _t.id,
        insumoId: i.id,
        dosis: leerDecimal(_dosisCtrl.text)!,
        dosisUnidad: _unidad,
        cantidadUsada: gasto,
        fecha: instanteParaServidor(_fecha),
        observacion: _observacionCtrl.text.trim(),
      );
      avisarCambioDeDatos();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Tratamiento registrado y labor finalizada.')));
      Navigator.pop(context, true);
    } catch (e) {
      if (ApiClient.esReintentable(e)) {
        await guardarEnCola();
        if (mounted) await avisarGuardado();
        return;
      }
      if (e is FinalizarEsperaFotos) {
        // DEF-18: tratamiento y gasto ya están; la foto no terminó de subir y el ERP no deja cerrar sin ella.
        // Solo «finalizar» queda en la cola y se reintenta cuando suba la foto. No es un fallo de la labor.
        await guardarEnCola();
        avisarCambioDeDatos();
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Tratamiento registrado. ${e.message}'), duration: const Duration(seconds: 6)));
        Navigator.pop(context, true);
        return;
      }
      if (!_flujo.tratamientoListo) await _fotos.devolver(); // el tratamiento no se guardó
      avisarCambioDeDatos();
      if (!mounted) return;
      final falta = !_flujo.tratamientoListo
          ? ''
          : _flujo.gastoListo
              ? ' El tratamiento y el gasto ya quedaron registrados; falta finalizar la labor.'
              : ' El tratamiento ya quedó registrado; falta el gasto de insumo y finalizar la labor.';
      setState(() => _error = '${textoErrorEnvioLabor(e)}$falta');
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Registrar tratamiento')),
      body: FutureBuilder<_Datos>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
          if (snap.hasError) return ErrorReintentar(error: snap.error, mensaje: textoErrorLabores(snap.error), onReintentar: _reintentarCarga);
          final d = snap.data!;
          if (d.afectaciones.isEmpty) return _aviso('Esta labor no tiene afectaciones activas. Avisa al docente para que la revise.');
          if (d.insumos.isEmpty) return _aviso('No hay insumos disponibles. Avisa al docente.');
          return _formulario(d);
        },
      ),
    );
  }

  Widget _aviso(String texto) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(texto, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.textMuted)),
        ),
      );

  Widget _titulo(String t) => Padding(
        padding: const EdgeInsets.only(top: 18, bottom: 6),
        child: Text(t, style: Theme.of(context).textTheme.labelLarge),
      );

  String? _planificado() {
    final p = _t.insumos.where((x) => x.insumoId == _insumo?.id).firstOrNull;
    if (p?.cantidad == null) return null;
    return 'Planificado: ${formatoNumero(p!.cantidad!)} ${_insumo?.unidad ?? ''}';
  }

  Widget _formulario(_Datos d) {
    final bloqueado = _flujo.tratamientoListo || _enviando; // lo ya enviado no se puede cambiar aquí
    final unidades = {..._unidadesDosis, _unidad}.toList();
    final i = _insumo;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Form(
        key: _formKey,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (_flujo.tratamientoListo)
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: AppColors.primarySoft, borderRadius: BorderRadius.circular(10)),
              child: const Text(
                'El tratamiento ya está registrado. Completa el gasto de insumo para finalizar la labor.',
                style: TextStyle(color: AppColors.primary, fontSize: 13),
              ),
            ),
          _titulo('Afectación tratada *'),
          DropdownButtonFormField<AfectacionEnfermedad>(
            initialValue: _afectacion,
            isExpanded: true,
            hint: const Text('Elige la afectación'),
            items: [
              for (final a in d.afectaciones)
                DropdownMenuItem(
                  value: a,
                  child: Text('${etiquetaPlantaCorta(a.codigoPlanta)} · ${a.enfermedad ?? a.tipo.titulo}', overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: bloqueado ? null : (v) => setState(() => _afectacion = v),
          ),
          _titulo('Insumo aplicado *'),
          DropdownButtonFormField<Insumo>(
            initialValue: _insumo,
            isExpanded: true,
            hint: const Text('Elige el insumo'),
            items: [
              for (final x in d.insumos)
                DropdownMenuItem(value: x, child: Text('${x.nombre} (${x.unidad})', overflow: TextOverflow.ellipsis)),
            ],
            onChanged: bloqueado ? null : (v) => setState(() => _insumo = v),
          ),
          if (i?.stock != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('Stock disponible: ${formatoNumero(i!.stock!)} ${i.unidad}', style: const TextStyle(fontSize: 12, color: AppColors.textMuted)),
            ),
          _titulo('Dosis aplicada *'),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: TextFormField(
                controller: _dosisCtrl,
                enabled: !bloqueado,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(hintText: 'Ej.: 2,5'),
                validator: (v) => validarCantidad(v),
              ),
            ),
            const SizedBox(width: 10),
            SizedBox(
              width: 132,
              child: DropdownButtonFormField<String>(
                initialValue: _unidad,
                isExpanded: true,
                items: [for (final u in unidades) DropdownMenuItem(value: u, child: Text(u))],
                onChanged: bloqueado ? null : (v) => setState(() => _unidad = v ?? _unidad),
              ),
            ),
          ]),
          _titulo('Cantidad total gastada${i == null || i.unidad.isEmpty ? '' : ' (${i.unidad})'} *'),
          TextFormField(
            controller: _gastoCtrl,
            enabled: !_enviando,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(hintText: 'Ej.: 0,2', helperText: _planificado() ?? 'Es lo que se descuenta del stock'),
            validator: (v) {
              final e = validarCantidad(v, decimales: 3);
              if (e != null) return e;
              final s = i?.stock;
              return s != null && leerDecimal(v)! > s ? 'Supera el stock disponible' : null;
            },
          ),
          _titulo('Fecha de aplicación *'),
          CampoFecha(
            valor: _fecha,
            desde: _afectacion == null ? null : parseFecha(_afectacion!.fechaDeteccion),
            habilitado: !bloqueado,
            onCambio: (f) => setState(() => _fecha = f),
          ),
          _titulo('Observación'),
          TextFormField(
            controller: _observacionCtrl,
            enabled: !bloqueado,
            maxLines: 3,
            maxLength: 1000,
            decoration: const InputDecoration(hintText: 'Condiciones de la aplicación, partes tratadas...', alignLabelWithHint: true),
          ),
          if (_pideFotos) SeccionFotos(control: _fotos, minimo: _fotosMinimas, habilitado: !bloqueado, onError: (m) => setState(() => _error = m)),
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
            label: Text(_enviando ? 'Guardando...' : (_flujo.tratamientoListo ? 'Registrar gasto y finalizar' : 'Registrar y finalizar labor')),
          ),
        ]),
      ),
    );
  }
}
