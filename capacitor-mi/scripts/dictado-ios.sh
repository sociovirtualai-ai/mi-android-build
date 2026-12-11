#!/usr/bin/env bash
# Prueba del dictado dentro de la camara iPhone (Capacitor) en el simulador, en una Mac de Codemagic (T-348, 28-nov). Abre https://mi.sociovirtual.ai/tiago/diag-dictado.html con -SVOrigen (solo Debug);
# esa pagina (ios/prueba/diag-dictado.html) hace POST con cuerpo y graba con MediaRecorder, y avisa cada resultado al nginx del servidor (GET /tiago/diag-r/...). No usa claves ni cuentas.
set -euo pipefail
DEST="${1:-.}"; AQUI="$(cd "$(dirname "$0")/.." && pwd)"
bash "$AQUI/scripts/build-ios.sh" "$DEST" --solo-simulador
mkdir -p "$DEST/capturas" "$DEST/cmp" && ditto -x -k "$DEST/salida/SocioVirtual-simulador.zip" "$DEST/cmp"
BID=ai.sociovirtual.mi.iphone
RT=$(xcrun simctl list runtimes -j | python3 -c "import json,sys,re; r=[x for x in json.load(sys.stdin)['runtimes'] if x.get('isAvailable') and 'iOS' in x['identifier']]; r.sort(key=lambda x:[int(p) for p in x['version'].split('.')]); print(r[-1]['identifier'])")
TIPO=$(xcrun simctl list devicetypes -j | python3 -c "import json,sys,re; r=[x for x in json.load(sys.stdin)['devicetypes'] if 'iPhone' in x['name'] and x['name'].endswith(' Pro')]; r.sort(key=lambda x:int(re.search(r'\d+',x['name']).group())); print(r[-1]['identifier'])")
U=$(xcrun simctl create sv-dictado "$TIPO" "$RT"); xcrun simctl boot "$U"; xcrun simctl bootstatus "$U" -b
xcrun simctl install "$U" "$DEST/cmp/SocioVirtual.app"
xcrun simctl privacy "$U" grant microphone "$BID" || true
xcrun simctl ui "$U" appearance light
echo "inicio $(date -u +%H:%M:%S) UTC"
xcrun simctl launch "$U" "$BID" -SVOrigen "https://mi.sociovirtual.ai/tiago/diag-dictado.html?tag=cap"
sleep 30; xcrun simctl io "$U" screenshot "$DEST/capturas/dictado-30s.png"
sleep 25; xcrun simctl io "$U" screenshot "$DEST/capturas/dictado-55s.png"
echo "fin $(date -u +%H:%M:%S) UTC"
xcrun simctl shutdown "$U" || true; xcrun simctl delete "$U" || true
