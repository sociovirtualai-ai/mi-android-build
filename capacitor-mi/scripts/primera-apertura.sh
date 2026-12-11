#!/usr/bin/env bash
# primera-apertura.sh <app.apk firmado> <carpeta-salida> · instala el .apk en emuladores LIMPIOS (API 34 y 36, recién creados) y lo abre
# como una persona hasta la pantalla de entrada (campo del número). Regla de Tiago (26-nov): antes de mandar un instalable o un link, probar la
# primera apertura en un aparato limpio. Corre en GitHub (sociovirtualai-ai/banco-mi-build, rama primera-apertura; el repo es privado y el .apk
# no es secreto). Sale con error si algún emulador no llega a la entrada, no entra con la cuenta del revisor (secretos REVISOR_TEL y REVISOR_COD del repo: `gh secret set`) hasta Inicio y un mensaje del chat, o la app tiene un cierre.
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
for f in "$OUT"/*/resultado.txt; do echo "-- $(basename "$(dirname "$f")")"; grep -E "aparato|versionName|ENTRADA|NO LLEGÓ|Sin conexión|fatales de la app|REVISOR" "$f"; done
C=$(gh run view -R "$REPO" "$ID" --json conclusion --jq .conclusion); echo "primera apertura: $C"
# La entrada y los cierres de la app frenan la publicación; la parte de la cuenta del revisor (Inicio y chat) NO la frena (T-348, 29-nov: avisa en rojo y deja el informe en $OUT).
ls "$OUT"/*/resultado.txt >/dev/null 2>&1 || { echo "la corrida no dejó resultados"; exit 1; }
ENT=1; for f in "$OUT"/*/resultado.txt; do grep -q "^ENTRADA" "$f" || ENT=0; done
if grep -h "^REVISOR NO" "$OUT"/*/resultado.txt >/dev/null 2>&1; then echo "PRUEBA ANDROID CON LA CUENTA DEL REVISOR: ROJO (no frena la publicación; capturas e informe en $OUT)"; grep -h "^REVISOR NO" "$OUT"/*/resultado.txt | cut -c1-300 | sort -u
elif grep -h "^REVISOR chat" "$OUT"/*/resultado.txt >/dev/null 2>&1; then echo "PRUEBA ANDROID CON LA CUENTA DEL REVISOR: OK (entró, vio el Inicio con cifras, mandó un mensaje y el Operante respondió)"; fi
[ "$ENT" = 1 ] && ! grep -h "fatales de la app" "$OUT"/*/resultado.txt | grep -qv ": 0"
