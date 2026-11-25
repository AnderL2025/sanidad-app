import 'dart:io';
import 'package:material_ui/material_ui.dart';
import '../models/tipo_catalogo.dart';
import '../services/imagen_local.dart';

/// Foto local de una ficha, o un recuadro con el ícono del tipo si no tiene foto.
/// Usa [cacheWidth] para decodificar la imagen al tamaño que se muestra (menos RAM).
class FichaImagen extends StatelessWidget {
  final TipoCatalogo tipo;
  final String codigo;
  final double? ancho;
  final double? alto;
  final double radio;
  final int cacheWidth;

  const FichaImagen({
    super.key,
    required this.tipo,
    required this.codigo,
    this.ancho,
    this.alto,
    this.radio = 12,
    this.cacheWidth = 240,
  });

  @override
  Widget build(BuildContext context) {
    final ruta = ImagenLocal.instance.rutaDe(tipo.tipoApi, codigo);
    final lado = ancho ?? alto ?? 64;
    final placeholder = Container(
      width: ancho,
      height: alto,
      color: tipo.colorSuave,
      alignment: Alignment.center,
      child: Icon(tipo.icon, color: tipo.color, size: lado.isFinite ? lado * 0.42 : 48),
    );
    final contenido = ruta == null
        ? placeholder
        : Image.file(
            File(ruta),
            width: ancho,
            height: alto,
            fit: BoxFit.cover,
            cacheWidth: cacheWidth,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => placeholder,
          );
    return radio <= 0 ? contenido : ClipRRect(borderRadius: BorderRadius.circular(radio), child: contenido);
  }
}
