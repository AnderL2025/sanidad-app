import '../theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'cambiar_clave_screen.dart';
import 'home_screen.dart';
import 'recuperar_clave_screen.dart';
import '../services/api_client.dart' show textoError;
import '../services/auth_service.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _correoCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();

  bool _obscurePassword = true;
  bool _loading = false;
  String? _errorMessage;

  @override
  void dispose() {
    _correoCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  Future<void> _handleLogin() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() {
      _loading = true;
      _errorMessage = null;
    });

    try {
      await AuthService.instance.login(_correoCtrl.text.trim(), _passwordCtrl.text);
      final cambiar = await AuthService.instance.debeCambiarClave();
      if (!mounted) return;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => cambiar ? const CambiarClaveScreen() : const HomeScreen()),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = textoError(e)); // MSG-01
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _recuperarClave() async {
    final cambiada = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => const RecuperarClaveScreen()));
    if (cambiada != true || !mounted) return;
    setState(() {
      _errorMessage = null;
      _passwordCtrl.clear();
    });
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Contraseña cambiada. Ya puedes entrar con la nueva.')));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 56),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  // Logo directo sobre el fondo, sin círculo ni sombra.
                  Semantics(
                    label: 'Logo de AgroGestión, plataforma integral de gestión agrícola',
                    child: Image.asset(
                      'assets/Logo.png',
                      width: 145,
                      height: 145,
                      fit: BoxFit.contain,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text.rich(
                    TextSpan(children: [
                      const TextSpan(
                        text: 'AGRO',
                        style: TextStyle(fontWeight: FontWeight.w800, fontSize: 26),
                      ),
                      TextSpan(
                        text: 'GESTIÓN',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 26,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                      ),
                    ]),
                  ),
                  const SizedBox(height: 6),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(width: 28, height: 1.2, color: AppColors.primary),
                        const SizedBox(width: 10),
                        const Text(
                          'PLATAFORMA INTEGRAL DE GESTIÓN AGRÍCOLA',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.8,
                            color: AppColors.primary,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Container(width: 28, height: 1.2, color: AppColors.primary),
                      ],
                    ),
                  ),
                  const SizedBox(height: 32),

                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text('Correo *', style: Theme.of(context).textTheme.labelLarge),
                  ),
                  const SizedBox(height: 6),
                  TextFormField(
                    controller: _correoCtrl,
                    keyboardType: TextInputType.emailAddress,
                    autocorrect: false,
                    decoration: const InputDecoration(
                      hintText: 'correo@ejemplo.com',
                      prefixIcon: Icon(Icons.alternate_email),
                    ),
                    validator: (v) {
                      final t = v?.trim() ?? '';
                      if (t.isEmpty) return 'Ingresa tu correo';
                      if (!t.contains('@')) return 'Ingresa un correo válido';
                      return null;
                    },
                  ),
                  const SizedBox(height: 20),

                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text('Contraseña *', style: Theme.of(context).textTheme.labelLarge),
                  ),
                  const SizedBox(height: 6),
                  TextFormField(
                    controller: _passwordCtrl,
                    obscureText: _obscurePassword,
                    decoration: InputDecoration(
                      hintText: 'Ingresa tu contraseña',
                      prefixIcon: const Icon(Icons.lock_outline),
                      suffixIcon: Semantics(
                        label: _obscurePassword ? 'Mostrar contraseña' : 'Ocultar contraseña',
                        button: true,
                        child: IconButton(
                          // Etiqueta para el lector de pantalla (antes el botón se anunciaba sin nombre).
                          tooltip: _obscurePassword ? 'Mostrar contraseña' : 'Ocultar contraseña',
                          icon: Icon(_obscurePassword ? Icons.visibility_off : Icons.visibility),
                          onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                        ),
                      ),
                    ),
                    validator: (v) => (v == null || v.isEmpty) ? 'Ingresa tu contraseña' : null,
                  ),

                  if (_errorMessage != null) ...[
                    const SizedBox(height: 16),
                    Semantics(
                      liveRegion: true,
                      child: Text(_errorMessage!, style: const TextStyle(color: AppColors.danger)),
                    ),
                  ],

                  const SizedBox(height: 28),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: _loading ? null : _handleLogin,
                      child: _loading
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                            )
                          : const Text('Iniciar sesión'),
                    ),
                  ),
                  const SizedBox(height: 20),
                  TextButton(
                    // CLAVE-01: recuperación por correo con backend-login (antes solo decía que la pidiera al docente).
                    onPressed: _loading ? null : _recuperarClave,
                    child: const Text('¿Olvidaste tu contraseña?'),
                  ),
                  const SizedBox(height: 40),
                  const Divider(),
                  const SizedBox(height: 12),
                  Text('Granja Experimental El Carmen · ULEAM',
                      style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
                  Text('En desarrollo',
                      style: TextStyle(fontSize: 11, color: AppColors.textMuted)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}