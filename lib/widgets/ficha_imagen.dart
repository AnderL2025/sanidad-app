import 'dart:io';
import 'package:material_ui/material_ui.dart';
import '../models/tipo_catalogo.dart';
import '../services/imagen_local.dart';

/// Imagen oficial de una ficha del catálogo (la que puso el docente o el administrador), o un recuadro con el ícono del
/// tipo si no tiene. Se pide al servidor con la sesión y queda en caché en el teléfono; sin red se ve esa copia.
/// Usa [cacheWidth] para decodificar la imagen al tamaño que se muestra (menos RAM).
class FichaImagen extends StatefulWidget {
  final TipoCatalogo tipo;
  final String? imagenUrl;
  final double? ancho;
  final double? alto;
  final double radio;
  final int cacheWidth;

  const FichaImagen({
    super.key,
    required this.tipo,
    required this.imagenUrl,
    this.ancho,
    this.alto,
    this.radio = 12,
    this.cacheWidth = 240,
  });

  @override
  State<FichaImagen> createState() => _FichaImagenState();
}

class _FichaImagenState extends State<FichaImagen> {
  String? _pedida;
  String? _bajada;

  @override
  void initState() {
    super.initState();
    _pedir();
  }

  @override
  void didUpdateWidget(FichaImagen anterior) {
    super.didUpdateWidget(anterior);
    if (anterior.imagenUrl != widget.imagenUrl) _pedir();
  }

  void _pedir() {
    final url = widget.imagenUrl;
    _pedida = url;
    _bajada = null;
    if (url == null || ImagenLocal.instance.rutaExacta(url) != null) return;
    ImagenLocal.instance.obtener(url).then((ruta) {
      if (mounted && _pedida == url && ruta != null) setState(() => _bajada = ruta);
    });
  }

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final img = ImagenLocal.instance;
    // La oficial gana: primero la copia exacta, luego la recién bajada y, mientras tanto o sin red, la última de esa ficha.
    final ruta = w.imagenUrl == null ? null : img.rutaExacta(w.imagenUrl) ?? _bajada ?? img.rutaDeRespaldo(w.imagenUrl);
    final lado = w.ancho ?? w.alto ?? 64;
    final placeholder = Container(
      width: w.ancho,
      height: w.alto,
      color: w.tipo.colorSuave,
      alignment: Alignment.center,
      child: Icon(w.tipo.icon, color: w.tipo.color, size: lado.isFinite ? lado * 0.42 : 48),
    );
    final contenido = ruta == null
        ? placeholder
        : Image.file(
            File(ruta),
            width: w.ancho,
            height: w.alto,
            fit: BoxFit.cover,
            cacheWidth: w.cacheWidth,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => placeholder,
          );
    return w.radio <= 0 ? contenido : ClipRRect(borderRadius: BorderRadius.circular(w.radio), child: contenido);
  }
}
