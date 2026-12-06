import 'package:flutter/services.dart' show Clipboard;
import 'package:material_ui/material_ui.dart';

import '../services/api_client.dart' show textoError;
import '../services/auth_service.dart';
import '../theme/app_theme.dart';
import '../utils/validaciones.dart';

/// CLAVE-01: recuperar la contraseña con backend-login, en tres pasos:
///  1. Pedir el enlace (POST /auth/recuperar). La respuesta es la misma exista o no el correo.
///  2. Pegar el enlace que llegó al correo (`…/reset-password?token=…`, dura 15 minutos) y comprobarlo
///     (GET /auth/verificar-token/:token) ANTES de pedir la contraseña nueva.
///  3. Escribir la nueva, viendo las cuatro reglas mientras se escribe (POST /auth/reset-password).
/// Al terminar vuelve al inicio de sesión (devuelve true para que avise). Necesita internet: no tiene modo sin conexión.
class RecuperarClaveScreen extends StatefulWidget {
  const RecuperarClaveScreen({super.key});

  @override
  State<RecuperarClaveScreen> createState() => _RecuperarClaveScreenState();
}

/// El token del enlace del correo. Acepta el enlace completo, un texto que lo contenga (p. ej. el párrafo del correo)
/// o el token solo. Null si no se encuentra.
String? tokenDeEnlace(String texto) {
  final t = texto.trim();
  final enEnlace = RegExp(r'[?&]token=([^&\s"<>]+)').firstMatch(t);
  if (enEnlace != null) {
    try {
      return Uri.decodeComponent(enEnlace.group(1)!);
    } catch (_) {
      return enEnlace.group(1);
    }
  }
  // El login genera 64 caracteres hexadecimales; se acepta cualquier token largo sin espacios por si cambia.
  return RegExp(r'^[A-Za-z0-9_\-]{20,}$').hasMatch(t) ? t : null;
}

enum _Paso { correo, enlace, clave }

class _RecuperarClaveScreenState extends State<RecuperarClaveScreen> {
  final _correoCtrl = TextEditingController();
  final _enlaceCtrl = TextEditingController();
  final _claveCtrl = TextEditingController();
  final _repetirCtrl = TextEditingController();

  _Paso _paso = _Paso.correo;
  bool _enviando = false;
  bool _verClave = false;
  String? _error;
  String? _respuestaEnvio; // texto genérico del login tras pedir el enlace
  bool _ofrecerOtroEnlace = false;
  String? _token;

  @override
  void initState() {
    super.initState();
    _claveCtrl.addListener(_redibujar);
    _repetirCtrl.addListener(_redibujar);
  }

  void _redibujar() => setState(() {});

  @override
  void dispose() {
    _correoCtrl.dispose();
    _enlaceCtrl.dispose();
    _claveCtrl.dispose();
    _repetirCtrl.dispose();
    super.dispose();
  }

  String _mensaje(Object e) => e is AuthException ? e.message : textoError(e);

  Future<void> _ejecutar(Future<void> Function() accion) async {
    if (_enviando) return;
    setState(() {
      _enviando = true;
      _error = null;
    });
    try {
      await accion();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = _mensaje(e);
        if (e is EnlaceRecuperacionNoValido) {
          _ofrecerOtroEnlace = true;
          _paso = _Paso.enlace; // también si venció mientras escribía la contraseña
        }
      });
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  Future<void> _pedirEnlace() async {
    final correo = _correoCtrl.text.trim();
    if (!esCorreoValido(correo)) {
      setState(() => _error = 'Escribe un correo válido, por ejemplo nombre@uleam.edu.ec');
      return;
    }
    await _ejecutar(() async {
      final r = await AuthService.instance.solicitarRecuperacion(correo);
      if (mounted) setState(() => _respuestaEnvio = r);
    });
  }

  Future<void> _comprobarEnlace() async {
    final token = tokenDeEnlace(_enlaceCtrl.text);
    if (token == null) {
      setState(() => _error = 'Eso no parece el enlace del correo. Copia el enlace completo (empieza con http) y pégalo aquí.');
      return;
    }
    await _ejecutar(() async {
      await AuthService.instance.verificarEnlaceRecuperacion(token);
      if (!mounted) return;
      setState(() {
        _token = token;
        _ofrecerOtroEnlace = false;
        _paso = _Paso.clave;
      });
    });
  }

  Future<void> _guardar() => _ejecutar(() async {
        await AuthService.instance.restablecerClave(_token!, _claveCtrl.text);
        if (mounted) Navigator.pop(context, true);
      });

  Future<void> _pegar() async {
    final d = await Clipboard.getData('text/plain');
    final t = d?.text;
    if (t == null || t.trim().isEmpty || !mounted) return;
    setState(() {
      _enlaceCtrl.text = t.trim();
      _error = null;
    });
  }

  void _irA(_Paso p) => setState(() {
        _paso = p;
        _error = null;
        _ofrecerOtroEnlace = false;
      });

