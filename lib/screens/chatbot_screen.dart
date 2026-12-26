import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import '../config/asistente.dart';
import '../models/lote.dart';
import '../models/mensaje_chat.dart';
import '../models/planta.dart';
import 'registrar_afectacion_screen.dart';
import '../services/api_client.dart';
import '../services/chatbot_service.dart';
import '../services/sanidad_service.dart';
import '../services/voz_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../theme/app_theme.dart';
import '../widgets/anona_mascota.dart';

/// Chat con Anona, la asistente fitosanitaria del backend de Sanidad. Requiere conexión (no se guarda ni se encola nada).
class ChatbotScreen extends StatefulWidget {
  const ChatbotScreen({super.key, this.servicio, this.cargarLotes, this.reconocedor, this.envioAutomatico, this.loteInicial, this.preguntaInicial});

  /// DEF-25: desde la ficha de una planta el chat se abre con su lote elegido y envía la pregunta sugerida tal cual.
  final Lote? loteInicial;
  final String? preguntaInicial;

  /// Para pruebas: servicio, carga de lotes y reconocedor de voz inyectables.
  final ChatbotService? servicio;
  final Future<List<Lote>> Function()? cargarLotes;
  final ReconocedorVoz? reconocedor;
  /// Para pruebas: fija el ajuste «enviar al terminar de hablar» (si es null, se lee de las preferencias).
  final bool? envioAutomatico;

  @override
  State<ChatbotScreen> createState() => _ChatbotScreenState();
}

class _ChatbotScreenState extends State<ChatbotScreen> with WidgetsBindingObserver {
  // ── Micrófono ── Una sola petición al servidor al terminar (los parciales solo se muestran en el campo).
  late final ReconocedorVoz _voz = widget.reconocedor ?? ReconocedorAndroid();
  bool _escuchandoVoz = false;
  bool _envioAutomatico = false; // ajuste: enviar al terminar de hablar (apagado por defecto)
  static const _prefExplicado = 'chat_voz_explicado';
  static const _prefAuto = 'chat_voz_envio_automatico';

