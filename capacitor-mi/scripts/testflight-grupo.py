#!/usr/bin/env python3
"""testflight-grupo.py verificar · mira por la API de App Store Connect que el grupo interno "Equipo Socio Virtual" de las dos apps (Mi Socio B y Mi Socio Virtual) tenga acceso a todos los builds (cada build nuevo le llega solo)
y a Tiago adentro. Solo lectura. Sale con 1 y dice que falta si no. Lo usa prueba-ios-actualizar.sh (ver ../TESTFLIGHT-PRUEBA.md). La llave sale de ~/.config/apple/appstoreconnect/config.json y nunca se imprime."""
import base64, json, os, sys, time, urllib.error, urllib.request
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec
from cryptography.hazmat.primitives.asymmetric.utils import decode_dss_signature

APPS = {'Mi Socio B': '6845690865', 'Mi Socio Virtual': '6838723464'}; GRUPO = 'Equipo Socio Virtual'; TESTER = ('Tiago', 'Salco')
C = json.load(open(os.path.expanduser('~/.config/apple/appstoreconnect/config.json')))
b64 = lambda b: base64.urlsafe_b64encode(b).rstrip(b'=').decode()

def token():
    key = serialization.load_pem_private_key(open(C['key_file'], 'rb').read(), password=None)
    now = int(time.time())
    msg = (b64(json.dumps({'alg': 'ES256', 'kid': C['key_id'], 'typ': 'JWT'}).encode()) + '.' + b64(json.dumps({'iss': C['issuer_id'], 'iat': now, 'exp': now + 1100, 'aud': 'appstoreconnect-v1'}).encode())).encode()
    r, s = decode_dss_signature(key.sign(msg, ec.ECDSA(hashes.SHA256())))
    return msg.decode() + '.' + b64(r.to_bytes(32, 'big') + s.to_bytes(32, 'big'))

def get(ruta):
    req = urllib.request.Request('https://api.appstoreconnect.apple.com' + ruta, headers={'Authorization': 'Bearer ' + token()})
    with urllib.request.urlopen(req, timeout=60) as r: return json.loads(r.read() or b'{}')

def verificar():
    mal = 0
    for nombre, app in APPS.items():
        g = next((x for x in get(f'/v1/apps/{app}/betaGroups?limit=50').get('data', []) if x['attributes']['name'] == GRUPO), None)
        if not g: print(f'{nombre}: falta el grupo "{GRUPO}"'); mal = 1; continue
        if not (g['attributes'].get('isInternalGroup') and g['attributes'].get('hasAccessToAllBuilds')): print(f'{nombre}: el grupo "{GRUPO}" no es interno con acceso a todos los builds'); mal = 1; continue
        ts = get(f"/v1/betaGroups/{g['id']}/betaTesters?limit=50").get('data', [])
        t = next((x for x in ts if (x['attributes'].get('firstName'), x['attributes'].get('lastName')) == TESTER), None)
        if not t: print(f'{nombre}: Tiago no esta en el grupo'); mal = 1; continue
        print(f"{nombre}: ok, grupo interno con acceso a todos los builds; Tiago adentro ({t['attributes'].get('state')})")
    return mal

if __name__ == '__main__':
    sys.exit(verificar() if sys.argv[1:] == ['verificar'] else (print(__doc__) or 2))
