import 'package:material_ui/material_ui.dart';
import '../models/usuario_sesion.dart';
import '../services/auth_service.dart';
import '../theme/app_theme.dart';
import '../widgets/dialogo_eliminar.dart';

class PerfilScreen extends StatefulWidget {
  const PerfilScreen({super.key});

  @override
  State<PerfilScreen> createState() => _PerfilScreenState();
}

class _PerfilScreenState extends State<PerfilScreen> {
  late final Future<UsuarioSesion?> _usuario = AuthService.instance.obtenerUsuarioActual();

  Future<void> _cerrarSesion() async {
    final seguro = await confirmarAccion(
      context,
      titulo: '¿Cerrar sesión?',
      mensaje: 'Lo pendiente de enviar se conserva.',
      confirmar: 'Cerrar sesión',
      icono: Icons.logout,
    );
    if (seguro) await AuthService.instance.cerrarSesionYVolverALogin();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Perfil')),
      body: FutureBuilder<UsuarioSesion?>(
        future: _usuario,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
          final u = snap.data;
          return ListView(padding: const EdgeInsets.all(24), children: [
            Center(
              child: CircleAvatar(
                radius: 44,
                backgroundColor: AppColors.primary,
                child: Text(u?.iniciales ?? '', style: const TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.w700)),
              ),
            ),
            const SizedBox(height: 16),
            Text(u?.nombreCompleto ?? 'Sin datos de usuario', textAlign: TextAlign.center, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: AppColors.primary)),
            const SizedBox(height: 4),
            if (u != null) Text(u.rolLegible, textAlign: TextAlign.center, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            if (u != null && u.correo.isNotEmpty) Text(u.correo, textAlign: TextAlign.center, style: const TextStyle(fontSize: 13, color: AppColors.textMuted)),
            const SizedBox(height: 32),
            OutlinedButton.icon(onPressed: _cerrarSesion, icon: const Icon(Icons.logout), label: const Text('Cerrar sesión')),
          ]);
        },
      ),
    );
  }
}
