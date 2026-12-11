#!/usr/bin/env bash
# Compila Mi Socio Virtual para iPhone (Capacitor 8) SIN firmar: app para el simulador (Debug) y .xcarchive + .ipa para aparato (Release). La firma NO se hace aca:
# la central firma el .ipa en el box con iphone-mi/scripts/firmar-ipa-en-el-box.sh y lo sube a TestFlight (D-1858, T-348). Aca no hay ningun certificado, perfil ni llave.
# Corre en una Mac con Xcode 26 y Node 22+ (Codemagic, ver ci/codemagic-ios.yaml). Uso: bash capacitor-mi/scripts/build-ios.sh [carpeta-de-salida] [--solo-simulador|--solo-aparato]
# La version y el build salen de capacitor-mi/version.json (los mismos que Android): nada se pasa a mano.
# CANAL=beta arma la app BETA aparte ("Mi Socio B", ai.sociovirtual.mi.beta, icono con banda BETA, marca MiSocioB/<version> en el user agent; ver TESTFLIGHT-PRUEBA.md). Sin CANAL, todo igual que antes.
# SV_BUILD (lo pone prueba-ios-actualizar.sh): reemplaza solo el numero de build de version.json, para que cada subida a TestFlight sea mayor que la anterior (las dos apps llevan el mismo).
set -euo pipefail
AQUI="$(cd "$(dirname "$0")/.." && pwd)"           # capacitor-mi/
MODO=todo; DEST="$AQUI/.."
for a in "$@"; do case "$a" in --solo-simulador|--solo-aparato) MODO="$a";; *) DEST="$a";; esac; done
OUT="$(mkdir -p "$DEST/salida" && cd "$DEST/salida" && pwd)"
log() { printf '[build-ios] %s\n' "$*"; }
falla() { printf '[build-ios] ERROR: %s\n' "$*" >&2; exit 1; }
[ "$(uname -s)" = Darwin ] || falla "esto compila para iPhone: tiene que correr en una Mac"
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
cd "$AQUI"
V=$(node -p "require('./version.json').version"); B=$(node -p "require('./version.json').build")
CANAL="${CANAL:-}"
case "$CANAL" in
  ""|tienda) CANAL=""; BUNDLE=ai.sociovirtual.mi.iphone; NOMBRE="Mi Socio Virtual";;
  beta) BUNDLE=ai.sociovirtual.mi.beta; NOMBRE="Mi Socio B";;
  *) falla "CANAL desconocido: $CANAL (vacio o beta)";;
esac
if [ -n "${SV_BUILD:-}" ]; then case "$SV_BUILD" in *[!0-9]*) falla "SV_BUILD tiene que ser un numero entero";; esac; B="$SV_BUILD"; fi
export CANAL   # capacitor.config.js lo lee en `cap sync` (marca del user agent)
log "canal ${CANAL:-tienda} · bundle $BUNDLE · version $V build $B · $(xcodebuild -version | tr '\n' ' ')"
command -v xcodegen >/dev/null || brew install xcodegen
npm ci --no-audit --no-fund --loglevel=error
# `cap sync ios` deja ios/App/App/public, capacitor.config.json (de ahi sale server.url y el user agent) y CapApp-SPM/Package.swift.
npx cap sync ios
UA="SocioVirtualClientesiPhone/$V"; [ "$CANAL" != beta ] || UA="$UA MiSocioB/$V"
grep -qF "\"appendUserAgent\": \"$UA\"" ios/App/App/capacitor.config.json || falla "capacitor.config.json no trae el user agent '$UA'"
[ "$CANAL" = beta ] && bash scripts/variante-beta.sh ios/App
( cd ios/App && xcodegen generate --spec project.yml --quiet )
[ -d ios/App/SocioVirtual.xcodeproj ] || falla "xcodegen no genero SocioVirtual.xcodeproj"
XC=(-project ios/App/SocioVirtual.xcodeproj -scheme SocioVirtual MARKETING_VERSION="$V" CURRENT_PROJECT_VERSION="$B" CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO)

