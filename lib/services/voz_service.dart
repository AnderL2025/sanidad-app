import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

/// Reconocedor de voz para dictar preguntas a Anona. Usa el reconocedor del propio Android (paquete speech_to_text):
/// sin servicios propios ni costo. Según el teléfono puede necesitar Internet.
/// Es una interfaz para poder simularla en las pruebas de widget.
abstract class ReconocedorVoz {
  /// Pide el permiso de micrófono (la primera vez) y prepara el reconocedor. false = sin permiso o sin reconocedor.
  Future<bool> inicializar();

  /// Idiomas disponibles en el teléfono (p. ej. es_EC, es_419, es_ES).
  Future<List<String>> idiomas();

  /// Escucha hasta [silencio] sin voz o hasta que se llame a [detener]. [alTexto] recibe el texto parcial y el final.
  Future<void> escuchar({required String idioma, required void Function(String texto, bool esFinal) alTexto, Duration silencio});

  Future<void> detener();
  Future<void> cancelar();
  bool get escuchando;
}

/// Idioma preferido: Ecuador, luego Latinoamérica, luego España; si no, cualquier español; si no, el del sistema.
String elegirIdioma(List<String> disponibles) {
  String norm(String s) => s.replaceAll('-', '_').toLowerCase();
  for (final pref in const ['es_ec', 'es_419', 'es_es']) {
    final i = disponibles.indexWhere((d) => norm(d) == pref);
    if (i >= 0) return disponibles[i];
  }
  return disponibles.firstWhere((d) => norm(d).startsWith('es'), orElse: () => '');
}

class ReconocedorAndroid implements ReconocedorVoz {
  final SpeechToText _stt = SpeechToText();
  bool _listo = false;

  @override
  Future<bool> inicializar() async {
    if (_listo) return true;
    try {
      _listo = await _stt.initialize();
    } catch (_) {
      _listo = false;
    }
    return _listo;
  }

  @override
  Future<List<String>> idiomas() async => (await _stt.locales()).map((l) => l.localeId).toList();

  @override
  Future<void> escuchar({required String idioma, required void Function(String texto, bool esFinal) alTexto, Duration silencio = const Duration(seconds: 3)}) {
    return _stt.listen(
      listenOptions: SpeechListenOptions(
        localeId: idioma.isEmpty ? null : idioma,
        pauseFor: silencio,
        listenFor: const Duration(seconds: 45),
        partialResults: true,
        cancelOnError: true,
        listenMode: ListenMode.dictation,
      ),
      onResult: (SpeechRecognitionResult r) => alTexto(r.recognizedWords, r.finalResult),
    );
  }

  @override
  Future<void> detener() => _stt.stop();

  @override
  Future<void> cancelar() => _stt.cancel();

  @override
  bool get escuchando => _stt.isListening;
}
