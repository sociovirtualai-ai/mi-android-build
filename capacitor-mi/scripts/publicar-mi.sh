#!/usr/bin/env bash
# publicar-mi.sh · UN solo script para sacar una versión de Mi Socio Virtual a las dos tiendas (T-348; Tiago 26-nov: "una sola versión y un solo script para TestFlight y Play, manejados por la máquina").
# Corre en el box (ahí están las llaves de firma y las cuentas de las tiendas; ningún secreto sale de acá). Compilar y probar en emulador van afuera (GitHub / Codemagic).
#
# Uso: capacitor-mi/scripts/publicar-mi.sh --version 0.4.1 [--solo android|ios] [--pista internal] [--notas "texto"] [--seco] [--build N]
#   --build     usa ese numero de build en vez de calcularlo (para sacar a Play el MISMO numero que el iPhone que ya esta en TestFlight; ver ../TESTFLIGHT-PRUEBA.md).
#   --version   la versión visible (semver). El número de build se calcula acá: minutos UTC desde el 1-dic-2025 (con esa base queda arriba de los de android-mi; nunca baja) (igual para Play y para TestFlight).
#   --solo      una sola tienda (por defecto las dos; iPhone solo si existe scripts/compilar-ios.sh).
#   --seco      compila, firma y prueba, pero no publica (Play: sube y borra la edición; TestFlight: no sube).
# Pasos (frena en el primero que falla):
#   1. versión: escribe capacitor-mi/version.json, exige árbol limpio y que el build sea mayor que el último de Play.
#   2. Android: compilar-android.sh (GitHub, sin firmar, con emuladores) -> firma en el box con la llave de subida -> primera apertura
#      en emuladores LIMPIOS hasta la pantalla de entrada (ci/primera-apertura.*) -> subir-play.py a la pista.
#   3. iPhone: compilar-ios.sh (Codemagic, sin firmar) -> firmar-ipa-en-el-box.sh -> subir-build-api.py a TestFlight.
#   4. cierre: tag mi-v<versión>+<build> y la línea para el ESTADO del frente.
# Lo que NO hace: publicar la web (eso es publicar-tiago.sh; la web llega sola a las dos apps porque cargan mi.sociovirtual.ai/tiago/).
set -euo pipefail
AQUI="$(cd "$(dirname "$0")/.." && pwd)"; RAIZ="$(cd "$AQUI/.." && pwd)"
VERSION=""; SOLO=""; PISTA=internal; NOTAS=""; SECO=0; BUILD_FIJO=""
while [ $# -gt 0 ]; do
  case "$1" in
    --version) VERSION="$2"; shift 2;; --solo) SOLO="$2"; shift 2;; --pista) PISTA="$2"; shift 2;;
    --notas) NOTAS="$2"; shift 2;; --seco) SECO=1; shift;; --build) BUILD_FIJO="$2"; shift 2;; *) echo "opción desconocida: $1"; exit 2;;
  esac
done
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "falta --version x.y.z"; exit 2; }
SAL="${SALIDA_PUBLICAR:-$HOME/.cache/sv-nativo/publicar}/$VERSION"; mkdir -p "$SAL"
log(){ echo "== $*" | tee -a "$SAL/registro.txt"; }

# ---------- 1. versión ----------
[ -z "$(git -C "$RAIZ" status --porcelain -- capacitor-mi ':!capacitor-mi/version.json')" ] || { echo "capacitor-mi tiene cambios sin commitear"; git -C "$RAIZ" status --short -- capacitor-mi; exit 1; }
BUILD=$(( ( $(date -u +%s) - $(date -u -d 2025-12-01 +%s) ) / 60 ))
[ -z "$BUILD_FIJO" ] || { [[ "$BUILD_FIJO" =~ ^[0-9]+$ ]] || { echo "--build tiene que ser un numero"; exit 2; }; BUILD="$BUILD_FIJO"; }
ULTIMO_PLAY=$(python3 - <<'PY'
import json, os, subprocess, urllib.request
env = dict(os.environ, CLOUDSDK_CONFIG=os.path.expanduser("~/.config/google-cloud/gcloud-maquina"))
t = subprocess.check_output(["gcloud", "auth", "print-access-token", "--scopes=https://www.googleapis.com/auth/androidpublisher"], env=env, stderr=subprocess.DEVNULL, text=True).strip()
A = "https://androidpublisher.googleapis.com/androidpublisher/v3/applications/ai.sociovirtual.mi"
def q(m, u, b=None):
    r = urllib.request.Request(A + u, data=None if b is None else json.dumps(b).encode(), method=m, headers={"Authorization": "Bearer " + t, "Content-Type": "application/json"})
    with urllib.request.urlopen(r) as x: s = x.read().decode(); return json.loads(s) if s else {}
e = q("POST", "/edits", {})["id"]
try: print(max([int(b["versionCode"]) for b in q("GET", f"/edits/{e}/bundles").get("bundles", [])] or [0]))
finally: q("DELETE", f"/edits/{e}")
PY
)
[ "$BUILD" -gt "$ULTIMO_PLAY" ] || { echo "build $BUILD no es mayor que el último de Play ($ULTIMO_PLAY)"; exit 1; }
printf '{\n  "version": "%s",\n  "build": %s\n}\n' "$VERSION" "$BUILD" > "$AQUI/version.json"
log "Mi Socio Virtual $VERSION build $BUILD (último en Play: $ULTIMO_PLAY)"