if [ "$MODO" != --solo-aparato ]; then
  log "simulador (Debug)"
  xcodebuild "${XC[@]}" -configuration Debug -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' -derivedDataPath build/sim build 2>&1 | tee "$OUT/xcodebuild-simulador.log" | tail -15
  SIM=build/sim/Build/Products/Debug-iphonesimulator/SocioVirtual.app
  [ -d "$SIM" ] || { grep -E "error:" "$OUT/xcodebuild-simulador.log" | head -20; falla "no salio $SIM"; }
  ls "$SIM/PlugIns"; ( cd "$(dirname "$SIM")" && zip -qry "$OUT/SocioVirtual-simulador.zip" SocioVirtual.app )
fi

if [ "$MODO" != --solo-simulador ]; then
  log "aparato (Release, sin firma): .xcarchive y .ipa"
  rm -rf "$OUT/SocioVirtual.xcarchive"
  xcodebuild "${XC[@]}" CODE_SIGN_IDENTITY="" -configuration Release -sdk iphoneos -destination 'generic/platform=iOS' -archivePath "$OUT/SocioVirtual.xcarchive" archive 2>&1 | tee "$OUT/xcodebuild-aparato.log" | tail -15
  APP="$OUT/SocioVirtual.xcarchive/Products/Applications/SocioVirtual.app"
  [ -d "$APP" ] || { grep -E "error:" "$OUT/xcodebuild-aparato.log" | head -20; falla "no salio $APP"; }
  rm -rf "$OUT/ipa" && mkdir -p "$OUT/ipa/Payload" && cp -R "$APP" "$OUT/ipa/Payload/"
  ( cd "$OUT/ipa" && zip -qry "$OUT/SocioVirtual${CANAL:+-$CANAL}-$V-build$B-SIN-FIRMAR.ipa" Payload ) && rm -rf "$OUT/ipa"
  IPA="$OUT/SocioVirtual${CANAL:+-$CANAL}-$V-build$B-SIN-FIRMAR.ipa"
  # Verificacion de lo que sale: el Info.plist de adentro dice lo que tiene que decir (igual que iphone-mi/scripts/empaquetar.sh).
  unzip -p "$IPA" 'Payload/SocioVirtual.app/Info.plist' > "$OUT/Info.plist"
  [ "$(plutil -extract CFBundleIdentifier raw "$OUT/Info.plist")" = "$BUNDLE" ] || falla "bundle id inesperado"
  [ "$(plutil -extract CFBundleShortVersionString raw "$OUT/Info.plist")" = "$V" ] || falla "version inesperada"
  [ "$(plutil -extract CFBundleVersion raw "$OUT/Info.plist")" = "$B" ] || falla "build inesperado"
  [ "$(plutil -extract CFBundleDisplayName raw "$OUT/Info.plist")" = "$NOMBRE" ] || falla "nombre visible inesperado"
  if [ "$CANAL" = beta ]; then unzip -p "$IPA" 'Payload/SocioVirtual.app/PlugIns/SocioVirtualActividad.appex/Info.plist' > "$OUT/Info-actividad.plist"; [ "$(plutil -extract CFBundleIdentifier raw "$OUT/Info-actividad.plist")" = ai.sociovirtual.mi.beta.actividad ] || falla "bundle id de la extension inesperado"; fi
  unzip -l "$IPA" > "$OUT/ipa.lst"
  for f in Assets.car PrivacyInfo.xcprivacy capacitor.config.json public/index.html PlugIns/SocioVirtualActividad.appex/Info.plist; do grep -q "Payload/SocioVirtual.app/$f" "$OUT/ipa.lst" || falla "falta $f dentro del .ipa"; done
  ! grep -q '_CodeSignature/CodeResources$' <(grep -v 'Frameworks/' "$OUT/ipa.lst") || log "aviso: el .ipa trae firma (no deberia)"
  unzip -p "$IPA" 'Payload/SocioVirtual.app/capacitor.config.json' > "$OUT/capacitor.config.dentro-del-ipa.json"
  { echo "frameworks:"; grep -o 'Payload/SocioVirtual.app/Frameworks/[^/]*\.framework/$' "$OUT/ipa.lst" || echo "(ninguno)"; echo "extensiones:"; grep -o 'Payload/SocioVirtual.app/PlugIns/[^/]*\.appex/$' "$OUT/ipa.lst"; } > "$OUT/contenido-del-ipa.txt"
  cat "$OUT/contenido-del-ipa.txt"
  ( cd "$OUT" && shasum -a 256 "SocioVirtual${CANAL:+-$CANAL}-$V-build$B-SIN-FIRMAR.ipa" > sha256.txt && cat sha256.txt )
fi
ls -la "$OUT"
