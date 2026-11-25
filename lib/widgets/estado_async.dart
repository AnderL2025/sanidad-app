import '../services/api_client.dart';
import '../theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';

/// Envuelve el patrón repetido de cargando / error / vacío / contenido,
/// para no duplicarlo en cada pantalla que consulta la API.
class EstadoAsync<T> extends StatelessWidget {
  final AsyncSnapshot<T> snapshot;
  final Widget Function(T data) builder;
  final String mensajeVacio;
  final bool Function(T data)? estaVacio;

  const EstadoAsync({
    super.key,
    required this.snapshot,
    required this.builder,
    this.mensajeVacio = 'No hay información disponible.',
    this.estaVacio,
  });

  @override
  Widget build(BuildContext context) {
    if (snapshot.connectionState == ConnectionState.waiting) {
      return const Center(child: Padding(
        padding: EdgeInsets.all(32),
        child: CircularProgressIndicator(),
      ));
    }
    if (snapshot.hasError) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.wifi_off, size: 40, color: Colors.grey),
              const SizedBox(height: 12),
              Text(
                textoErrorConsulta(snapshot.error),
                textAlign: TextAlign.center,
                style: const TextStyle(color: AppColors.danger),
              ),
            ],
          ),
        ),
      );
    }
    final data = snapshot.data as T;
    if (estaVacio != null && estaVacio!(data)) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(mensajeVacio, style: TextStyle(color: AppColors.textMuted)),
        ),
      );
    }
    return builder(data);
  }
}