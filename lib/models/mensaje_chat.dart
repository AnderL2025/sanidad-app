/// Respuesta de POST /api/v1/chatbot/preguntas (contrato: docs/CHATBOT_CONTRATO_API.md del backend).
class FuenteChat {
  final String tipo; // conocimiento | datos
  final String titulo;
  const FuenteChat({required this.tipo, required this.titulo});

  factory FuenteChat.fromJson(Map<String, dynamic> j) => FuenteChat(tipo: (j['tipo'] ?? 'datos').toString(), titulo: (j['titulo'] ?? '').toString());
}

/// «Registrar afectación» que propone Anona tras un hallazgo nuevo (lote y, si se sabe, planta).
class AccionRegistrar {
  final int loteId;
  final String? codigoPlanta;
  const AccionRegistrar({required this.loteId, this.codigoPlanta});
}

class RespuestaChat {
  final String respuesta;
  final String intencion;
  final List<FuenteChat> fuentes;
  final List<String> sugerencias;
  final List<String> advertencias;
  final bool menu; // las sugerencias son opciones numeradas
  final String? reporte; // hallazgo nuevo: texto para copiar y enviar al ingeniero
  final AccionRegistrar? registrar; // abrir el formulario de detección (la persona confirma)

  const RespuestaChat({
    required this.respuesta,
    required this.intencion,
    this.fuentes = const [],
    this.sugerencias = const [],
    this.advertencias = const [],
    this.menu = false,
    this.reporte,
    this.registrar,
  });

  factory RespuestaChat.fromJson(Map<String, dynamic> j) {
    List<String> textos(dynamic x) => x is List ? x.map((e) => e.toString()).toList() : const [];
    final datos = j['datos_usados'];
    return RespuestaChat(
      respuesta: (j['respuesta'] ?? '').toString(),
      intencion: (j['intencion'] ?? '').toString(),
      fuentes: j['fuentes'] is List ? (j['fuentes'] as List).whereType<Map>().map((e) => FuenteChat.fromJson(Map<String, dynamic>.from(e))).toList() : const [],
      sugerencias: textos(j['sugerencias']),
      advertencias: textos(j['advertencias']),
      menu: datos is Map && datos['menu'] == true,
      reporte: j['reporte'] is String ? j['reporte'] as String : null,
      registrar: j['acciones'] is List
          ? (j['acciones'] as List).whereType<Map>().where((a) => a['tipo'] == 'registrar_deteccion' && a['lote_id'] is int).map((a) => AccionRegistrar(loteId: a['lote_id'] as int, codigoPlanta: a['codigo_planta']?.toString())).firstOrNull
          : null,
    );
  }
}

/// Un mensaje de la conversación en pantalla. El servidor no guarda nada: la app reenvía los últimos turnos.
class MensajeChat {
  final bool deUsuario;
  final String texto;
  final RespuestaChat? respuesta; // solo en los del asistente
  const MensajeChat.usuario(this.texto) : deUsuario = true, respuesta = null;
  MensajeChat.asistente(RespuestaChat r) : deUsuario = false, texto = r.respuesta, respuesta = r;

  Map<String, dynamic> aTurno() => {
    'rol': deUsuario ? 'usuario' : 'asistente',
    'texto': texto,
    if (!deUsuario && (respuesta?.sugerencias.isNotEmpty ?? false)) 'sugerencias': respuesta!.sugerencias,
  };
}