  Future<void> _alternarMicrofono() async {
    if (_escuchandoVoz) return _pararVoz(detener: true);
    final mensajero = ScaffoldMessenger.of(context);
    final prefs = await SharedPreferences.getInstance();
    if (!(prefs.getBool(_prefExplicado) ?? false)) {
      if (!mounted) return;
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Dictar tu pregunta'),
          content: const Text(
            'Para escucharte, Anona usa el micrófono y el reconocedor de voz de tu teléfono. El audio no se guarda; solo se escribe el texto en la caja para que lo revises. Según el teléfono, puede necesitar Internet.',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Ahora no')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Continuar')),
          ],
        ),
      );
      if (ok != true) return;
      await prefs.setBool(_prefExplicado, true);
    }
    final listo = await _voz.inicializar();
    if (!mounted) return;
    if (!listo) {
      mensajero.showSnackBar(const SnackBar(content: Text('No pude usar el micrófono (sin permiso o sin reconocedor de voz en el teléfono). Puedes escribir tu pregunta.')));
      return;
    }
    final idioma = elegirIdioma(await _voz.idiomas());
    if (!mounted) return;
    setState(() => _escuchandoVoz = true);
    await _voz.escuchar(
      idioma: idioma,
      silencio: const Duration(seconds: 3),
      alTexto: (t, esFinal) {
        if (!mounted) return;
        setState(() {
          _texto.text = t;
          _texto.selection = TextSelection.collapsed(offset: t.length);
          if (esFinal) _escuchandoVoz = false;
        });
        if (esFinal && _envioAutomatico && t.trim().isNotEmpty) _enviar(t);
      },
    );
  }

  /// Deja de escuchar (al tocar otra vez, al salir de la pantalla o al pasar a segundo plano).
  Future<void> _pararVoz({bool detener = false}) async {
    if (!_escuchandoVoz && !_voz.escuchando) return;
    if (mounted) setState(() => _escuchandoVoz = false);
    await (detener ? _voz.detener() : _voz.cancelar());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _pararVoz();
  }

  Future<void> _cargarAjustesVoz() async {
    final prefs = await SharedPreferences.getInstance();
    if (mounted) setState(() => _envioAutomatico = widget.envioAutomatico ?? prefs.getBool(_prefAuto) ?? false);
  }

  Future<void> _cambiarEnvioAutomatico(bool v) async {
    setState(() => _envioAutomatico = v);
    await (await SharedPreferences.getInstance()).setBool(_prefAuto, v);
  }

  late final ChatbotService _servicio = widget.servicio ?? ChatbotService();
  final _texto = TextEditingController();
  final _scroll = ScrollController();
  final _mensajes = <MensajeChat>[];
  List<Lote> _lotes = const [];
  int? _loteId;
  bool _escribiendo = false;
  String? _error; // último error (sin conexión, servidor…)
  String? _pendiente; // mensaje que falló, para reintentar
  List<SugerenciaInicio> _inicio = SugerenciaInicio.fijas; // portada: calculadas con la BD o las fijas
  final _claveUltima = GlobalKey(); // última respuesta: al llegar se muestra su INICIO

  List<AvisoHoy> _avisos = const []; // «Resumen de hoy» (sin avisos, no se muestra la tarjeta)

  Future<void> _cargarSugerencias() async {
    final r = await Future.wait([_servicio.sugerencias(loteId: _loteId), _servicio.avisos(loteId: _loteId)]);
    if (mounted && _mensajes.isEmpty) {
      setState(() {
        _inicio = r[0] as List<SugerenciaInicio>;
        _avisos = r[1] as List<AvisoHoy>;
      });
    }
  }

  Widget _resumenDeHoy() => Card(
    key: const Key('resumen_hoy'),
    margin: const EdgeInsets.only(bottom: 12),
    color: AppColors.primarySoft,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Resumen de hoy', style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          for (final a in _avisos)
            InkWell(
              onTap: () => _enviar(a.pregunta),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(padding: EdgeInsets.only(top: 2, right: 6), child: Icon(Icons.notifications_active_outlined, size: 16, color: AppColors.primary)),
                    Expanded(child: Text(a.texto, maxLines: 2, overflow: TextOverflow.ellipsis)),
                    const Icon(Icons.chevron_right, size: 18),
                  ],
                ),
              ),
            ),
        ],
      ),
    ),
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final inicial = widget.loteInicial;
    if (inicial != null) {
      _lotes = [inicial];
      _loteId = inicial.id;
    }
    _cargarAjustesVoz();
    final pregunta = widget.preguntaInicial?.trim();
    if (pregunta != null && pregunta.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _enviar(pregunta);
      });
    } else {
      _cargarSugerencias();
    }
    (widget.cargarLotes ?? () => SanidadService().obtenerLotes())()
        .then((l) {
          // El lote con que se abrió sigue elegido aunque la lista descargada no lo traiga.
          if (mounted) setState(() => _lotes = [if (inicial != null && !l.any((x) => x.id == inicial.id)) inicial, ...l]);
        })
        .catchError((_) {
          // El selector de lote es opcional: sin lotes se pregunta sobre todo el cultivo.
        });
  }

  bool _precargada = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_precargada) {
      _precargada = true;
      AnonaImagenes.precargar(context); // por si no se precargó antes de abrir el chat
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    // Nunca queda el micrófono escuchando al salir de la pantalla.
    if (_escuchandoVoz || _voz.escuchando) _voz.cancelar();
    _relojLento?.cancel();
    _texto.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// Abre el formulario de detección que ya existe, con el lote y la planta precargados si se conocen.
  Future<void> _abrirRegistro(AccionRegistrar a) async {
    final mensajero = ScaffoldMessenger.of(context);
    try {
      final servicio = SanidadService();
      final lotes = _lotes.isNotEmpty ? _lotes : await servicio.obtenerLotes();
      final lote = lotes.firstWhere((l) => l.id == a.loteId);
      final plantas = await servicio.obtenerPlantasPorLote(a.loteId);
      if (!mounted) return;
      Planta? planta = plantas.where((p) => p.codigoPlanta == a.codigoPlanta).firstOrNull;
      planta ??= await showDialog<Planta>(
        context: context,
        builder: (c) => SimpleDialog(
          title: const Text('¿En qué planta?'),
          children: [for (final p in plantas) SimpleDialogOption(onPressed: () => Navigator.pop(c, p), child: Text(p.codigoPlanta))],
        ),
      );
      if (planta == null || !mounted) return;
      await Navigator.push(context, MaterialPageRoute(builder: (_) => RegistrarAfectacionScreen(lote: lote, planta: planta!)));
    } catch (_) {
      mensajero.showSnackBar(const SnackBar(content: Text('No pude abrir el formulario. Revisa la conexión e inténtalo otra vez.')));
    }
  }

  /// Turno de la petición en curso: si la persona reintenta, la respuesta vieja que llegue tarde se descarta.
  int _turno = 0;
  bool _lento = false; // pasaron 20 s sin respuesta: se ofrece reintentar
  Timer? _relojLento;
  static const esperaLenta = Duration(seconds: 20);

  /// Una petición con UN reintento automático si falla la red (Fase 6 del consolidado).
  Future<RespuestaChat> _preguntarConReintento(String m, List<MensajeChat> historial) async {
    try {
      return await _servicio.preguntar(m, historial: historial, loteId: _loteId);
    } on SinConexionChat {
      await Future<void>.delayed(const Duration(seconds: 1));
      return _servicio.preguntar(m, historial: historial, loteId: _loteId);
    }
  }

  Future<void> _enviar(String mensaje) async {
    final m = mensaje.trim();
    // Sin envíos duplicados: mientras hay una pregunta en curso no se manda otra (doble toque, Enter repetido).
    if (m.isEmpty || _escribiendo) return;
    final historial = List<MensajeChat>.from(_mensajes);
    setState(() {
      _mensajes.add(MensajeChat.usuario(m));
      _escribiendo = true;
      _error = null;
      _pendiente = null;
      _texto.clear();
    });
    _bajar();
    await _pedir(m, historial);
  }

  Future<void> _pedir(String m, List<MensajeChat> historial) async {
    final mio = ++_turno;
    _relojLento?.cancel();
    setState(() => _lento = false);
    _relojLento = Timer(esperaLenta, () {
      if (mounted && mio == _turno && _escribiendo) setState(() => _lento = true);
    });
    try {
      final r = await _preguntarConReintento(m, historial);
      if (!mounted || mio != _turno) return;
      setState(() => _mensajes.add(MensajeChat.asistente(r)));
      _mostrarInicioRespuesta();
      return;
    } catch (e) {
      if (!mounted || mio != _turno) return;
      setState(() {
        _mensajes.removeLast(); // no queda "enviado" algo que no llegó
        _pendiente = m;
        _error = e is SinConexionChat ? e.toString() : textoError(e);
      });
    } finally {
      if (mounted && mio == _turno) {
        _relojLento?.cancel();
        setState(() {
          _escribiendo = false;
          _lento = false;
        });
      }
    }
    _bajar();
  }

  /// «Reintentar» tras 20 s: vuelve a pedir la misma pregunta (la respuesta anterior, si llega, se ignora).
  void _reintentarLento() {
    final ultima = _mensajes.lastWhere((x) => x.deUsuario);
    final historial = _mensajes.sublist(0, _mensajes.lastIndexOf(ultima));
    _pedir(ultima.texto, historial);
  }

  void _bajar() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (_scroll.hasClients) _scroll.animateTo(_scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
  });

  /// Al llegar una respuesta larga se deja visible su INICIO (no su final); si es corta, queda abajo como siempre.
  void _mostrarInicioRespuesta() => WidgetsBinding.instance.addPostFrameCallback((_) {
    final c = _claveUltima.currentContext;
    if (c != null) {
      Scrollable.ensureVisible(c, alignment: 0.0, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
    } else {
      _bajar();
    }
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        actions: [
          PopupMenuButton<String>(
            key: const Key('ajustes_chat'),
            tooltip: 'Ajustes del chat',
            itemBuilder: (_) => [
              CheckedPopupMenuItem<String>(value: 'auto', checked: _envioAutomatico, child: const Text('Enviar al terminar de hablar')),
            ],
            onSelected: (v) {
              if (v == 'auto') _cambiarEnvioAutomatico(!_envioAutomatico);
            },
          ),
        ],
        titleSpacing: 0,
        title: const Row(
          children: [
            AnonaAvatar(tam: AnonaImagenes.avatarCabecera),
            SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(AsistenteConfig.nombre),
                  Text(AsistenteConfig.rol, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w400), overflow: TextOverflow.ellipsis),
                ],
              ),
            ),
          ],
        ),
      ),
      body: Column(
        children: [
          _selectorLote(),
          Expanded(
            child: _mensajes.isEmpty && !_escribiendo
                ? _bienvenida()
                // Con pocos mensajes la conversación queda pegada abajo (junto a la caja de texto), sin un hueco blanco.
                : Align(
                    alignment: Alignment.bottomCenter,
                    child: ListView.builder(
                      key: const Key('lista_chat'),
                      controller: _scroll,
                      shrinkWrap: true,
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                      itemCount: _mensajes.length + (_escribiendo ? 1 : 0),
                      itemBuilder: (_, i) => i == _mensajes.length
                          ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [const _Escribiendo(), if (_lento) _avisoLento()])
                          : KeyedSubtree(
                              key: i == _mensajes.length - 1 && !_mensajes[i].deUsuario ? _claveUltima : null,
                              child: _burbuja(_mensajes[i], i == _mensajes.length - 1),
                            ),
                    ),
                  ),
          ),
          if (_error != null) _barraError(),
          _entrada(),
        ],
      ),
    );
  }

  Widget _selectorLote() => Container(
    color: AppColors.primarySoft,
    padding: const EdgeInsets.symmetric(horizontal: 12),
    child: Row(
      children: [
        const Icon(Icons.grid_view, size: 18, color: AppColors.primary),
        const SizedBox(width: 8),
        const Text('Lote:', style: TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(width: 8),
        Expanded(
          child: DropdownButton<int?>(
            key: const Key('selector_lote'),
            isExpanded: true,
            underline: const SizedBox.shrink(),
            value: _loteId,
            items: [
              const DropdownMenuItem<int?>(value: null, child: Text('Todos los lotes')),
              ..._lotes.map(
                (l) => DropdownMenuItem<int?>(
                  value: l.id,
                  child: Text('${l.nombreLote} (${l.codigoLote})', overflow: TextOverflow.ellipsis),
                ),
              ),
            ],
            onChanged: _escribiendo
                ? null
                : (v) {
                    setState(() => _loteId = v);
                    // Con un lote elegido, las sugerencias de la portada son de ese lote.
                    if (_mensajes.isEmpty) _cargarSugerencias();
                  },
          ),
        ),
      ],
    ),
  );

  Widget _bienvenida() {
    // Tamaños proporcionales a la altura DISPONIBLE (no a la pantalla): así la mascota no se corta contra el selector de
    // lote ni deja un hueco; en pantallas bajas todo se desplaza.
    return LayoutBuilder(
      builder: (context, c) {
        final alto = (c.maxHeight * 0.34).clamp(96.0, 240.0);
        return SingleChildScrollView(
          key: const Key('bienvenida_chat'),
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: (c.maxHeight - 16).clamp(0.0, double.infinity)),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                // Margen arriba para el vaivén de la animación (sube hasta ~10 px).
                Padding(
                  padding: const EdgeInsets.only(top: 18),
                  child: AnonaMascota(alto: alto, saludo: AsistenteConfig.saludo),
                ),
                const SizedBox(height: 12),
                if (_avisos.isNotEmpty) _resumenDeHoy(),
                const Text(
                  'Pregúntame por plagas, enfermedades, productos, sensores o el estado de tus lotes. '
                  'Si eliges un lote arriba, te respondo solo sobre ese lote.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: _inicio
                      .map((s) => chipSugerencia(s.texto, maxAncho: c.maxWidth - 48, fontSize: 14, onPressed: () => _enviar(s.pregunta)))
                      .toList(),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _burbuja(MensajeChat m, bool ultimo) {
    final ancho = MediaQuery.of(context).size.width * 0.85;
    if (m.deUsuario) {
      return Align(
        alignment: Alignment.centerRight,
        child: Container(
          constraints: BoxConstraints(maxWidth: ancho),
          margin: const EdgeInsets.symmetric(vertical: 4),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: AppColors.primary, borderRadius: BorderRadius.circular(14)),
          child: Text(m.texto, style: const TextStyle(color: Colors.white)),
        ),
      );
    }
    final r = m.respuesta!;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(padding: EdgeInsets.only(top: 6, right: 6), child: AnonaAvatar()),
        Flexible(child: _contenidoRespuesta(r, ultimo, ancho - AnonaImagenes.avatarMensaje - 6)),
      ],
    );
  }

  Widget _contenidoRespuesta(RespuestaChat r, bool ultimo, double ancho) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        constraints: BoxConstraints(maxWidth: ancho),
        margin: const EdgeInsets.symmetric(vertical: 4),
        // Material: fondo y borde de la burbuja (las sugerencias tocables muestran su efecto encima).
        child: Material(
          color: Colors.white,
          shape: RoundedRectangleBorder(
            side: const BorderSide(color: AppColors.border),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SelectableText(r.respuesta),
                // Las fuentes y los avisos técnicos siguen en el API, pero la app no los muestra: los avisos de seguridad
                // (producto prohibido, sensor sin rango, dato desactualizado) ya vienen redactados dentro de la respuesta.
                if (ultimo && r.sugerencias.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (var i = 0; i < r.sugerencias.length; i++)
                        chipSugerencia(
                          r.menu ? '${i + 1}. ${r.sugerencias[i]}' : r.sugerencias[i],
                          maxAncho: ancho - 24,
                          onPressed: _escribiendo ? null : () => _enviar(r.sugerencias[i]),
                        ),
                    ],
                  ),
                ],
                // Hallazgo nuevo: reporte para el ingeniero y, si se sabe el lote, abrir el formulario de detección.
                // Anona nunca registra nada: la persona revisa y confirma en el formulario.
                if (r.reporte != null) ...[
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      OutlinedButton.icon(
                        icon: const Icon(Icons.copy, size: 16),
                        label: const Text('Copiar reporte'),
                        onPressed: () async {
                          await Clipboard.setData(ClipboardData(text: r.reporte!));
                          if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Reporte copiado. Pégalo en un mensaje al ingeniero.')));
                        },
                      ),
                      if (r.registrar != null)
                        OutlinedButton.icon(
                          icon: const Icon(Icons.edit_note, size: 16),
                          label: const Text('Registrar afectación'), // mismo nombre que en la portada
                          onPressed: () => _abrirRegistro(r.registrar!),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Tras 20 s sin respuesta: aviso y opción de reintentar.
  Widget _avisoLento() => Padding(
    key: const Key('aviso_lento'),
    padding: const EdgeInsets.only(left: 8, bottom: 8),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text('Está tardando más de lo normal.', style: TextStyle(color: AppColors.textMuted)),
        TextButton(onPressed: _reintentarLento, child: const Text('Reintentar')),
      ],
    ),
  );

  Widget _barraError() => Container(
    key: const Key('error_chat'),
    width: double.infinity,
    color: AppColors.dangerSoft,
    padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
    child: Row(
      children: [
        const Icon(Icons.wifi_off, color: AppColors.danger, size: 18),
        const SizedBox(width: 8),
        Expanded(
          child: Text(_error!, style: const TextStyle(color: AppColors.danger, fontSize: 13)),
        ),
        if (_pendiente != null) TextButton(onPressed: () => _enviar(_pendiente!), child: const Text('Reintentar')),
      ],
    ),
  );

  Widget _entrada() => SafeArea(
    top: false,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 6, 8),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              key: const Key('entrada_chat'),
              controller: _texto,
              enabled: !_escribiendo,
              maxLength: 1000,
              minLines: 1,
              maxLines: 4,
              textInputAction: TextInputAction.send,
              onSubmitted: _enviar,
              decoration: const InputDecoration(hintText: 'Escribe tu pregunta…', counterText: '', isDense: true),
            ),
          ),
          // Micrófono: animación sutil mientras escucha (sin animación si el sistema pide reducirlas).
          IconButton(
            key: const Key('microfono_chat'),
            tooltip: _escuchandoVoz ? 'Dejar de escuchar' : 'Dictar la pregunta',
            onPressed: _escribiendo ? null : _alternarMicrofono,
            icon: _escuchandoVoz && !MediaQuery.of(context).disableAnimations
                ? TweenAnimationBuilder<double>(
                    key: const Key('microfono_escuchando'),
                    tween: Tween(begin: 0.9, end: 1.15),
                    duration: const Duration(milliseconds: 700),
                    curve: Curves.easeInOut,
                    builder: (_, s, child) => Transform.scale(scale: s, child: child),
                    child: const Icon(Icons.mic, color: Colors.red),
                  )
                : Icon(_escuchandoVoz ? Icons.mic : Icons.mic_none, key: _escuchandoVoz ? const Key('microfono_escuchando') : null, color: _escuchandoVoz ? Colors.red : AppColors.primary),
          ),
          IconButton(
            key: const Key('enviar_chat'),
            tooltip: 'Enviar pregunta', // el lector de pantalla lo anunciaba sin nombre
            icon: const Icon(Icons.send),
            color: AppColors.primary,
            onPressed: _escribiendo ? null : () => _enviar(_texto.text),
          ),
        ],
      ),
    ),
  );
}

