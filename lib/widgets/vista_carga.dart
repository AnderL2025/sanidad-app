import 'package:material_ui/material_ui.dart';

import '../services/carga_local_primero.dart';

/// LENT-01: pinta una [CargaLocalPrimero]. La rueda de carga solo sale si aún no hay nada que mostrar; con datos
/// (los guardados o los anteriores, al recargar) se muestran y una barra fina arriba indica que se están completando.
class VistaCarga<T> extends StatelessWidget {
  const VistaCarga({super.key, required this.carga, required this.datos, required this.error});

  final CargaLocalPrimero<T> carga;
  final Widget Function(T datos) datos;
  final Widget Function(Object? error) error;

  @override
  Widget build(BuildContext context) => StreamBuilder<T>(
        stream: carga.stream,
        builder: (context, s) {
          if (s.hasData) {
            final actualizando = s.connectionState != ConnectionState.done;
            return Column(children: [
              if (actualizando) const LinearProgressIndicator(minHeight: 2, semanticsLabel: 'Actualizando'),
              Expanded(child: datos(s.data as T)),
            ]);
          }
          if (s.hasError && s.connectionState == ConnectionState.done) return error(s.error);
          return const Center(child: CircularProgressIndicator());
        },
      );
}
