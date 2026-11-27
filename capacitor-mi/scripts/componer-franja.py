#!/usr/bin/env python3
"""Con las capturas de `comparar-ios.py --franja` (a-...-hoy.png / -cap.png): arma la pantalla entera lado a lado y el recorte de los primeros 200 puntos de alto (600 px a 3x)
de cada una, hoy arriba y Capacitor abajo, para ver la franja de arriba (debajo de la Dynamic Island). Uso: componer-franja.py <capturas> <salida>"""
import glob, os, sys
from PIL import Image, ImageDraw, ImageFont
src, dst = sys.argv[1], sys.argv[2]; os.makedirs(dst, exist_ok=True)
def fuente(n):
    for p in ('/usr/share/fonts/dejavu-sans-fonts/DejaVuSans.ttf', '/usr/share/fonts/liberation/LiberationSans-Regular.ttf'):
        if os.path.exists(p): return ImageFont.truetype(p, n)
    return ImageFont.load_default()
f = fuente(28); filas = []
for p in sorted(glob.glob(os.path.join(src, '*-hoy.png'))):
    e = os.path.basename(p)[:-8]; q = os.path.join(src, f'{e}-cap.png')
    if not os.path.exists(q): continue
    a, b = Image.open(p).convert('RGB'), Image.open(q).convert('RGB')
    gap, top = 40, 60
    L = Image.new('RGB', (a.width + b.width + gap, max(a.height, b.height) + top), (245, 245, 247)); d = ImageDraw.Draw(L)
    d.text((10, 14), 'HOY: iphone-mi', fill=(20, 20, 20), font=f); d.text((a.width + gap + 10, 14), 'CAPACITOR 8', fill=(20, 20, 20), font=f)
    L.paste(a, (0, top)); L.paste(b, (a.width + gap, top)); L.save(os.path.join(dst, f'{e}.png'), optimize=True)
    c0, c1 = a.crop((0, 0, a.width, 600)), b.crop((0, 0, b.width, 600))   # 200 pt a 3x
    C = Image.new('RGB', (a.width, 1260 + 2 * 50), (245, 245, 247)); d = ImageDraw.Draw(C)
    d.text((10, 10), f'{e}: HOY (primeros 200 pt, 3x)', fill=(20, 20, 20), font=f); C.paste(c0, (0, 50))
    d.text((10, 670), f'{e}: CAPACITOR (primeros 200 pt, 3x)', fill=(20, 20, 20), font=f); C.paste(c1, (0, 710))
    C.save(os.path.join(dst, f'franja-{e}.png'), optimize=True); filas.append(e)
print(len(filas), 'pares ->', dst)
