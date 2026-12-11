#!/usr/bin/env bash
# Vuelve el arbol de ios/App la app BETA (otro bundle id, "Mi Socio B" bajo el icono, icono con banda BETA). Solo lo llama build-ios.sh cuando CANAL=beta y solo toca la copia de trabajo del
# build (en Codemagic, que es descartable): la app de la tienda no se toca. Uso: variante-beta.sh <capacitor-mi/ios/App>   (ver BETA.md)
set -euo pipefail
# sed -i no es igual en macOS y Linux: se edita a un archivo nuevo y se mueve (sin dejar .bak dentro de las fuentes)
sedf() { local f="${@: -1}"; local a=("${@:1:$#-1}"); sed "${a[@]}" "$f" > "$f.nuevo" && mv "$f.nuevo" "$f"; }
APP="${1:?falta la carpeta ios/App}"
NOMBRE="Mi Socio B"
# 1) bundle ids y perfiles (los perfiles solo importan al firmar: el build sale sin firma y lo firma el box)
sedf \
  -e 's/PRODUCT_BUNDLE_IDENTIFIER: ai\.sociovirtual\.mi\.iphone\.actividad/PRODUCT_BUNDLE_IDENTIFIER: ai.sociovirtual.mi.beta.actividad/' \
  -e 's/PRODUCT_BUNDLE_IDENTIFIER: ai\.sociovirtual\.mi\.iphone$/PRODUCT_BUNDLE_IDENTIFIER: ai.sociovirtual.mi.beta/' \
  -e 's/PROVISIONING_PROFILE_SPECIFIER: "Mi Socio Virtual Actividad App Store"/PROVISIONING_PROFILE_SPECIFIER: "Mi Socio B Actividad App Store"/' \
  -e 's/PROVISIONING_PROFILE_SPECIFIER: "Mi Socio Virtual App Store"/PROVISIONING_PROFILE_SPECIFIER: "Mi Socio B App Store"/' \
  "$APP/project.yml"
grep -q 'PRODUCT_BUNDLE_IDENTIFIER: ai.sociovirtual.mi.beta$' "$APP/project.yml" && grep -q 'PRODUCT_BUNDLE_IDENTIFIER: ai.sociovirtual.mi.beta.actividad' "$APP/project.yml" || { echo "variante-beta: no cambio los bundle ids" >&2; exit 1; }
! grep -q 'ai.sociovirtual.mi.iphone' "$APP/project.yml" || { echo "variante-beta: quedo un bundle id de la tienda en project.yml" >&2; exit 1; }
# 2) nombre bajo el icono (la app y la extension) y en los textos traducidos
sedf -E "s#(<key>CFBundle(DisplayName|Name)</key><string>)Mi Socio Virtual(</string>)#\1$NOMBRE\3#" "$APP/App/Info.plist"
sedf -E "s#(<key>CFBundleDisplayName</key><string>)Mi Socio Virtual(</string>)#\1$NOMBRE\2#" "$APP/SocioVirtualActividad/Info.plist"
for f in "$APP/App/es.lproj/InfoPlist.strings" "$APP/App/en.lproj/InfoPlist.strings"; do sedf -E "s#^(\"CFBundle(DisplayName|Name)\" = \")Mi Socio Virtual(\";)#\1$NOMBRE\3#" "$f"; done
[ "$(grep -c "$NOMBRE" "$APP/App/Info.plist")" = 2 ] && [ "$(grep -c "\"$NOMBRE\"" "$APP/App/es.lproj/InfoPlist.strings")" = 2 ] || { echo "variante-beta: no cambio el nombre" >&2; exit 1; }
# 3) icono con la banda BETA
cp "$APP/Beta/icon-1024.png" "$APP/App/Assets.xcassets/AppIcon.appiconset/icon-1024.png"
echo "variante-beta: bundle ai.sociovirtual.mi.beta, nombre '$NOMBRE', icono con banda BETA"
