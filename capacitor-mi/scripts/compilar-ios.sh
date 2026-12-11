#!/usr/bin/env bash
# Compila Mi Socio Virtual para iPhone (Capacitor 8) en Codemagic SIN firmar y baja el resultado (T-348, D-1858). La firma y la subida a TestFlight NO se hacen aca: las hace la central en el box.
# Empuja capacitor-mi/ (sin android), iphone-mi/ (la app de hoy, para compararla) y el workflow ci/codemagic-ios.yaml a sociovirtualai-ai/banco-mi-build, rama capacitor-ios, lanza el
# workflow por la API de Codemagic y espera el resultado. Las llaves (CODEMAGIC_API y el token de GitHub de sociovirtualai-ai, ~/.config/sv-llaves/llaves.env) se leen como variables y nunca se imprimen.
# Uso: capacitor-mi/scripts/compilar-ios.sh [--flujo ios-compilar|ios-comparar] [--salida <carpeta>] [--sin-empujar] [--rama-build <rama>] [--build <numero>] [--cancelar-al-vencer]
# --rama-build: rama del repo de build (por defecto capacitor-ios; la actualizacion sola de TestFlight usa capacitor-ios-prueba para no pisar a nadie). --build: SV_BUILD de Codemagic (numero de build de la app).
# --cancelar-al-vencer: si el build sigue en la cola o corriendo al cabo de 2 h, lo cancela (no deja un build colgado).
set -euo pipefail
AQUI="$(cd "$(dirname "$0")/.." && pwd)"; RAIZ="$(cd "$AQUI/.." && pwd)"
FLUJO=ios-compilar; SALIDA="$AQUI/out-ios"; EMPUJAR=1; RAMA_BUILD=capacitor-ios; BUILD=""; CANCELAR=0
while [ $# -gt 0 ]; do
  case "$1" in
    --flujo) FLUJO="$2"; shift 2;;
    --salida) SALIDA="$(mkdir -p "$2" && cd "$2" && pwd)"; shift 2;;
    --sin-empujar) EMPUJAR=0; shift;;
    --rama-build) RAMA_BUILD="$2"; shift 2;;
    --build) BUILD="$2"; shift 2;;
    --cancelar-al-vencer) CANCELAR=1; shift;;
    *) echo "opcion desconocida: $1"; exit 2;;
  esac
done
mkdir -p "$SALIDA"
set -a; . "$HOME/.config/sv-llaves/llaves.env"; set +a
APP_ID=6b08798f15268ace19870164; REPO=sociovirtualai-ai/banco-mi-build; RAMA="$RAMA_BUILD"
VARS=""; [ -z "$BUILD" ] || VARS=",\"environment\":{\"variables\":{\"SV_BUILD\":\"$BUILD\"}}"
V=$(node -p "require('$AQUI/version.json').version"); B=$(node -p "require('$AQUI/version.json').build")
if [ "$EMPUJAR" = 1 ]; then
  W="$(mktemp -d)"; trap 'rm -rf "$W"' EXIT
  ASK="$W/askpass.sh"; printf '#!/bin/sh\ncase "$1" in *Username*) echo sociovirtualai-ai;; *) echo "$GHT";; esac\n' > "$ASK"; chmod +x "$ASK"
  export GHT="$GH_ACTIONS_SOCIOVIRTUAL_AI_GMAILCOM" GIT_ASKPASS="$ASK" GIT_TERMINAL_PROMPT=0
  G=(git -c credential.helper=)
  "${G[@]}" clone -q --depth 1 "https://github.com/$REPO.git" "$W/repo"
  cd "$W/repo"; git config user.name maquina; git config user.email maquina@sociovirtual.ai
  if "${G[@]}" ls-remote --exit-code --heads origin "$RAMA" >/dev/null 2>&1; then "${G[@]}" fetch -q --depth 1 origin "$RAMA"; git checkout -q -B "$RAMA" FETCH_HEAD; else git checkout -q -B "$RAMA"; fi
  rm -rf capacitor-mi iphone-mi .github codemagic.yaml
  tar -C "$RAIZ" --exclude=node_modules --exclude=out --exclude=out-ios --exclude=android --exclude=evidencia --exclude=play --exclude=__pycache__ --exclude=build -cf - capacitor-mi iphone-mi origen-nativo.txt | tar -xf -
  cp "$AQUI/ci/codemagic-ios.yaml" codemagic.yaml
  git add -A
  FUENTE=$(git -C "$RAIZ" rev-parse --short HEAD)
  git commit -q --allow-empty -m "build: capacitor-mi ios $V build $B from banco-mi $FUENTE"
  "${G[@]}" push -q -f origin "HEAD:$RAMA"
  echo "== empujado $(git rev-parse --short HEAD) a $REPO@$RAMA"
fi
RESP=$(curl -s -X POST https://api.codemagic.io/builds -H "x-auth-token: $CODEMAGIC_API" -H 'Content-Type: application/json' -d "{\"appId\":\"$APP_ID\",\"workflowId\":\"$FLUJO\",\"branch\":\"$RAMA\"$VARS}")
ID=$(printf '%s' "$RESP" | python3 -c "import json,sys; d=json.load(sys.stdin); print(d.get('buildId',''))")
[ -n "$ID" ] || { echo "Codemagic no lanzo el build: $RESP" | cut -c1-600; exit 1; }
echo "== build Codemagic $ID ($FLUJO)"; echo "$ID" > "$SALIDA/build-id-$FLUJO.txt"
ESTADO=""
for i in $(seq 1 240); do
  sleep 30
  J=$(curl -s -H "x-auth-token: $CODEMAGIC_API" "https://api.codemagic.io/builds/$ID")
  ESTADO=$(printf '%s' "$J" | python3 -c "import json,sys; b=json.load(sys.stdin)['build']; print(b.get('status',''))")
  printf '%s %s\n' "$(date -u +%H:%M:%S)" "$ESTADO" >> "$SALIDA/espera-$FLUJO.txt"
  case "$ESTADO" in finished|failed|canceled|timeout|skipped|warning) break;; esac
done
case "$ESTADO" in finished|failed|canceled|timeout|skipped|warning) ;; *)
  if [ "$CANCELAR" = 1 ]; then curl -s -X POST -H "x-auth-token: $CODEMAGIC_API" "https://api.codemagic.io/builds/$ID/cancel" >/dev/null || true; echo "== build $ID cancelado: seguia en '$ESTADO' al cabo de 2 h"; fi;; esac
printf '%s' "$J" | python3 -c "
import json,sys
b=json.load(sys.stdin)['build']
print(json.dumps({k:b.get(k) for k in ('_id','status','message','startedAt','finishedAt','buildActions')} | {'artefacts':[a.get('name') for a in b.get('artefacts',[])]}, indent=1)[:3500])" | tee "$SALIDA/build-$FLUJO.json"
printf '%s' "$J" | python3 -c "
import json,sys
b=json.load(sys.stdin)['build']
for a in b.get('artefacts',[]): print(a['name'], a['url'])" > "$SALIDA/artefactos-$FLUJO.txt"
while read -r NOMBRE URL; do
  case "$NOMBRE" in *simulador*) continue;; esac   # la app del simulador no se baja: solo el resultado (capturas, json, logs, el .ipa sin firma)
  curl -s -L -H "x-auth-token: $CODEMAGIC_API" -o "$SALIDA/$FLUJO-$NOMBRE" "$URL" || true
done < "$SALIDA/artefactos-$FLUJO.txt"
ls -la "$SALIDA"
