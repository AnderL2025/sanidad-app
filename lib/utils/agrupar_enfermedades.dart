import '../models/tipo_afectacion.dart';
import '../widgets/tarjeta_registro.dart';
import 'orden.dart';

/// Todas las detecciones de una misma enfermedad o plaga (por ejemplo en una planta).
class GrupoEnfermedad {
  GrupoEnfermedad(this.clave, this.nombre, this.tipo);
  final String clave;
  final TipoAfectacion tipo;
  final String nombre;
  String? codigo;
  String? cientifico;
  String? nivel;
  final List<ItemHistorial> items = []; // del más reciente al más antiguo
}

/// Agrupa por enfermedad o plaga. Orden: más grave primero (Muy alto → Bajo); a igual nivel,
/// la más frecuente y luego la más reciente. [items] debe venir del más reciente al más antiguo.
List<GrupoEnfermedad> agruparPorEnfermedad(List<ItemHistorial> items) {
  final m = <String, GrupoEnfermedad>{};
  for (final i in items) {
    final k = i.clave;
    final g = m.putIfAbsent(k, () => GrupoEnfermedad(k, i.enfermedad, i.tipo));
    g.codigo ??= i.codigo;
    g.cientifico ??= i.cientifico;
    g.nivel ??= i.nivel;
    g.items.add(i);
  }
  return m.values.toList()
    ..sort((a, b) {
      var c = rangoNivel(a.nivel).compareTo(rangoNivel(b.nivel));
      if (c != 0) return c;
      c = b.items.length.compareTo(a.items.length);
      if (c != 0) return c;
      return (b.items.first.fecha ?? '').compareTo(a.items.first.fecha ?? '');
    });
}
