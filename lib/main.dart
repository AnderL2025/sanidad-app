import 'package:flutter/material.dart';
import 'theme/app_theme.dart';
import 'screens/home_screen.dart';
import 'screens/login_screen.dart';
import 'services/auth_service.dart';

/// Permite volver al login desde cualquier punto (p. ej. cuando la sesión caduca).
final GlobalKey<NavigatorState> navegadorGlobal = GlobalKey<NavigatorState>();

void main() {
  runApp(const SanidadApp());
}

class SanidadApp extends StatelessWidget {
  const SanidadApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'AgroGestión · Sanidad',
      navigatorKey: navegadorGlobal,
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      home: const _Arranque(),
    );
  }
}

/// Si ya hay una sesión guardada entra directo; si no, muestra el login.
class _Arranque extends StatelessWidget {
  const _Arranque();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<bool>(
      future: AuthService.instance.haySesionActiva(),
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Scaffold(body: Center(child: CircularProgressIndicator()));
        }
        return snap.data == true ? const HomeScreen() : const LoginScreen();
      },
    );
  }
}
