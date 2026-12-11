#!/usr/bin/env python3
"""Valida los packs de stickers de capacitor-mi/stickers/ contra los topes de WhatsApp (repo oficial WhatsApp/stickers).
Uso: python3 capacitor-mi/scripts/stickers-validar.py [carpeta]   (sale 1 si algo no cumple; necesita Pillow)
Topes: 3 a 30 stickers por pack; un pack es todo animado o todo fijo; webp de 512x512; fijo <= 100 KB, animado <= 500 KB y <= 10 s (cuadros de 8 ms o mas);
bandeja png de 96x96 <= 50 KB; 1 a 3 emojis por sticker; identificador [A-Za-z0-9_.-]{1,128}; nombre y publisher <= 128."""
import json, os, re, struct, sys
from PIL import Image

def duraciones_ms(ruta):
    """Duracion de cada cuadro de un webp animado, leida de sus bloques ANMF (Pillow no la da en todas las versiones)."""
    b = open(ruta, 'rb').read(); i, ds = 12, []
    while i + 8 <= len(b):
        t, n = b[i:i + 4], struct.unpack('<I', b[i + 4:i + 8])[0]
        if t == b'ANMF': ds.append(int.from_bytes(b[i + 8 + 12:i + 8 + 15], 'little'))
        i += 8 + n + (n & 1)
    return ds

AQUI = os.path.dirname(os.path.abspath(__file__))
RAIZ = sys.argv[1] if len(sys.argv) > 1 else os.path.join(AQUI, '..', 'stickers')
KB = 1024
errores, filas = [], []

def falla(m): errores.append(m)

cat = json.load(open(os.path.join(RAIZ, 'stickers.json'), encoding='utf-8'))
if not cat.get('publisher') or len(cat['publisher']) > 128: falla('publisher vacio o de mas de 128')
ids = set()
for pk in cat['sticker_packs']:
    pid, d = pk['identifier'], os.path.join(RAIZ, pk['identifier'])
    if not re.fullmatch(r'[A-Za-z0-9_.-]{1,128}', pid): falla(f'{pid}: identificador invalido')
    if pid in ids: falla(f'{pid}: identificador repetido')
    ids.add(pid)
    if not pk.get('name') or len(pk['name']) > 128: falla(f'{pid}: nombre vacio o de mas de 128')
    n = len(pk['stickers'])
    if not 3 <= n <= 30: falla(f'{pid}: {n} stickers (tiene que haber de 3 a 30)')
    anim = bool(pk['animated_sticker_pack'])
    tray = os.path.join(d, pk['tray_image_file'])
    ti = Image.open(tray)
    if ti.format != 'PNG' or ti.size != (96, 96): falla(f'{pid}: bandeja {ti.format} {ti.size} (tiene que ser PNG 96x96)')
    if os.path.getsize(tray) > 50 * KB: falla(f'{pid}: bandeja de {os.path.getsize(tray)} bytes (tope 50 KB)')
    mayor, tot = 0, 0
    for s in pk['stickers']:
        f = os.path.join(d, s['image_file']); tam = os.path.getsize(f); tot += tam; mayor = max(mayor, tam)
        im = Image.open(f)
        animado = getattr(im, 'is_animated', False)
        ds = duraciones_ms(f) if animado else []
        dur, minc = sum(ds), (min(ds) if ds else None)
        if animado and len(ds) != im.n_frames: falla(f'{pid}/{s["image_file"]}: no pude leer la duracion de todos los cuadros')
        tope = 500 * KB if anim else 100 * KB
        if im.format != 'WEBP': falla(f'{pid}/{s["image_file"]}: formato {im.format} (tiene que ser WEBP)')
        if im.size != (512, 512): falla(f'{pid}/{s["image_file"]}: {im.size} (tiene que ser 512x512)')
        if tam > tope: falla(f'{pid}/{s["image_file"]}: {tam} bytes (tope {tope // KB} KB)')
        if animado != anim: falla(f'{pid}/{s["image_file"]}: {"animado" if animado else "fijo"} dentro de un pack {"animado" if anim else "fijo"}')
        if animado and dur > 10000: falla(f'{pid}/{s["image_file"]}: dura {dur} ms (tope 10000)')
        if animado and minc is not None and minc < 8: falla(f'{pid}/{s["image_file"]}: cuadro de {minc} ms (minimo 8)')
        if not 1 <= len(s['emojis']) <= 3: falla(f'{pid}/{s["image_file"]}: {len(s["emojis"])} emojis (de 1 a 3)')
    en_disco = {x for x in os.listdir(d) if x.endswith('.webp')}
    if en_disco != {s['image_file'] for s in pk['stickers']}: falla(f'{pid}: archivos webp y stickers.json no coinciden')
    filas.append((pid, pk['name'], n, 'animado' if anim else 'fijo', mayor // KB, tot // KB, os.path.getsize(tray)))

print(f'{"pack":<14}{"nombre":<36}{"cant":>5} {"tipo":<8}{"mayor KB":>9}{"total KB":>9}{"bandeja B":>10}')
for f in filas: print(f'{f[0]:<14}{f[1]:<36}{f[2]:>5} {f[3]:<8}{f[4]:>9}{f[5]:>9}{f[6]:>10}')
if errores:
    print('\nNO CUMPLE:'); [print(' -', e) for e in errores]; sys.exit(1)
print(f'\nOK: {len(filas)} packs, {sum(f[2] for f in filas)} stickers, todos dentro de los topes')