class _Escribiendo extends StatelessWidget {
  const _Escribiendo();
  @override
  Widget build(BuildContext context) => const Align(
    alignment: Alignment.centerLeft,
    child: Padding(
      key: Key('escribiendo'),
      padding: EdgeInsets.symmetric(vertical: 8),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnonaAvatar(),
          SizedBox(width: 8),
          PuntosEscribiendo(),
          SizedBox(width: 8),
          Text('${AsistenteConfig.nombre} está escribiendo…', style: TextStyle(color: AppColors.textMuted)),
        ],
      ),
    ),
  );
}

/// Botón de sugerencia. Acabado: era un ActionChip y recortaba el texto («¿Qué productos hay registrados para
/// Cochinilla |»); ahora es un botón propio que crece a las líneas que hagan falta, con el texto completo y una zona
/// tocable de al menos 48 dp.
Widget chipSugerencia(String texto, {required double maxAncho, VoidCallback? onPressed, double fontSize = 12}) {
  final forma = RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: AppColors.border));
  return ConstrainedBox(
    constraints: BoxConstraints(maxWidth: maxAncho, minHeight: kMinInteractiveDimension, minWidth: kMinInteractiveDimension),
    child: Material(
      color: AppColors.surfaceTonal,
      shape: forma,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onPressed,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: kMinInteractiveDimension - 16),
            child: Align(
              alignment: Alignment.centerLeft,
              widthFactor: 1,
              heightFactor: 1,
              child: Text(
                texto,
                softWrap: true,
                style: TextStyle(fontSize: fontSize, color: onPressed == null ? AppColors.textMuted : AppColors.primary),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