  bool get _claveLista => reglasDeClave(_claveCtrl.text).every((r) => r.cumple) && _repetirCtrl.text == _claveCtrl.text;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Recuperar contraseña')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            ...switch (_paso) {
              _Paso.correo => _pasoCorreo(),
              _Paso.enlace => _pasoEnlace(),
              _Paso.clave => _pasoClave(),
            },
          ]),
        ),
      ),
    );
  }

  Widget _texto(String t, {bool tenue = true}) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Text(t, style: TextStyle(fontSize: 14, height: 1.4, color: tenue ? AppColors.textMuted : null)),
      );

  Widget _errorVisible() => _error == null
      ? const SizedBox.shrink()
      : Container(
          margin: const EdgeInsets.only(top: 12),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: AppColors.dangerSoft, borderRadius: BorderRadius.circular(10)),
          child: Semantics(liveRegion: true, child: Text(_error!, style: const TextStyle(color: AppColors.danger))),
        );

  Widget _boton(String texto, String enCurso, VoidCallback? accion) => Padding(
        padding: const EdgeInsets.only(top: 20),
        child: ElevatedButton(onPressed: _enviando ? null : accion, child: Text(_enviando ? enCurso : texto)),
      );

  List<Widget> _pasoCorreo() => [
        _texto('Te enviaremos a tu correo un enlace para crear una contraseña nueva. Necesitas conexión a internet.'),
        TextField(
          controller: _correoCtrl,
          enabled: !_enviando,
          keyboardType: TextInputType.emailAddress,
          autocorrect: false,
          textInputAction: TextInputAction.send,
          onSubmitted: (_) => _pedirEnlace(),
          decoration: const InputDecoration(labelText: 'Correo', hintText: 'correo@ejemplo.com', prefixIcon: Icon(Icons.alternate_email)),
        ),
        _errorVisible(),
        if (_respuestaEnvio != null)
          Container(
            margin: const EdgeInsets.only(top: 16),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: AppColors.primarySoft, borderRadius: BorderRadius.circular(12)),
            child: Semantics(
              liveRegion: true,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(_respuestaEnvio!, style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.primary, height: 1.35)),
                const SizedBox(height: 6),
                const Text('El enlace dura 15 minutos. Revisa también la carpeta de correo no deseado.',
                    style: TextStyle(fontSize: 13, color: AppColors.primary, height: 1.35)),
              ]),
            ),
          ),
        _boton(_respuestaEnvio == null ? 'Enviar enlace' : 'Enviar otra vez', 'Enviando...', _pedirEnlace),
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: TextButton(onPressed: _enviando ? null : () => _irA(_Paso.enlace), child: const Text('Ya tengo el enlace')),
        ),
      ];

  List<Widget> _pasoEnlace() => [
        _texto('Abre el correo «Recuperación de contraseña» en este teléfono. Mantén presionado el botón «Restablecer '
            'contraseña» y elige «Copiar enlace» (o copia el enlace que aparece al final del correo). Luego pégalo aquí.'),
        TextField(
          controller: _enlaceCtrl,
          enabled: !_enviando,
          minLines: 1,
          maxLines: 4,
          autocorrect: false,
          enableSuggestions: false,
          keyboardType: TextInputType.url,
          decoration: InputDecoration(
            labelText: 'Enlace del correo',
            prefixIcon: const Icon(Icons.link),
            suffixIcon: IconButton(tooltip: 'Pegar el enlace', icon: const Icon(Icons.content_paste), onPressed: _enviando ? null : _pegar),
          ),
        ),
        _errorVisible(),
        _boton('Comprobar enlace', 'Comprobando...', _comprobarEnlace),
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: TextButton(
            onPressed: _enviando ? null : () => _irA(_Paso.correo),
            child: Text(_ofrecerOtroEnlace ? 'Pedir otro enlace' : 'Volver a pedir el enlace'),
          ),
        ),
      ];

  List<Widget> _pasoClave() {
    final reglas = [
      ...reglasDeClave(_claveCtrl.text),
      (texto: 'Las dos contraseñas coinciden', cumple: _repetirCtrl.text.isNotEmpty && _repetirCtrl.text == _claveCtrl.text),
    ];
    InputDecoration deco(String etiqueta) => InputDecoration(
          labelText: etiqueta,
          prefixIcon: const Icon(Icons.lock_outline),
          suffixIcon: IconButton(
            tooltip: _verClave ? 'Ocultar contraseña' : 'Mostrar contraseña',
            icon: Icon(_verClave ? Icons.visibility : Icons.visibility_off),
            onPressed: () => setState(() => _verClave = !_verClave),
          ),
        );
    return [
      _texto('Enlace correcto. Escribe tu contraseña nueva.', tenue: false),
      TextField(
        controller: _claveCtrl,
        enabled: !_enviando,
        obscureText: !_verClave,
        autocorrect: false,
        enableSuggestions: false,
        textInputAction: TextInputAction.next,
        decoration: deco('Nueva contraseña'),
      ),
      const SizedBox(height: 14),
      TextField(
        controller: _repetirCtrl,
        enabled: !_enviando,
        obscureText: !_verClave,
        autocorrect: false,
        enableSuggestions: false,
        decoration: deco('Repite la contraseña'),
      ),
      const SizedBox(height: 14),
      for (final r in reglas)
        Semantics(
          label: '${r.cumple ? 'Cumple' : 'Falta'}: ${r.texto}',
          excludeSemantics: true,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(r.cumple ? Icons.check_circle : Icons.radio_button_unchecked, size: 20, color: r.cumple ? AppColors.secondaryDark : AppColors.textMuted),
              const SizedBox(width: 8),
              Expanded(child: Text(r.texto, style: TextStyle(fontSize: 14, color: r.cumple ? AppColors.secondaryDark : AppColors.textMuted))),
            ]),
          ),
        ),
      Padding(
        padding: const EdgeInsets.only(top: 4, left: 28),
        child: Text('Caracteres especiales válidos: $especialesDeClave', style: const TextStyle(fontSize: 12.5, color: AppColors.textMuted)),
      ),
      _errorVisible(),
      _boton('Guardar contraseña', 'Guardando...', _claveLista ? _guardar : null),
    ];
  }
}
