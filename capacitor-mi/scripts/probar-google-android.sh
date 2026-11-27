#!/usr/bin/env bash
# Prueba en emuladores (GitHub, sociovirtualai-ai/banco-mi-build, rama google-android) la vuelta de Google en Android. No firma ni sube nada a Play.
# Uso: capacitor-mi/scripts/probar-google-android.sh [carpeta-de-salida]
set -euo pipefail
AQUI="$(cd "$(dirname "$0")/.." && pwd)"; SALIDA="$(mkdir -p "${1:-$AQUI/out-google}" && cd "${1:-$AQUI/out-google}" && pwd)"
set -a; . "$HOME/.config/sv-llaves/llaves.env"; set +a; export GH_TOKEN="$GH_ACTIONS_SOCIOVIRTUAL_AI_GMAILCOM"
REPO=sociovirtualai-ai/banco-mi-build; RAMA=google-android
W="$(mktemp -d)"; trap 'rm -rf "$W"' EXIT
gh repo clone "$REPO" "$W/repo" -- --quiet --depth 1 || true
cd "$W/repo"; git config user.name maquina; git config user.email maquina@sociovirtual.ai
git checkout -q -B "$RAMA"; git rm -rq --ignore-unmatch . >/dev/null 2>&1 || true
tar --exclude=node_modules --exclude=out --exclude=out-google --exclude=evidencia --exclude=android/build --exclude=android/app/build --exclude=android/.gradle --exclude=android/app/src/main/assets/public -C "$AQUI/.." -cf - capacitor-mi | tar -xf -
mkdir -p .github/workflows; cp "$AQUI/ci/google-android.yml" .github/workflows/google-android.yml
git add -A; git commit -q --allow-empty -m "build: google return test from banco-mi $(git -C "$AQUI" rev-parse --short HEAD)"; git push -q -f origin "HEAD:$RAMA"
SHA=$(git rev-parse HEAD); ID=""
for i in $(seq 1 30); do ID=$(gh run list -R "$REPO" --branch "$RAMA" --json databaseId,headSha --jq ".[]|select(.headSha==\"$SHA\")|.databaseId" | head -1 || true); [ -n "$ID" ] && break; sleep 5; done
[ -n "$ID" ] || { echo "no aparecio la corrida"; exit 1; }
echo "corrida https://github.com/$REPO/actions/runs/$ID"
gh run watch -R "$REPO" "$ID" --interval 30 > "$SALIDA/gh-watch.txt" 2>&1 || true
gh run view -R "$REPO" "$ID" --json status,conclusion,jobs --jq '{status,conclusion,jobs:[.jobs[]|{name,conclusion}]}' | tee "$SALIDA/corrida.json"
gh run download -R "$REPO" "$ID" --dir "$SALIDA/artefactos" 2>&1 | tail -2 || true
grep -h "### RESULTADO" "$SALIDA"/artefactos/*/google/resultados.json "$SALIDA"/artefactos/*/*.txt 2>/dev/null | head; ls -R "$SALIDA/artefactos" | head -20