# ---------- 2. Android ----------
if [ -z "$SOLO" ] || [ "$SOLO" = android ]; then
  log "Android: compilando en GitHub (sin firmar, con emuladores)"
  bash "$AQUI/scripts/compilar-android.sh" --donde gh --salida "$SAL/android"
  grep -q '"conclusion": *"success"\|"conclusion":"success"' "$SAL/android/corrida.json" || { echo "la corrida de GitHub no dio success"; cat "$SAL/android/corrida.json"; exit 1; }
  AAB=$(ls "$SAL"/android/artefactos/android-con-firebase/*-SIN-FIRMAR.aab | head -1); APK=${AAB%.aab}.apk
  [ -f "$AAB" ] && [ -f "$APK" ] || { echo "faltan el .aab o el .apk"; exit 1; }
  KS="$HOME/.config/google-play/mi-upload.jks"; export SP; SP="$(cat "$HOME/.config/google-play/mi-upload.password")"
  F="$SAL/MiSocioVirtual-$VERSION.aab"; cp "$AAB" "$F"
  jarsigner -keystore "$KS" -storepass:env SP -sigalg SHA256withRSA -digestalg SHA-256 "$F" mi-upload >/dev/null
  jarsigner -verify "$F" | grep -q "jar verified" || { echo "el .aab no quedó firmado"; exit 1; }
  java -jar "$HOME/.cache/sv-nativo/apksigner.jar" sign --ks "$KS" --ks-pass env:SP --ks-key-alias mi-upload --out "$SAL/MiSocioVirtual-$VERSION.apk" "$APK"
  unset SP
  log "Android: firmado con la llave de subida ($(java -jar "$HOME/.cache/sv-nativo/apksigner.jar" verify --print-certs "$SAL/MiSocioVirtual-$VERSION.apk" | grep -m1 SHA-256 | cut -c1-60))"
  log "Android: primera apertura en emuladores limpios (API 34 y 36) hasta la entrada"
  bash "$AQUI/scripts/primera-apertura.sh" "$SAL/MiSocioVirtual-$VERSION.apk" "$SAL/primera-apertura" | tee -a "$SAL/registro.txt"
  if [ "$SECO" = 1 ]; then python3 "$AQUI/scripts/subir-play.py" "$F" --seco | tee -a "$SAL/registro.txt"
  else python3 "$AQUI/scripts/subir-play.py" "$F" --pista "$PISTA" ${NOTAS:+--notas "$NOTAS"} | tee -a "$SAL/registro.txt"; fi
fi

# ---------- 3. iPhone ----------
if [ -z "$SOLO" ] || [ "$SOLO" = ios ]; then
  if [ -x "$AQUI/scripts/compilar-ios.sh" ]; then
    log "iPhone: compilando en Codemagic (sin firmar)"
    bash "$AQUI/scripts/compilar-ios.sh" --salida "$SAL/ios"
    IPA=$(ls "$SAL"/ios/*.ipa | head -1)
    log "iPhone: firmando en el box"
    bash "$RAIZ/iphone-mi/scripts/firmar-ipa-en-el-box.sh" "$IPA" "$SAL/MiSocioVirtual-$VERSION.ipa"
    if [ "$SECO" = 0 ]; then python3 "$RAIZ/iphone-mi/scripts/subir-build-api.py" "$SAL/MiSocioVirtual-$VERSION.ipa" | tee -a "$SAL/registro.txt"; fi
  else
    log "iPhone: todavía no hay compilar-ios.sh (carril CAP-IOS en curso): se saltea"
  fi
fi

# ---------- 4. cierre ----------
if [ "$SECO" = 0 ]; then
  git -C "$RAIZ" add capacitor-mi/version.json && git -C "$RAIZ" commit -qm "chore(capacitor-mi): release $VERSION build $BUILD" && git -C "$RAIZ" tag "mi-v$VERSION+$BUILD"
fi
log "LISTO: $VERSION build $BUILD · línea para el ESTADO: '$(TZ=America/Argentina/Buenos_Aires date +'%d-%b %H:%M') Mi Socio Virtual $VERSION (build $BUILD) publicada con publicar-mi.sh: Play $PISTA${SOLO:+ (solo $SOLO)}; registro $SAL/registro.txt'"
