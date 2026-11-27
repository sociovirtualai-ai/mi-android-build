#!/usr/bin/env python3
"""Compara lado a lado, en el simulador de iOS, la app de iPhone de hoy (iphone-mi, WKWebView puro) y la de Capacitor (capacitor-mi/ios), T-348.
Corre en una Mac con Xcode (Codemagic, ci/codemagic-ios.yaml). Crea DOS simuladores propios (nunca abre Simulator.app), instala una app en cada uno (los dos .app llevan el mismo
bundle id ai.sociovirtual.mi.iphone), abre la MISMA direccion en los dos con `-SVOrigen` (solo Debug) y saca la misma captura de cada uno.
Uso: comparar-ios.py --hoy <SocioVirtual.app de iphone-mi> --cap <SocioVirtual.app de capacitor-mi> --prueba <carpeta con las paginas de prueba> --salida <carpeta>
Deja <salida>/<escena>-hoy.png y <escena>-cap.png, puente-hoy.json y puente-cap.json (lo que la web ve de la cascara), diag-<tag>-*.json (Debug) y escenas.json.
No usa ninguna clave ni cuenta. Lo que un simulador no puede mostrar (push real por APNs, Face ID real) no se prueba aca."""
import argparse, http.server, json, os, re, shutil, socketserver, subprocess, sys, threading, time
from urllib.parse import parse_qs, urlparse

BID = 'ai.sociovirtual.mi.iphone'
WEB = 'https://mi.sociovirtual.ai/tiago/?demo'
TAGS = ('hoy', 'cap')

def sh(*a, check=True):
    r = subprocess.run(list(a), capture_output=True, text=True)
    if check and r.returncode != 0:
        raise RuntimeError(f"{' '.join(a)} -> {r.returncode}: {r.stderr.strip()[:400]}")
    return r.stdout.strip()

