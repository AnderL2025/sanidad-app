"""Recorte de una sola vez: quita el cuadriculado pegado como píxeles en 'Anona Cuerpo.jpg' y guarda WebP con alfa.

Uso: python -I recortar_anona.py <entrada.jpg> <salida.webp> <salida_revision.png> [alto_px]
- El fondo es gris neutro (saturación <= ~5, brillo >= ~170). Se marca como fondo todo píxel neutro y claro CONECTADO al
  borde (relleno desde los bordes), así no se borran blancos internos (ojos, dientes, pantalla de la tableta).
- Borde: se recorta 1 px hacia adentro, se suaviza el alfa y los píxeles semitransparentes toman el color del píxel opaco
  más cercano (sin halo gris).
"""
import sys
import numpy as np
from PIL import Image, ImageFilter
from scipy import ndimage

entrada, salida, revision = sys.argv[1:4]
alto = int(sys.argv[4]) if len(sys.argv) > 4 else 720

im = np.asarray(Image.open(entrada).convert('RGB')).astype(np.int16)
mx, mn = im.max(2), im.min(2)
sat = mx - mn
neutro_claro = (sat <= 14) & (mx >= 150)

# Componentes neutras claras que tocan el borde = fondo.
etq, n = ndimage.label(neutro_claro)
bordes = np.unique(np.concatenate([etq[0], etq[-1], etq[:, 0], etq[:, -1]]))
fondo = np.isin(etq, bordes[bordes > 0])
# Restos sueltos del cuadriculado (islas de primer plano pequeñas) también son fondo.
fg = ~fondo
fg = ndimage.binary_opening(fg, iterations=1)
etq2, n2 = ndimage.label(fg)
tam = ndimage.sum(fg, etq2, range(1, n2 + 1))
grande = 1 + int(np.argmax(tam))
# Se queda el personaje (la componente mayor) y cualquier componente grande pegada (hoja, tableta).
conservar = [i + 1 for i, t in enumerate(tam) if t >= 0.002 * fg.size]
fg = np.isin(etq2, conservar)
fg = ndimage.binary_fill_holes(fg)  # huecos internos (ej. entre brazo y cuerpo NO: se revisan abajo)

# Huecos que sí son fondo (entre brazo y cuerpo): neutros claros dentro del contorno con área grande.
huecos = fg & neutro_claro
etq3, n3 = ndimage.label(huecos)
if n3:
    t3 = ndimage.sum(huecos, etq3, range(1, n3 + 1))
    # Un hueco neutro grande y con textura de cuadriculado (dos tonos) se considera fondo.
    for i, t in enumerate(t3):
        if t < 400:
            continue
        zona = etq3 == i + 1
        tonos = im[zona].max(1)
        if (tonos < 200).mean() > 0.2 and (tonos > 230).mean() > 0.2:
            fg[zona] = False

# Restos encerrados en entrantes de la silueta (entre dedos, bajo el cuerpo): neutros claros (umbral más tolerante por
# el JPG) pequeños y a <= 4 px del fondo exterior. Ojos, dientes y pantalla están lejos del borde y no se tocan.
cerca = ndimage.binary_dilation(~fg, iterations=4)
tolerante = (sat <= 28) & (mx >= 150) & fg
etq4, n4 = ndimage.label(tolerante)
if n4:
    t4 = ndimage.sum(tolerante, etq4, range(1, n4 + 1))
    toca = ndimage.maximum(cerca, etq4, range(1, n4 + 1))
    quitar = [i + 1 for i in range(n4) if t4[i] < 600 and toca[i]]
    fg[np.isin(etq4, quitar)] = False
    print('restos quitados:', len(quitar))

# Alfa suave: 1 px hacia adentro + desenfoque leve.
fg_in = ndimage.binary_erosion(fg, iterations=1)
alfa = Image.fromarray((fg_in * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(0.9))
alfa = np.asarray(alfa).astype(np.float32) / 255.0
alfa[~ndimage.binary_dilation(fg_in, iterations=2)] = 0

# Descontaminar: los píxeles no del todo opacos toman el color del opaco más cercano.
opaco = alfa >= 0.98
_, (iy, ix) = ndimage.distance_transform_edt(~opaco, return_indices=True)
rgb = im.copy()
semi = (~opaco) & (alfa > 0)
rgb[semi] = im[iy[semi], ix[semi]]

rgba = np.dstack([rgb.clip(0, 255).astype(np.uint8), (alfa * 255).round().astype(np.uint8)])
ys, xs = np.nonzero(rgba[..., 3] > 0)
marg = 6
y0, y1 = max(0, ys.min() - marg), min(rgba.shape[0], ys.max() + marg)
x0, x1 = max(0, xs.min() - marg), min(rgba.shape[1], xs.max() + marg)
rec = Image.fromarray(rgba[y0:y1, x0:x1])
if rec.height > alto:
    rec = rec.resize((round(rec.width * alto / rec.height), alto), Image.LANCZOS)

for q in (82, 78, 74, 70, 65, 60, 55):
    rec.save(salida, 'WEBP', quality=q, alpha_quality=90, method=6)
    import os
    kb = os.path.getsize(salida) / 1024
    if kb <= 60:
        break
print(f'recorte {rec.width}x{rec.height}, calidad {q}, {kb:.1f} KB')

# Imagen de revisión: sobre fondo oscuro y sobre fondo verde suave (los halos se notan ahí).
w, h = rec.size
rev = Image.new('RGB', (w * 2 + 30, h + 20), (255, 255, 255))
for k, color in enumerate([(30, 30, 30), (232, 245, 233)]):
    fondo_rev = Image.new('RGBA', (w, h), color + (255,))
    fondo_rev.alpha_composite(Image.open(salida).convert('RGBA'))
    rev.paste(fondo_rev.convert('RGB'), (10 + k * (w + 10), 10))
rev.save(revision)
