#!/usr/bin/env bash
# primera-apertura.sh <app.apk firmado> <carpeta-salida> · instala el .apk en emuladores LIMPIOS (API 34 y 36, recién creados) y lo abre
# como una persona hasta la pantalla de entrada (campo del número). Regla de Tiago (26-nov): antes de mandar un instalable o un link, probar la
# primera apertura en un aparato limpio. Corre en GitHub (sociovirtualai-ai/banco-mi-build, rama primera-apertura; el repo es privado y el .apk
# no es secreto). Sale con error si algún emulador no llega a la entrada o la app tiene un cierre.
set -euo pipefail
APK="$1"; OUT="$(mkdir -p "$2" && cd "$2" && pwd)"; AQUI="$(cd "$(dirname "$0")/.." && pwd)"
set -a; . "$HOME/.config/sv-llaves/llaves.env"; set +a; export GH_TOKEN="$GH_ACTIONS_SOCIOVIRTUAL_AI_GMAILCOM"
# Repo PUBLICO (27-nov): GitHub corre Actions gratis en publicos aunque la cuenta no tenga cupo de pago; solo lleva este script y el .apk, que ya es publico por docs.
REPO="${PA_REPO:-sociovirtualai-ai/apertura-android}"; RAMA=primera-apertura
W="$(mktemp -d)"; trap 'rm -rf "$W"' EXIT
gh repo clone "$REPO" "$W/r" -- --quiet --depth 1 --branch "$RAMA" 2>/dev/null || { gh repo clone "$REPO" "$W/r" -- --quiet --depth 1; git -C "$W/r" checkout -q -b "$RAMA"; }
cd "$W/r"; git config user.name maquina; git config user.email maquina@sociovirtual.ai
mkdir -p .github/workflows ci; cp "$AQUI/ci/primera-apertura.yml" .github/workflows/primera-apertura.yml; cp "$AQUI/ci/primera-apertura.sh" ci/primera-apertura.sh
cp "$APK" ci/app.apk; echo "APK=$(basename "$APK") $(sha256sum ci/app.apk | cut -c1-16) $(date -u +%FT%TZ)" > ci/apertura.env
git add -A; git commit -qm "test: first open of $(basename "$APK")"; git push -q origin "HEAD:$RAMA"; SHA=$(git rev-parse HEAD)
ID=""; for i in $(seq 1 40); do ID=$(gh run list -R "$REPO" --branch "$RAMA" --json databaseId,headSha --jq ".[]|select(.headSha==\"$SHA\")|.databaseId" | head -1 || true); [ -n "$ID" ] && break; sleep 5; done
[ -n "$ID" ] || { echo "no apareció la corrida"; exit 1; }
echo "corrida https://github.com/$REPO/actions/runs/$ID"
gh run watch -R "$REPO" "$ID" --interval 30 >/dev/null 2>&1 || true
gh run download -R "$REPO" "$ID" -D "$OUT" >/dev/null 2>&1 || true
for f in "$OUT"/*/resultado.txt; do echo "-- $(basename "$(dirname "$f")")"; grep -E "aparato|versionName|ENTRADA|NO LLEGÓ|Sin conexión|fatales de la app" "$f"; done
C=$(gh run view -R "$REPO" "$ID" --json conclusion --jq .conclusion); echo "primera apertura: $C"
[ "$C" = success ] && ! grep -h "fatales de la app" "$OUT"/*/resultado.txt | grep -qv ": 0"
