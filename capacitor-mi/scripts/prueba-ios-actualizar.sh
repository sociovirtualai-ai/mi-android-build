#!/usr/bin/env bash
# prueba-ios-actualizar.sh · la actualizacion sola de TestFlight para probar lo nativo del iPhone sin que Tiago maneje versiones. La corre la unidad systemd de usuario prueba-ios.timer cada 10 min (ver ../TESTFLIGHT-PRUEBA.md).
# Si origin/ios-prueba tiene un commit nuevo, compila en UNA cola de Codemagic las dos apps de ese commit (workflow ios-compilar-doble, mismo numero de build en las dos), las firma en el box y:
#   - Mi Socio B (ai.sociovirtual.mi.beta, "Mi Socio B" con ICONO BETA, la que se instala al lado de la de la tienda) -> TestFlight de la beta, grupo interno "Equipo Socio Virtual" (le llega sola a Tiago);
#   - Mi Socio Virtual (la app de siempre, ai.sociovirtual.mi.iphone) -> TestFlight de la app principal, tambien en el grupo interno (acceso a todos los builds): Tiago la instala desde TestFlight y elige la version en "Versiones
#     anteriores" (0.4.4 = la de la tienda, 0.4.5, las que vengan), con las actualizaciones automaticas de esa app apagadas. Queda en Apple lista para el "va" (mandarla a revision sin compilar).
# NUNCA manda nada a revision de Apple ni a Play. Una sola corrida a la vez (flock). Cada etapa deja una marca en corridas/<commit>/: un reintento sigue donde quedo (no recompila ni sube dos veces).
# Una falla se avisa en #machine-fixes (primer y ultimo intento) y se reintenta hasta 3 veces (30 min entre intentos); un commit nuevo reinicia la cuenta.
# Apagar: touch ~/.local/state/maquina/prueba-ios/PAUSA  o  systemctl --user disable --now prueba-ios.timer
# Todo el cuerpo va dentro de main(): este archivo vive en la copia de trabajo que se actualiza a origin/ios-prueba, y bash lee el script de a pedazos (asi se puede cambiar a mitad de corrida sin romperla).
set -Eeuo pipefail
EST="${PRUEBA_ESTADO:-$HOME/.local/state/maquina/prueba-ios}"; REPO="$EST/repo"; LOG="$EST/prueba-ios.log"; RAMA=ios-prueba
URL=https://github.com/sociovirtual-ai/banco-mi.git
APP_B=6845690865      # Mi Socio B en App Store Connect (la principal, 6838723464, es el default de subir-build-api.py)
export PATH="$HOME/.local/bin:/usr/local/bin:/usr/bin:/bin"
export RCODESIGN="${RCODESIGN:-$HOME/.local/share/prueba-ios/bin/rcodesign}"
SECO="${PRUEBA_SECO:-0}"        # 1: prueba en seco, no compila, no firma, no sube, no avisa
log() { printf '%s %s\n' "$(date -u +%FT%TZ)" "$*" | tee -a "$LOG" >&2; }
AVISAR="${PRUEBA_AVISAR:-svt canal escribir --quien maquina machine-fixes}"   # (PRUEBA_AVISAR y PRUEBA_ESTADO solo se cambian en las pruebas)
avisar() { [ "$SECO" = 1 ] && { log "(seco) aviso: $*"; return 0; }; $AVISAR "$*" >/dev/null 2>&1 || log "no pude avisar a #machine-fixes"; }

