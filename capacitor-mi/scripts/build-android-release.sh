#!/usr/bin/env bash
# Compila Mi Socio Virtual para Android SIN firmar: .aab (Play) y .apk. La firma la hace la central en el box con la llave de subida.
# Corre en un Linux con Node 22+, JDK 21 y el SDK de Android (runner de GitHub o MAIN). Uso: bash capacitor-mi/scripts/build-android-release.sh [carpeta-de-salida]
# La version sale de capacitor-mi/version.json (la misma para las dos tiendas): nada se pasa a mano.
set -euo pipefail
cd "$(dirname "$0")/.."
OUT="$(cd "${1:-..}" && pwd)/salida"; mkdir -p "$OUT"
V=$(node -p "require('./version.json').version"); B=$(node -p "require('./version.json').build")
echo "== version $V build $B"
npm ci --no-audit --no-fund --loglevel=error
npx cap sync android
# google-services.json (Firebase real del proyecto sociovirtual-ai): llega como secreto, SOLO durante la compilacion, y se borra al terminar.
# GOOGLE_SERVICES_JSON_B64 (GitHub) o GOOGLE_SERVICES_JSON (granja --secreto). Sin secreto, o con SV_SIN_FIREBASE=1 (variante solo de prueba), no se pone:
# el push queda protegido (GuardedPush) y register() rechaza en vez de caer.
trap 'rm -f android/app/google-services.json' EXIT
rm -f android/app/google-services.json
if [ "${SV_SIN_FIREBASE:-0}" != 1 ]; then
  if [ -n "${GOOGLE_SERVICES_JSON_B64:-}" ]; then printf '%s' "$GOOGLE_SERVICES_JSON_B64" | base64 -d > android/app/google-services.json; echo "== google-services.json puesto (variante CON Firebase)";
  elif [ -n "${GOOGLE_SERVICES_JSON:-}" ]; then printf '%s' "$GOOGLE_SERVICES_JSON" > android/app/google-services.json; echo "== google-services.json puesto (variante CON Firebase)";
  else echo "== sin google-services.json (variante SIN Firebase)"; fi
else echo "== variante SIN Firebase (solo prueba)"; fi
cd android
./gradlew --no-daemon --stacktrace bundleRelease assembleRelease 2>&1 | tail -60
cd ..
AAB=android/app/build/outputs/bundle/release/app-release.aab
APK=android/app/build/outputs/apk/release/app-release-unsigned.apk
[ -f "$AAB" ] && [ -f "$APK" ] || { echo "faltan los artefactos"; ls -R android/app/build/outputs | head -30; exit 1; }
N="MiSocioVirtual-$V-build$B-SIN-FIRMAR"; [ "${SV_SIN_FIREBASE:-0}" = 1 ] && N="SOLO-PRUEBA-sin-firebase-$V-build$B"
cp "$AAB" "$OUT/$N.aab"; cp "$APK" "$OUT/$N.apk"
cp android/app/build/outputs/mapping/release/mapping.txt "$OUT/mapping-$V-build$B.txt" 2>/dev/null || echo "sin mapping.txt (R8 no corrio?)"
# datos del paquete (verificacion)
BT=$(ls -d "${ANDROID_HOME:-$ANDROID_SDK_ROOT}"/build-tools/* | sort -V | tail -1)
"$BT/aapt" dump badging "$OUT/$N.apk" | grep -E "^package|sdkVersion|targetSdkVersion|application-label:|uses-permission|uses-feature" > "$OUT/datos-del-paquete.txt"
"$BT/aapt" dump xmltree "$OUT/$N.apk" AndroidManifest.xml | grep -E "allowBackup|networkSecurityConfig|usesCleartextTraffic|debuggable" > "$OUT/manifest-claves.txt" || true
cp ../version.json "$OUT/version.json" 2>/dev/null || cp version.json "$OUT/version.json"
( cd "$OUT" && sha256sum "$N.aab" "$N.apk" > sha256.txt )
cat "$OUT/datos-del-paquete.txt" "$OUT/manifest-claves.txt" "$OUT/sha256.txt"
echo "$N" > "$OUT/NOMBRE"
ls -la "$OUT"
