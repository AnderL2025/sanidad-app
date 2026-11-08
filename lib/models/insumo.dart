/// Insumo del ERP (GET /agronomia/insumos). Sanidad solo lo lee.
class Insumo {
  const Insumo({required this.id, required this.nombre, this.unidad = '', this.stock, this.estado = 'ACTIVO'});

  final int id;
  final String nombre;
  final String unidad; // unidad del stock, p. ej. L o kg
  final double? stock;
  final String estado;

  bool get activo => estado.toUpperCase() == 'ACTIVO';

  factory Insumo.fromJson(Map<String, dynamic> j) => Insumo(
        id: (j['id'] as num).toInt(),
        nombre: (j['nombre'] ?? '').toString(),
        unidad: (j['unidad'] ?? '').toString(),
        stock: double.tryParse((j['stock_actual'] ?? j['stock'])?.toString() ?? ''),
        estado: (j['estado'] ?? 'ACTIVO').toString(),
      );
}
