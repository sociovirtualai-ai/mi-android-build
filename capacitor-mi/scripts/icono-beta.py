#!/usr/bin/env python3
"""Genera el icono de la app beta: el icono de la tienda con una banda "BETA" bien visible abajo (cuadrado y sin transparencia: iOS pone las esquinas).
Uso: python3 capacitor-mi/scripts/icono-beta.py   (lee ios/App/App/Assets.xcassets/AppIcon.appiconset/icon-1024.png, escribe ios/App/Beta/icon-1024.png)
Xcode 26 deriva todos los tamanos del 1024 (el .appiconset es de un solo tamano), asi que con este alcanza."""
import os
from PIL import Image, ImageDraw, ImageFont
AQUI = os.path.dirname(os.path.abspath(__file__)); IOS = os.path.join(AQUI, '..', 'ios', 'App')
im = Image.open(os.path.join(IOS, 'App/Assets.xcassets/AppIcon.appiconset/icon-1024.png')).convert('RGB')
W, H = im.size; alto = 300; y0 = H - alto
# el logo se achica y sube para que la banda no lo corte
base = Image.new('RGB', (W, H), (255, 255, 255)); chico = im.resize((int(W * 0.78), int(H * 0.78)), Image.LANCZOS); base.paste(chico, ((W - chico.width) // 2, -10)); im = base
d = ImageDraw.Draw(im)
d.rectangle([0, y0, W, H], fill=(235, 90, 20))            # naranja: se distingue del icono de la tienda a simple vista
d.rectangle([0, y0, W, y0 + 10], fill=(255, 255, 255))     # filete blanco arriba de la banda
fuente = None
for ruta in ('/usr/share/fonts/dejavu-sans-fonts/DejaVuSans-Bold.ttf', '/usr/share/fonts/liberation-sans/LiberationSans-Bold.ttf'):
    if os.path.exists(ruta): fuente = ImageFont.truetype(ruta, 215); break
assert fuente, 'falta una fuente bold'
box = d.textbbox((0, 0), 'BETA', font=fuente)
d.text(((W - (box[2] - box[0])) / 2 - box[0], y0 + (alto - (box[3] - box[1])) / 2 - box[1] + 5), 'BETA', font=fuente, fill=(255, 255, 255))
os.makedirs(os.path.join(IOS, 'Beta'), exist_ok=True)
im.save(os.path.join(IOS, 'Beta/icon-1024.png'), optimize=True)
print('ok', im.size)
