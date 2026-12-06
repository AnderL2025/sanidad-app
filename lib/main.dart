import 'package:material_ui/material_ui.dart';
import 'theme/app_theme.dart';
import 'widgets/aviso_datos_locales.dart';
import 'screens/cambiar_clave_screen.dart';
import 'screens/home_screen.dart';
import 'screens/login_screen.dart';
import 'services/auth_service.dart';
import 'services/cliente_http.dart';

/// Permite volver al login desde cualquier punto (p. ej. cuando la sesión caduca).
final GlobalKey<NavigatorState> navegadorGlobal = GlobalKey<NavigatorState>();

void main() {
  runApp(const SanidadApp());
}

class SanidadApp extends StatefulWidget {
  const SanidadApp({super.key});

  @override
  State<SanidadApp> createState() => _SanidadAppState();
}

class _SanidadAppState extends State<SanidadApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    ClienteHttp.cerrar();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState estado) {
    if (estado == AppLifecycleState.detached) ClienteHttp.cerrar();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'AgroGestión · Sanidad',
      navigatorKey: navegadorGlobal,
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      // A11Y-02: la app es solo en español; sin esto TalkBack y los textos de Material (Aceptar, calendario) salían en inglés.
      locale: const Locale('es', 'EC'),
      supportedLocales: const [Locale('es', 'EC'), Locale('es')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      builder: (context, hijo) => Column(children: [
        Expanded(child: hijo ?? const SizedBox.shrink()),
        const AvisoDatosLocales(),
      ]),
      home: const _Arranque(),
    );
  }
}

/// Si ya hay una sesión guardada entra directo; si no, muestra el login. Con una contraseña
/// temporal no se entra hasta cambiarla (el ERP respondería 403).
class _Arranque extends StatelessWidget {
  const _Arranque();

  Future<Widget> _inicio() async {
    if (!await AuthService.instance.haySesionActiva()) return const LoginScreen();
    return await AuthService.instance.debeCambiarClave() ? const CambiarClaveScreen() : const HomeScreen();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Widget>(
      future: _inicio(),
      builder: (context, snap) => snap.data ?? const Scaffold(body: Center(child: CircularProgressIndicator())),
    );
  }
}