def log(m): print(f'[comparar] {m}', flush=True)

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--hoy', required=True); ap.add_argument('--cap', required=True)
    ap.add_argument('--prueba', required=True); ap.add_argument('--salida', required=True)
    ap.add_argument('--franja', help='carpeta ios/ui-pruebas: en vez de las escenas, una prueba de interfaz (XCUITest) saca Inicio, Conversaciones y el chat con scroll de 300 px en cada app')
    ap.add_argument('--solo-puente', action='store_true', help='solo la escena de lo que la web ve de la cascara (user agent y window.svIphone)')
    a = ap.parse_args()
    salida = os.path.abspath(a.salida); os.makedirs(salida, exist_ok=True)
    apps = {'hoy': os.path.abspath(a.hoy), 'cap': os.path.abspath(a.cap)}
    for t in TAGS:
        if not os.path.isdir(apps[t]): sys.exit(f'falta {apps[t]}')

    # servidor local de paginas de prueba: carga-lenta.html tarda 4 s; POST /dump?tag=... guarda lo que la web ve de la cascara
    class H(http.server.SimpleHTTPRequestHandler):
        def __init__(self, *x, **k): super().__init__(*x, directory=os.path.abspath(a.prueba), **k)
        def do_GET(self):
            if self.path.startswith('/carga-lenta.html'): time.sleep(4)
            super().do_GET()
        def do_POST(self):
            n = int(self.headers.get('Content-Length', 0)); cuerpo = self.rfile.read(n)
            tag = parse_qs(urlparse(self.path).query).get('tag', ['x'])[0]
            tag = re.sub(r'[^a-z]', '', tag)
            open(os.path.join(salida, f'puente-{tag}.json'), 'wb').write(cuerpo)
            self.send_response(204); self.end_headers()
        def log_message(self, *x): pass
    socketserver.ThreadingTCPServer.allow_reuse_address = True
    srv = socketserver.ThreadingTCPServer(('127.0.0.1', 0), H); port = srv.server_address[1]
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    LOCAL = f'http://127.0.0.1:{port}'

    rt = json.loads(sh('xcrun', 'simctl', 'list', 'runtimes', '-j'))['runtimes']
    rt = sorted([x for x in rt if x.get('isAvailable') and x['identifier'].split('.')[-1].startswith('iOS')], key=lambda x: [int(p) for p in x['version'].split('.')])[-1]
    tipos = [x for x in json.loads(sh('xcrun', 'simctl', 'list', 'devicetypes', '-j'))['devicetypes'] if 'iPhone' in x['name'] and x['name'].endswith(' Pro')]
    tipo = sorted(tipos, key=lambda x: int(re.search(r'\d+', x['name']).group()))[-1]
    log(f"runtime {rt['name']} ({rt['version']}) · modelo {tipo['name']}")
    U = {t: sh('xcrun', 'simctl', 'create', f'sv-cmp-{t}-{os.getpid()}', tipo['identifier'], rt['identifier']) for t in TAGS}
    escenas = []
    try:
        for t in TAGS: sh('xcrun', 'simctl', 'boot', U[t])
        for t in TAGS: sh('xcrun', 'simctl', 'bootstatus', U[t], '-b')
        for t in TAGS: sh('xcrun', 'simctl', 'install', U[t], apps[t])
        for t in TAGS: sh('xcrun', 'simctl', 'ui', U[t], 'appearance', 'light')

        def abrir(url, *extra):
            for t in TAGS: sh('xcrun', 'simctl', 'terminate', U[t], BID, check=False)
            for t in TAGS: sh('xcrun', 'simctl', 'launch', U[t], BID, '-SVOrigen', url.replace('TAG', t), *extra)

        def foto(nombre, nota=''):
            for t in TAGS: sh('xcrun', 'simctl', 'io', U[t], 'screenshot', os.path.join(salida, f'{nombre}-{t}.png'))
            escenas.append({'escena': nombre, 'nota': nota}); log(f'captura {nombre}')

        def ambos(*cmd_tail):
            for t in TAGS: sh(*(c.replace('UDID', U[t]) for c in cmd_tail), check=False)

        if a.franja:
            proy = os.path.abspath(a.franja)
            sh('xcodegen', 'generate', '--spec', os.path.join(proy, 'project.yml'), '--quiet')
            for t in TAGS:
                r = subprocess.run(['xcodebuild', 'test', '-project', os.path.join(proy, 'ComparaUITests.xcodeproj'), '-scheme', 'ComparaUITests', '-destination', f'id={U[t]}',
                                    '-derivedDataPath', os.path.join(proy, 'build'), 'CODE_SIGNING_ALLOWED=NO'],
                                   capture_output=True, text=True, env={**os.environ, 'TEST_RUNNER_SV_SALIDA': salida, 'TEST_RUNNER_SV_TAG': t, 'TEST_RUNNER_SV_URL': WEB})
                open(os.path.join(salida, f'xcuitest-{t}.log'), 'w').write(r.stdout[-20000:] + '\n' + r.stderr[-4000:])
                log(f'xcuitest {t}: codigo {r.returncode}')
                sh('xcrun', 'simctl', 'terminate', U[t], BID, check=False)
            return
        if a.solo_puente:
            abrir(f'{LOCAL}/puente.html?tag=TAG'); time.sleep(9); foto('08-puente-lo-que-ve-la-web', 'window.svIphone, messageHandler y user agent'); return
        # 1) arranque con el logo de carga: una pagina que tarda 4 s (siempre se ve el logo) y la web real recien lanzada
        abrir(f'{LOCAL}/carga-lenta.html'); time.sleep(2); foto('01-arranque-logo-de-carga', 'pagina local lenta (4 s): el logo nativo late hasta que la web pinta')
        # 2) Inicio con la barra nativa Liquid Glass (la web real con datos de ejemplo), y de paso el diagnostico de Debug (user agent, area segura)
        abrir(f'{WEB}#/inicio', '-SVDiagnostico', '1'); time.sleep(1.2); foto('02-arranque-web-real', 'la web real recien lanzada, a 1 s')
        time.sleep(26); foto('03-inicio-barra-nativa', f'{WEB}#/inicio')
        # 3) conversaciones y el chat del Operante
        abrir(f'{WEB}#/conversaciones'); time.sleep(24); foto('04-conversaciones', f'{WEB}#/conversaciones')
        abrir(f'{WEB}#/operante'); time.sleep(24); foto('05-chat-del-operante', f'{WEB}#/operante (la barra se esconde dentro del chat)')
        # 4) la hoja de seguridad (Face ID al entrar) en la segunda entrada: primero Ajustes en la primera entrada, despues se cierra y se vuelve a abrir
        abrir(f'{WEB}#/inicio/config'); time.sleep(24); foto('06-ajustes-primera-entrada', f'{WEB}#/inicio/config')
        abrir(f'{WEB}#/inicio/config'); time.sleep(24); foto('07-ajustes-segunda-entrada', 'segunda entrada: aca aparece la hoja de seguridad si la web la pide')
        # 5) lo que la web ve de la cascara, con el user agent (pagina de prueba que lo vuelca)
        abrir(f'{LOCAL}/puente.html?tag=TAG'); time.sleep(9); foto('08-puente-lo-que-ve-la-web', 'window.svIphone, messageHandler y user agent')
        # 6) barra nativa con una pagina de prueba (claro y oscuro) y Face ID del sistema
        for modo in ('light', 'dark'):
            ambos('xcrun', 'simctl', 'ui', 'UDID', 'appearance', modo)
            abrir(f'{LOCAL}/barra-faceid.html'); time.sleep(12); foto(f"09-barra-{'claro' if modo == 'light' else 'oscuro'}", 'pagina de prueba: barra con el isotipo al centro')
        ambos('xcrun', 'simctl', 'ui', 'UDID', 'appearance', 'light')
        abrir(f'{LOCAL}/barra-faceid.html?faceid=1'); time.sleep(10); foto('10-faceid-sin-inscribir', 'sin Face ID inscripto: cae al codigo o dice no-disponible')
        ambos('xcrun', 'simctl', 'spawn', 'UDID', 'notifyutil', '-s', 'com.apple.BiometricKit.enrollmentChanged', '1')
        ambos('xcrun', 'simctl', 'spawn', 'UDID', 'notifyutil', '-p', 'com.apple.BiometricKit.enrollmentChanged')
        abrir(f'{LOCAL}/barra-faceid.html?faceid=1'); time.sleep(6); foto('11-faceid-pidiendo', 'Face ID inscripto y el pedido en pantalla')
        ambos('xcrun', 'simctl', 'spawn', 'UDID', 'notifyutil', '-p', 'com.apple.BiometricKit_Sim.pearl.match'); time.sleep(4)
        foto('12-faceid-con-rostro', 'con un rostro que coincide: resultado ok')
        # 7) latido y "te escribieron" del logo del Operante en la barra
        for e in ('latido', 'mensaje'):
            abrir(f'{LOCAL}/barra-estados.html?e={e}'); time.sleep(12)
            for i in (1, 2, 3):
                foto(f'13-logo-{e}-{i}', f'logo del Operante en estado {e}'); time.sleep(0.25)
        # 8) Live Activity en la isla (modelo Pro): con la app al frente, con Safari al frente (la isla muestra la actividad) y al contestar
        abrir(f'{LOCAL}/actividad.html'); time.sleep(12); foto('14-actividad-en-la-app', 'pensando, con la app al frente (la isla no muestra la propia)')
        for t in TAGS: sh('xcrun', 'simctl', 'launch', U[t], 'com.apple.mobilesafari')
        time.sleep(6); foto('15-actividad-isla-pensando', 'la app en segundo plano: la isla con "esta pensando"')
        abrir(f'{LOCAL}/actividad.html?listo=7'); time.sleep(5)
        for t in TAGS: sh('xcrun', 'simctl', 'launch', U[t], 'com.apple.mobilesafari')
        time.sleep(6); foto('16-actividad-isla-contesto', 'contesto: la tilde con OK')
        # 9) diagnostico de Debug de la escena 2 (user agent, area segura, tema): se lee del contenedor de cada app
        for t in TAGS:
            try:
                cont = sh('xcrun', 'simctl', 'get_app_container', U[t], BID, 'data')
                d = os.path.join(cont, 'Documents')
                for f in sorted(os.listdir(d)):
                    if f.startswith('diagnostico') and f.endswith('.json'): shutil.copy(os.path.join(d, f), os.path.join(salida, f'diag-{t}-{f}'))
            except Exception as ex: log(f'sin diagnostico de {t}: {ex}')
        info = {'runtime': rt['name'], 'version': rt['version'], 'modelo': tipo['name'], 'escenas': escenas}
        json.dump(info, open(os.path.join(salida, 'escenas.json'), 'w'), indent=1, ensure_ascii=False)
    finally:
        for t in TAGS:
            sh('xcrun', 'simctl', 'shutdown', U[t], check=False); sh('xcrun', 'simctl', 'delete', U[t], check=False)
        srv.shutdown()
        if escenas and not os.path.exists(os.path.join(salida, 'escenas.json')):
            json.dump({'escenas': escenas, 'incompleto': True}, open(os.path.join(salida, 'escenas.json'), 'w'), indent=1, ensure_ascii=False)

if __name__ == '__main__': main()
