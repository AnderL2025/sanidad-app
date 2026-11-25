import 'package:material_ui/material_ui.dart';
import '../config/sanidad_config.dart';
import '../utils/fecha.dart';

/// Elige un día entre [desde] y hoy (hora de Ecuador): el servidor rechaza fechas futuras
/// y un evento no puede ser anterior a la detección.
class CampoFecha extends StatelessWidget {
  final DateTime valor;
  final DateTime? desde;
  final bool habilitado;
  final ValueChanged<DateTime> onCambio;
  const CampoFecha({super.key, required this.valor, required this.onCambio, this.desde, this.habilitado = true});

  Future<void> _elegir(BuildContext context) async {
    final hoy = hoyEcuador();
    final limite = hoy.subtract(const Duration(days: SanidadConfig.diasAtrasMaximo));
    var primera = desde == null || desde!.isBefore(limite) ? limite : desde!;
    if (primera.isAfter(hoy)) primera = hoy;
    final r = await showDatePicker(
      context: context,
      initialDate: valor.isAfter(hoy) ? hoy : (valor.isBefore(primera) ? primera : valor),
      firstDate: primera,
      lastDate: hoy,
    );
    if (r != null) onCambio(r);
  }

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: habilitado ? () => _elegir(context) : null,
        borderRadius: BorderRadius.circular(12),
        child: InputDecorator(
          decoration: const InputDecoration(prefixIcon: Icon(Icons.calendar_today_outlined)),
          child: Text(fechaCortaDt(valor)),
        ),
      );
}
