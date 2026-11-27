#!/usr/bin/env bash
# Corre en Codemagic (ci/codemagic-ios.yaml, workflow ios-actividad) y saca las capturas de la Live Activity en un simulador de iPhone 17 Pro (T-348, 27-nov-2026).
# Compila la app de Capacitor para el simulador (Debug), crea el simulador, la instala y corre ios/ui-pruebas (ActividadUITests) dos veces: la isla y la pantalla de bloqueo. No usa ninguna clave.
set -uo pipefail
RAIZ="$1"; cd "$RAIZ"
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
mkdir -p capturas
bash capacitor-mi/scripts/build-ios.sh "$RAIZ" --solo-simulador || { echo "no compilo"; exit 1; }
rm -rf app && mkdir app && ditto -x -k salida/SocioVirtual-simulador.zip app
APP=$(ls -d app/*.app | head -1); echo "app: $APP"; ls "$APP/PlugIns" | tee capturas/plugins.txt
RT=$(xcrun simctl list runtimes -j | python3 -c "import json,sys; r=[x for x in json.load(sys.stdin)['runtimes'] if x.get('isAvailable') and x['identifier'].split('.')[-1].startswith('iOS')]; print(sorted(r,key=lambda x:[int(p) for p in x['version'].split('.')])[-1]['identifier'])")
TIPO=$(xcrun simctl list devicetypes -j | python3 -c "
import json,sys,re
t=[x for x in json.load(sys.stdin)['devicetypes'] if 'iPhone' in x['name']]
n=[x for x in t if x['name']=='iPhone 17 Pro']
print((n or sorted([x for x in t if x['name'].endswith(' Pro')],key=lambda x:int(re.search(r'\d+',x['name']).group())))[-1 if not n else 0]['identifier'])")
echo "runtime $RT · tipo $TIPO" | tee capturas/modelo.txt
U=$(xcrun simctl create sv-actividad "$TIPO" "$RT")
trap 'xcrun simctl shutdown "$U" 2>/dev/null; xcrun simctl delete "$U" 2>/dev/null' EXIT
xcrun simctl boot "$U"; xcrun simctl bootstatus "$U" -b >/dev/null
xcrun simctl install "$U" "$APP"
xcrun simctl ui "$U" appearance light
xcodegen generate --spec capacitor-mi/ios/ui-pruebas/project.yml --quiet 2>/dev/null || { brew list xcodegen >/dev/null 2>&1 || brew install xcodegen; xcodegen generate --spec capacitor-mi/ios/ui-pruebas/project.yml --quiet; }
P=capacitor-mi/ios/ui-pruebas
xcodebuild build-for-testing -project $P/ComparaUITests.xcodeproj -scheme ComparaUITests -destination "id=$U" -derivedDataPath $P/build CODE_SIGNING_ALLOWED=NO > capturas/build-for-testing.log 2>&1 || { tail -30 capturas/build-for-testing.log; exit 1; }
for T in testIsla testBloqueo; do
  # entre una y otra se reinicia la app para que la secuencia arranque de cero
  xcrun simctl terminate "$U" ai.sociovirtual.mi.iphone 2>/dev/null; xcrun simctl ui "$U" appearance light
  TEST_RUNNER_SV_SALIDA="$RAIZ/capturas" xcodebuild test-without-building -project $P/ComparaUITests.xcodeproj -scheme ComparaUITests -destination "id=$U" -derivedDataPath $P/build \
    -only-testing:ComparaUITests/ActividadUITests/$T CODE_SIGNING_ALLOWED=NO > "capturas/xcuitest-$T.log" 2>&1; echo "$T: codigo $?"
  xcrun simctl terminate "$U" ai.sociovirtual.mi.iphone 2>/dev/null
done
ls -la capturas
exit 0
