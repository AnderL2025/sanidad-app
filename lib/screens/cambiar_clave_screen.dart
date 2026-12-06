import 'package:material_ui/material_ui.dart';
import '../services/api_client.dart' show textoError;
import '../services/auth_service.dart';
import '../theme/app_theme.dart';
import '../utils/validaciones.dart';
import 'home_screen.dart';

/// Cambio de contraseña obligatorio (`debe_cambiar_clave`): hasta completarlo el ERP responde 403.
/// En el primer ingreso con el correo sin verificar el login exige además un código enviado al correo.
class CambiarClaveScreen extends StatefulWidget {
  const CambiarClaveScreen({super.key});

  @override
  State<CambiarClaveScreen> createState() => _CambiarClaveScreenState();
}

class _CambiarClaveScreenState extends State<CambiarClaveScreen> {
  final _formKey = GlobalKey<FormState>();
  final _actualCtrl = TextEditingController();
  final _nuevaCtrl = TextEditingController();
  final _repetirCtrl = TextEditingController();
  final _codigoCtrl = TextEditingController();

  bool _pideCodigo = false;
  String? _correo;
  bool _enviando = false;
  bool _pidiendoCodigo = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _pedirCodigo();
  }

  @override
  void dispose() {
    _actualCtrl.dispose();
    _nuevaCtrl.dispose();
    _repetirCtrl.dispose();
    _codigoCtrl.dispose();
    super.dispose();
  }

  Future<void> _pedirCodigo() async {
    setState(() {
      _pidiendoCodigo = true;
      _error = null;
    });
    try {
      final correo = await AuthService.instance.enviarCodigoVerificacion();
      if (!mounted) return;
      setState(() {
        _pideCodigo = correo != null;
        _correo = correo;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _pideCodigo = true; // sin respuesta clara se deja el campo por si el login lo exige
          _error = textoError(e); // MSG-01
        });
      }
    } finally {
      if (mounted) setState(() => _pidiendoCodigo = false);
    }
  }

  Future<void> _guardar() async {
    if (_enviando || !_formKey.currentState!.validate()) return;
    setState(() {
      _enviando = true;
      _error = null;
    });
    try {
      await AuthService.instance.cambiarClave(_actualCtrl.text, _nuevaCtrl.text, codigo: _codigoCtrl.text.trim());
      if (!mounted) return;
      Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const HomeScreen()));
    } catch (e) {
      if (mounted) setState(() => _error = textoError(e)); // MSG-01
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  Widget _campoClave(TextEditingController c, String etiqueta, String? Function(String?) validar) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: TextFormField(
          controller: c,
          obscureText: true,
          autocorrect: false,
          enableSuggestions: false,
          decoration: InputDecoration(labelText: etiqueta, prefixIcon: const Icon(Icons.lock_outline)),
          validator: validar,
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Cambiar contraseña'),
        automaticallyImplyLeading: false,
        actions: [
          TextButton(
            onPressed: _enviando ? null : AuthService.instance.cerrarSesionYVolverALogin,
            child: const Text('Salir', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Form(
          key: _formKey,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Text(
              'Tu cuenta tiene una contraseña temporal. Debes cambiarla para continuar.',
              style: TextStyle(height: 1.35),
            ),
            const SizedBox(height: 18),
            _campoClave(_actualCtrl, 'Contraseña actual', (v) => (v == null || v.isEmpty) ? 'Ingresa tu contraseña actual' : null),
            _campoClave(_nuevaCtrl, 'Nueva contraseña', (v) {
              if (v == _actualCtrl.text && (v ?? '').isNotEmpty) return 'Debe ser distinta de la actual';
              return validarClaveNueva(v);
            }),
            _campoClave(_repetirCtrl, 'Repite la nueva contraseña', (v) => v != _nuevaCtrl.text ? 'Las contraseñas no coinciden' : null),
            if (_pideCodigo) ...[
              TextFormField(
                controller: _codigoCtrl,
                keyboardType: TextInputType.number,
                maxLength: 6,
                decoration: InputDecoration(
                  labelText: 'Código de verificación',
                  helperText: _correo == null ? 'Lo enviamos a tu correo' : 'Lo enviamos a $_correo',
                  prefixIcon: const Icon(Icons.pin_outlined),
                ),
                validator: (v) => RegExp(r'^\d{6}$').hasMatch((v ?? '').trim()) ? null : 'Escribe los 6 dígitos del código',
              ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: _pidiendoCodigo ? null : _pedirCodigo,
                  child: Text(_pidiendoCodigo ? 'Enviando...' : 'Enviar otro código'),
                ),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 8),
              Semantics(liveRegion: true, child: Text(_error!, style: const TextStyle(color: AppColors.danger))),
            ],
            const SizedBox(height: 20),
            ElevatedButton(
              onPressed: _enviando ? null : _guardar,
              child: Text(_enviando ? 'Guardando...' : 'Cambiar contraseña'),
            ),
          ]),
        ),
      ),
    );
  }
}
