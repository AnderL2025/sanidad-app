import '../models/mensaje_chat.dart';
import 'api_client.dart';

/// No hay conexión con el servidor: el chatbot no funciona sin red y no se encola nada.
class SinConexionChat implements Exception {
  @override
  String toString() => 'El asistente necesita conexión con el servidor. Revisa tu conexión e inténtalo de nuevo.';
}

/// Cliente del asistente fitosanitario. Toda la lógica está en el backend; aquí solo se envía y se recibe.
class ChatbotService {
  ChatbotService({ApiClient? api}) : _api = api ?? ApiClient();
  final ApiClient _api;

  /// Turnos que se reenvían para que el asistente recuerde el contexto (el servidor usa los últimos 8).
  static const maxTurnos = 8;

  /// Un modelo de lenguaje puede tardar más que un envío normal.
  static const espera = Duration(seconds: 90);

  Future<RespuestaChat> preguntar(String mensaje, {List<MensajeChat> historial = const [], int? loteId}) async {
    final turnos = historial.length > maxTurnos ? historial.sublist(historial.length - maxTurnos) : historial;
    try {
      final r = await _api.post('/chatbot/preguntas', {
        'mensaje': mensaje,
        'lote_id': ?loteId,
        if (turnos.isNotEmpty) 'historial': turnos.map((m) => m.aTurno()).toList(),
      }, espera: espera);
      if (r is! Map) throw ApiException('Respuesta inesperada del asistente');
      return RespuestaChat.fromJson(Map<String, dynamic>.from(r));
    } catch (e) {
      if (ApiClient.esErrorDeRed(e)) throw SinConexionChat();
      rethrow;
    }
  }

  /// Sugerencias de inicio calculadas por el backend con los datos reales (GET /chatbot/sugerencias). Si falla, las fijas.
  Future<List<SugerenciaInicio>> sugerencias({int? loteId}) async {
    try {
      final r = await _api.get('/chatbot/sugerencias${loteId != null ? '?lote_id=$loteId' : ''}', usarCache: false);
      final lista = r is Map && r['sugerencias'] is List ? r['sugerencias'] as List : const [];
      final out = lista
          .whereType<Map>()
          .where((s) => s['texto'] is String && s['pregunta'] is String)
          .map((s) => SugerenciaInicio(s['texto'] as String, s['pregunta'] as String))
          .toList();
      return out.isEmpty ? SugerenciaInicio.fijas : out.take(4).toList();
    } catch (_) {
      return SugerenciaInicio.fijas;
    }
  }
}

/// Aviso del «Resumen de hoy» (GET /chatbot/avisos): frase corta y la pregunta que se le hace a Anona al tocarlo.
class AvisoHoy {
  final String tipo;
  final String texto;
  final String pregunta;
  const AvisoHoy(this.tipo, this.texto, this.pregunta);
}

extension AvisosChatbot on ChatbotService {
  /// Avisos de hoy; si falla, lista vacía (la tarjeta no se muestra).
  Future<List<AvisoHoy>> avisos({int? loteId}) async {
    try {
      final r = await _api.get('/chatbot/avisos${loteId != null ? '?lote_id=$loteId' : ''}', usarCache: false);
      final lista = r is Map && r['avisos'] is List ? r['avisos'] as List : const [];
      return lista
          .whereType<Map>()
          .where((a) => a['texto'] is String && a['pregunta'] is String)
          .map((a) => AvisoHoy((a['tipo'] ?? '').toString(), a['texto'] as String, a['pregunta'] as String))
          .take(4)
          .toList();
    } catch (_) {
      return const [];
    }
  }
}

/// Botón de la portada: etiqueta corta y la pregunta que se envía.
class SugerenciaInicio {
  final String texto;
  final String pregunta;
  const SugerenciaInicio(this.texto, this.pregunta);

  static const fijas = [
    SugerenciaInicio('¿Qué labores tengo hoy?', '¿Qué labores tengo pendientes?'),
    SugerenciaInicio('¿Cómo están los sensores?', '¿Cómo están los sensores?'),
    SugerenciaInicio('Mi planta está mal', 'Mi planta está mal'),
    SugerenciaInicio('¿Qué es la antracnosis?', '¿Qué es la antracnosis?'),
  ];
}
