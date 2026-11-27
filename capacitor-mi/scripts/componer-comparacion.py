#!/usr/bin/env python3
"""Arma las imagenes lado a lado (izquierda: la app de iPhone de hoy, derecha: la de Capacitor) y compare.html a partir de las capturas de comparar-ios.py.
Uso: componer-comparacion.py <carpeta con <escena>-hoy.png y <escena>-cap.png> <carpeta de salida>   (corre en el box: Pillow, nada pesado)"""
import glob, html, json, os, sys
from PIL import Image, ImageDraw, ImageFont

src, dst = sys.argv[1], sys.argv[2]
os.makedirs(dst, exist_ok=True)
notas = {}
try:
    for e in json.load(open(os.path.join(src, 'escenas.json')))['escenas']: notas[e['escena']] = e.get('nota', '')
except Exception: pass

def fuente(n):
    for p in ('/usr/share/fonts/dejavu-sans-fonts/DejaVuSans.ttf', '/usr/share/fonts/dejavu/DejaVuSans.ttf', '/usr/share/fonts/liberation/LiberationSans-Regular.ttf'):
        if os.path.exists(p): return ImageFont.truetype(p, n)
    return ImageFont.load_default()

escenas = sorted({os.path.basename(p)[:-8] for p in glob.glob(os.path.join(src, '*-hoy.png'))})
filas = []
for e in escenas:
    a, b = os.path.join(src, f'{e}-hoy.png'), os.path.join(src, f'{e}-cap.png')
    if not os.path.exists(b): continue
    ia, ib = Image.open(a).convert('RGB'), Image.open(b).convert('RGB')
    h = max(ia.height, ib.height); gap, top = 40, 70
    lienzo = Image.new('RGB', (ia.width + ib.width + gap, h + top), (245, 245, 247))
    d = ImageDraw.Draw(lienzo); f = fuente(30)
    d.text((10, 16), 'HOY: iphone-mi (WKWebView, 0.3.9)', fill=(20, 20, 20), font=f)
    d.text((ia.width + gap + 10, 16), 'CAPACITOR 8 (capacitor-mi, 0.4.0)', fill=(20, 20, 20), font=f)
    lienzo.paste(ia, (0, top)); lienzo.paste(ib, (ia.width + gap, top))
    lienzo.save(os.path.join(dst, f'{e}.png'), optimize=True)
    filas.append(e)
partes = ['<!doctype html><meta charset="utf-8"><title>Mi Socio Virtual iPhone: hoy contra Capacitor</title>',
          '<style>body{font:16px system-ui,sans-serif;margin:24px auto;max-width:1100px;padding:0 16px}img{max-width:100%;border:1px solid #ccc;border-radius:8px}h2{margin:32px 0 4px}p{color:#555;margin:0 0 8px}</style>',
          '<h1>Mi Socio Virtual para iPhone: la app de hoy (izquierda) y la de Capacitor (derecha)</h1>',
          '<p>Mismo simulador (modelo y iOS), misma direccion, misma hora. Cada imagen tiene a la izquierda iphone-mi (WKWebView puro, 0.3.9) y a la derecha capacitor-mi/ios (Capacitor 8, 0.4.0).</p>']
for e in filas:
    partes.append(f'<h2>{html.escape(e)}</h2><p>{html.escape(notas.get(e, ""))}</p><img src="{html.escape(e)}.png">')
open(os.path.join(dst, 'compare.html'), 'w', encoding='utf-8').write('\n'.join(partes))
print(f'{len(filas)} escenas -> {dst}/compare.html')
