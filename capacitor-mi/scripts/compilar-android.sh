#!/usr/bin/env bash
# Compila Mi Socio Virtual para Android SIN firmar (.aab para Play y .apk) con la version de capacitor-mi/version.json.
# La firma NO se hace aca: la central firma en el box con la llave de subida. Aca no hay ninguna llave de firma ni se sube nada a Play.
#
# Uso: capacitor-mi/scripts/compilar-android.sh [--donde gh|main] [--sin-pruebas] [--salida <carpeta>]
#   gh   (por defecto) runner Linux de GitHub de sociovirtualai-ai/banco-mi-build (rama capacitor-piloto): compila y prueba en emuladores API 35 y 36.
#   main                trabajo de la granja en MAIN (os=linux): solo compila. Mirar antes `granja estado` y la carga: si la cola no esta libre, usar gh.
# Salida: <carpeta>/ con el .aab, el .apk, mapping.txt (R8), datos del paquete y sha256 (y, con gh, las capturas y resultados.json de los emuladores).
# La llave de GitHub (GH_ACTIONS_SOCIOVIRTUAL_AI_GMAILCOM, ~/.config/sv-llaves/llaves.env) se lee como variable y nunca se imprime.
set -euo pipefail
AQUI="$(cd "$(dirname "$0")/.." && pwd)"           # capacitor-mi/
DONDE=gh; PRUEBAS=1; SALIDA="$AQUI/out"
while [ $# -gt 0 ]; do
  case "$1" in
    --donde) DONDE="$2"; shift 2;;
    --sin-pruebas) PRUEBAS=0; shift;;
    --salida) SALIDA="$(mkdir -p "$2" && cd "$2" && pwd)"; shift 2;;
    *) echo "opcion desconocida: $1"; exit 2;;
  esac
done
mkdir -p "$SALIDA"
V=$(node -p "require('$AQUI/version.json').version"); B=$(node -p "require('$AQUI/version.json').build")
echo "== Mi Socio Virtual Android $V build $B (donde: $DONDE)"
EXCL=(--exclude=node_modules --exclude=out --exclude=evidencia --exclude=android/build --exclude=android/app/build --exclude=android/.gradle --exclude=android/app/src/main/assets/public)

if [ "$DONDE" = "main" ]; then
  uptime; granja estado | head -12
  T="$(mktemp -d)"; tar "${EXCL[@]}" -C "$AQUI/.." -cf - capacitor-mi | tar -C "$T" -xf -
  granja enviar --proyecto "$T" --requiere os=linux,node \
    --cmd 'export ANDROID_HOME=$HOME/.cache/sv-nativo/android/sdk ANDROID_SDK_ROOT=$HOME/.cache/sv-nativo/android/sdk JAVA_HOME=$HOME/.cache/sv-nativo/android/jdk21; export PATH=$JAVA_HOME/bin:$PATH; nice -n 15 bash capacitor-mi/scripts/build-android-release.sh "$PWD"' \
    --sale 'salida/*' --timeout 3000 --esperar --a "$SALIDA/artefactos"
  ls -la "$SALIDA/artefactos"; exit 0
fi

# --- GitHub: se empuja capacitor-mi/ a banco-mi-build (rama capacitor-piloto) y se espera la corrida ---
set -a; . "$HOME/.config/sv-llaves/llaves.env"; set +a
export GH_TOKEN="$GH_ACTIONS_SOCIOVIRTUAL_AI_GMAILCOM"
# Repo PUBLICO (27-nov): GitHub corre Actions gratis en publicos aunque la cuenta no tenga cupo de pago. La cascara no lleva claves: se firma en el box.
REPO="${CA_REPO:-sociovirtualai-ai/mi-android-build}"; RAMA=capacitor-piloto
W="$(mktemp -d)"; trap 'rm -rf "$W"' EXIT
gh repo clone "$REPO" "$W/repo" -- --quiet --depth 1 --branch "$RAMA" 2>/dev/null || { gh repo clone "$REPO" "$W/repo" -- --quiet; git -C "$W/repo" checkout -q -b "$RAMA"; }
cd "$W/repo"
git config user.name "maquina"; git config user.email "maquina@sociovirtual.ai"
rm -rf capacitor-mi; tar "${EXCL[@]}" -C "$AQUI/.." -cf - capacitor-mi | tar -xf -
mkdir -p .github/workflows; rm -f .github/workflows/capacitor-piloto.yml; cp "$AQUI/ci/capacitor-android.yml" .github/workflows/capacitor-android.yml
if [ "$PRUEBAS" = 0 ]; then sed -i 's/^  emulador:/  emulador-desactivado:/' .github/workflows/capacitor-android.yml; fi
git add -A
FUENTE=$(git -C "$AQUI" rev-parse --short HEAD)
git commit -q --allow-empty -m "build: capacitor-mi $V build $B from banco-mi $FUENTE"
git push -q origin "HEAD:$RAMA"
SHA=$(git rev-parse HEAD)
echo "== commit $SHA empujado a $REPO@$RAMA; esperando la corrida"
ID=""
for i in $(seq 1 30); do ID=$(gh run list -R "$REPO" --branch "$RAMA" --workflow capacitor-android.yml --json databaseId,headSha --jq ".[] | select(.headSha==\"$SHA\") | .databaseId" | head -1 || true); [ -n "$ID" ] && break; sleep 5; done
[ -n "$ID" ] || { echo "no aparecio la corrida"; exit 1; }
echo "== corrida https://github.com/$REPO/actions/runs/$ID"
gh run watch -R "$REPO" "$ID" --interval 20 > "$SALIDA/gh-watch.txt" 2>&1 || true
gh run view -R "$REPO" "$ID" --json status,conclusion,jobs --jq '{status,conclusion,jobs:[.jobs[]|{name,conclusion}]}' | tee "$SALIDA/corrida.json"
gh run download -R "$REPO" "$ID" --dir "$SALIDA/artefactos" 2>&1 | tail -3 || true
echo "== artefactos en $SALIDA/artefactos"; ls -R "$SALIDA/artefactos" | head -40