main() {
  mkdir -p "$EST"; exec 9>"$EST/lock"
  trap 'log "error inesperado en la linea $LINENO (se reintenta en la proxima vuelta del timer)"; exit 0' ERR
  flock -n 9 || exit 0                                    # ya hay una corrida (compilar puede tardar horas si Codemagic deja el build en espera)
  [ -e "$EST/PAUSA" ] && exit 0
  if [ ! -d "$REPO/.git" ]; then git clone -q --branch "$RAMA" --single-branch "$URL" "$REPO"; fi
  cd "$REPO"
  git fetch -q origin "$RAMA"
  local sha corto; sha=$(git rev-parse "origin/$RAMA"); corto=${sha:0:7}
  [ "$(cat "$EST/ultimo-sha" 2>/dev/null || true)" = "$sha" ] && exit 0      # las dos ya estan en TestFlight
  # backoff por commit: 3 intentos, 30 min entre uno y otro
  local n=0 t=0
  if [ "$(cut -d' ' -f1 "$EST/intentos" 2>/dev/null || true)" = "$sha" ]; then n=$(cut -d' ' -f2 "$EST/intentos"); t=$(cut -d' ' -f3 "$EST/intentos"); fi
  [ "$n" -ge 3 ] && exit 0
  [ $(( $(date +%s) - t )) -lt 1800 ] && [ "$n" -gt 0 ] && exit 0
  # un commit que no toca nada de lo que entra a las apps (documentos, esta unidad, scripts de firma y subida) no genera builds nuevos
  local previo; previo=$(cat "$EST/ultimo-sha" 2>/dev/null || true)
  if [ -n "$previo" ] && git cat-file -e "$previo^{commit}" 2>/dev/null && git diff --quiet "$previo" "$sha" -- capacitor-mi/ios capacitor-mi/stickers capacitor-mi/www capacitor-mi/package.json capacitor-mi/package-lock.json capacitor-mi/capacitor.config.js capacitor-mi/version.json capacitor-mi/scripts/build-ios.sh capacitor-mi/scripts/variante-beta.sh capacitor-mi/scripts/icono-beta.py capacitor-mi/ci/codemagic-ios.yaml; then
    echo "$sha" > "$EST/ultimo-sha"; log "origin/$RAMA $corto: sin cambios en lo que entra a las apps desde ${previo:0:7}, no se compila"; exit 0
  fi
  [ "$SECO" = 1 ] && { log "(seco) origin/$RAMA $corto: compilaria las dos apps, las firmaria y las subiria a TestFlight (las dos al grupo interno)"; exit 0; }

  git checkout -q --detach "$sha"; git clean -fdxq
  echo "$sha $((n + 1)) $(date +%s)" > "$EST/intentos"
  local run="$EST/corridas/$corto"; mkdir -p "$run"
  # numero de build: minutos UTC desde el 1-dic-2025, igual que publicar-mi.sh (nunca baja, siempre mayor que el de la tienda); se fija una vez por commit para que un reintento no cambie de numero
  [ -s "$run/build" ] || echo $(( ( $(date -u +%s) - $(date -u -d 2025-12-01 +%s) ) / 60 )) > "$run/build"
  local build; build=$(cat "$run/build")
  etapa=compilar
  fallar() { log "FALLA en '$etapa' (commit $corto, intento $((n + 1)) de 3). Detalle: $run"
    if [ "$n" = 0 ] || [ "$n" = 2 ]; then avisar "TestFlight de prueba del iPhone: fallo '$etapa' al actualizar con el commit $corto de la rama $RAMA (intento $((n + 1)) de 3$([ "$n" = 2 ] && echo ', no reintento hasta que haya un commit nuevo' || echo ', reintento en 30 min')). Log: ~/.local/state/maquina/prueba-ios/prueba-ios.log y $run"; fi
    exit 0; }
  trap fallar ERR

  if [ ! -e "$run/compilado" ]; then
    log "origin/$RAMA $corto: intento $((n + 1)), compilando las dos apps en Codemagic (build $build)"
    bash capacitor-mi/scripts/compilar-ios.sh --flujo ios-compilar-doble --rama-build capacitor-ios-prueba --build "$build" --cancelar-al-vencer --salida "$run" > "$run/compilar.log" 2>&1
    ls "$run"/ios-compilar-doble-SocioVirtual-"$(node -p "require('./capacitor-mi/version.json').version")"-build"$build"-SIN-FIRMAR.ipa "$run"/ios-compilar-doble-SocioVirtual-beta-*-build"$build"-SIN-FIRMAR.ipa > /dev/null
    touch "$run/compilado"
  fi
  local sinP sinB; sinP=$(ls "$run"/ios-compilar-doble-SocioVirtual-[0-9]*-SIN-FIRMAR.ipa | head -1); sinB=$(ls "$run"/ios-compilar-doble-SocioVirtual-beta-*-SIN-FIRMAR.ipa | head -1)

  etapa=firmar
  [ -e "$run/firmado" ] || {
    bash iphone-mi/scripts/firmar-ipa-en-el-box.sh "$sinP" "$run/MiSocioVirtual-firmado.ipa" > "$run/firmar-principal.log" 2>&1
    CANAL=beta bash iphone-mi/scripts/firmar-ipa-en-el-box.sh "$sinB" "$run/MiSocioB-firmado.ipa" > "$run/firmar-beta.log" 2>&1
    touch "$run/firmado"; }

  etapa=subir-beta
  if [ ! -e "$run/subido-beta" ]; then
    python3 -I capacitor-mi/scripts/testflight-grupo.py verificar > "$run/grupo.log" 2>&1 || log "aviso: $(head -c 300 "$run/grupo.log" | tr '\n' ' ')"
    SV_APP_ID=$APP_B python3 -I iphone-mi/scripts/subir-build-api.py "$run/MiSocioB-firmado.ipa" --grupo "Equipo Socio Virtual" > "$run/subir-beta.log" 2>&1
    touch "$run/subido-beta"; log "origin/$RAMA $corto: Mi Socio B SUBIDA a TestFlight, grupo interno ($(tail -1 "$run/subir-beta.log" | head -c 160))"
  fi
  etapa=subir-principal
  if [ ! -e "$run/subido-principal" ]; then
    python3 -I iphone-mi/scripts/subir-build-api.py "$run/MiSocioVirtual-firmado.ipa" --grupo "Equipo Socio Virtual" > "$run/subir-principal.log" 2>&1
    touch "$run/subido-principal"; log "origin/$RAMA $corto: Mi Socio Virtual SUBIDA a TestFlight (grupo interno), lista para el va ($(tail -1 "$run/subir-principal.log" | head -c 160))"
  fi
  trap - ERR
  echo "$sha" > "$EST/ultimo-sha"; rm -f "$EST/intentos"
  rm -f "$sinP" "$sinB"                                   # los sin firmar no se vuelven a usar; los firmados quedan en la corrida
}
main "$@"
exit 0
