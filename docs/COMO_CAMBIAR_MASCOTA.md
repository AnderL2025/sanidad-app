# Cómo cambiar la imagen de Anona

Anona usa dos imágenes WebP **con transparencia real** en `assets/anona/`:

| Archivo | Dónde se ve | Tamaño recomendado |
|---|---|---|
| `anona_cuerpo.webp` | Bienvenida del chat (grande y animada) | unos 600–720 px de alto, ≤ 60 KB |
| `anona_avatar.webp` | Cabecera del chat y junto a cada respuesta (pequeña y fija) | cuadrada, 192 × 192 px, ≤ 15 KB |

Las rutas están en `lib/config/asistente.dart` (`AsistenteConfig.imagen` y `AsistenteConfig.avatar`). El nombre «Anona»
también está ahí; en el backend, en `reglas/ajustes/identidad.json`.

## Pasos

1. Exporte la imagen como **PNG con fondo transparente** (no JPG: el JPG no tiene transparencia y el «cuadriculado»
   queda pegado como dibujo).
2. Conviértala a WebP con transparencia, por ejemplo con `cwebp -q 80 -alpha_q 90 entrada.png -o anona_cuerpo.webp`
   o desde https://squoosh.app (formato WebP, calidad ~80). Para el avatar recorte la cara en un cuadrado.
3. Reemplace los archivos en `assets/anona/` con el **mismo nombre** (o cambie las rutas en `asistente.dart`).
4. Corra `flutter test test/anona_mascota_test.dart`: verifica que sean WebP con canal alfa y que no pasen de 60 KB.

Para agregar más poses (por ejemplo `pensando.webp`), guárdelas en la misma carpeta y agregue su ruta en
`asistente.dart`; hoy la app usa una sola imagen y diferencia los estados con movimiento.

## Si solo tiene un JPG con el cuadriculado

`tool/recortar_mascota.py` (Python 3 con Pillow, NumPy y SciPy) quita un cuadriculado gris/blanco desde los bordes y
guarda un WebP con transparencia, más una imagen de revisión sobre fondo oscuro y verde. Se corre una vez, fuera de la app:

```
python tool/recortar_mascota.py "assets/Anona Cuerpo.jpg" assets/anona/anona_cuerpo.webp revision.png 720
```

Revise `revision.png` antes de usar el resultado: si quedan bordes manchados, lo correcto es pedir el PNG transparente.
