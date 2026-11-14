import 'package:flutter/material.dart';
import '../config/asistente.dart';
import '../models/lote.dart';
import '../models/mensaje_chat.dart';
import '../services/api_client.dart';
import '../services/chatbot_service.dart';
import '../services/sanidad_service.dart';
import '../theme/app_theme.dart';
import '../widgets/anona_mascota.dart';

/// Chat con Anona, la asistente fitosanitaria del backend de Sanidad. Requiere conexión (no se guarda ni se encola nada).
class ChatbotScreen extends StatefulWidget {
  const ChatbotScreen({super.key, this.servicio, this.cargarLotes});

  /// Para pruebas: servicio y carga de lotes inyectables.
  final ChatbotService? servicio;
  final Future<List<Lote>> Function()? cargarLotes;

  @override
  State<ChatbotScreen> createState() => _ChatbotScreenState();
}

class _ChatbotScreenState extends State<ChatbotScreen> {
  late final ChatbotService _servicio = widget.servicio ?? ChatbotService();
  final _texto = TextEditingController();
  final _scroll = ScrollController();
  final _mensajes = <MensajeChat>[];
  List<Lote> _lotes = const [];
  int? _loteId;
  bool _escribiendo = false;
  String? _error; // último error (sin conexión, servidor…)
  String? _pendiente; // mensaje que falló, para reintentar

  @override
  void initState() {
    super.initState();
    (widget.cargarLotes ?? () => SanidadService().obtenerLotes())()
        .then((l) {
          if (mounted) setState(() => _lotes = l);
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
    _texto.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _enviar(String mensaje) async {
    final m = mensaje.trim();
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
    try {
      final r = await _servicio.preguntar(m, historial: historial, loteId: _loteId);
      if (!mounted) return;
      setState(() => _mensajes.add(MensajeChat.asistente(r)));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _mensajes.removeLast(); // no queda "enviado" algo que no llegó
        _pendiente = m;
        _error = e is SinConexionChat ? e.toString() : textoError(e);
      });
    } finally {
      if (mounted) setState(() => _escribiendo = false);
      _bajar();
    }
  }

  void _bajar() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (_scroll.hasClients) _scroll.animateTo(_scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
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
                : ListView.builder(
                    controller: _scroll,
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                    itemCount: _mensajes.length + (_escribiendo ? 1 : 0),
                    itemBuilder: (_, i) => i == _mensajes.length ? const _Escribiendo() : _burbuja(_mensajes[i], i == _mensajes.length - 1),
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
            onChanged: _escribiendo ? null : (v) => setState(() => _loteId = v),
          ),
        ),
      ],
    ),
  );

  Widget _bienvenida() {
    const ejemplos = ['¿Qué es la antracnosis?', '¿Cómo están las condiciones ambientales?', '¿Cada cuánto debo fumigar?', '¿Qué labores tengo pendientes?'];
    return ListView(
      key: const Key('bienvenida_chat'),
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
      children: [
        Center(
          child: AnonaMascota(
            alto: AnonaImagenes.altoBienvenida(context),
            saludo: '¡Hola! Soy ${AsistenteConfig.nombre}. ¿En qué le ayudo?',
          ),
        ),
        const SizedBox(height: 12),
        const Text(
          'Pregúnteme sobre enfermedades, plagas, productos, sensores y el estado de los lotes. '
          'Respondo con la base de conocimientos del cultivo y los registros del sistema.',
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.center,
          children: ejemplos.map((e) => ActionChip(label: Text(e), onPressed: () => _enviar(e))).toList(),
        ),
      ],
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
        // Material (y no un BoxDecoration) para que la lista plegable de fuentes muestre bien su efecto al tocar.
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
                if (r.advertencias.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Container(
                    key: const Key('advertencias'),
                    width: double.infinity,
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(color: AppColors.tertiarySoft, borderRadius: BorderRadius.circular(8)),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: r.advertencias
                          .map(
                            (a) => Padding(
                              padding: const EdgeInsets.symmetric(vertical: 2),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Icon(Icons.info_outline, size: 16, color: AppColors.tertiary),
                                  const SizedBox(width: 6),
                                  Expanded(child: Text(a, style: const TextStyle(fontSize: 12))),
                                ],
                              ),
                            ),
                          )
                          .toList(),
                    ),
                  ),
                ],
                if (r.fuentes.isNotEmpty)
                  Theme(
                    data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                    child: ExpansionTile(
                      key: const Key('fuentes'),
                      tilePadding: EdgeInsets.zero,
                      dense: true,
                      title: Text('Fuentes (${r.fuentes.length})', style: const TextStyle(fontSize: 13, color: AppColors.textMuted)),
                      children: r.fuentes
                          .map(
                            (f) => ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              leading: Icon(f.tipo == 'conocimiento' ? Icons.menu_book_outlined : Icons.storage_outlined, size: 18),
                              title: Text(f.titulo, style: const TextStyle(fontSize: 12)),
                            ),
                          )
                          .toList(),
                    ),
                  ),
                if (ultimo && r.sugerencias.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (var i = 0; i < r.sugerencias.length; i++)
                        ActionChip(
                          label: Text(r.menu ? '${i + 1}. ${r.sugerencias[i]}' : r.sugerencias[i], style: const TextStyle(fontSize: 12)),
                          onPressed: _escribiendo ? null : () => _enviar(r.sugerencias[i]),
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
              decoration: const InputDecoration(hintText: 'Escriba su consulta…', counterText: '', isDense: true),
            ),
          ),
          IconButton(
            key: const Key('enviar_chat'),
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
