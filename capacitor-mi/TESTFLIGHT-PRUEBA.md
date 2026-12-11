# Dos apps en el iPhone de Tiago: la de la tienda y la de prueba (Mi Socio B), sin publicar dos veces

Decisión de Tiago (10-dic-2026, 17:42): quiere tener las dos apps a la vez en el iPhone, "para estar seguro de que la que está funcionando está funcionando bien", sin publicar dos veces ni manejar versiones.
- **Mi Socio Virtual** (`ai.sociovirtual.mi.iphone`): la de la tienda, la que ven los clientes. No se toca hasta el "va".
- **Mi Socio B** (`ai.sociovirtual.mi.beta`, "Mi Socio B" bajo el ícono, ícono con banda naranja "BETA"): la de prueba, con lo nuevo. Se instala por TestFlight al lado de la otra.

## Cómo llega una prueba al iPhone de Tiago
- La rama de prueba es **`ios-prueba`** (sale de `main` más lo nativo en curso). Para probar algo: commit en `ios-prueba` (merge, nunca force-push).
- La unidad de usuario del box `prueba-ios.timer` (cada 10 min) corre `scripts/prueba-ios-actualizar.sh`: si `origin/ios-prueba` tiene un commit nuevo, compila **las dos apps del mismo commit** en una sola cola de Codemagic (workflow `ios-compilar-doble`, rama `capacitor-ios-prueba` del repo `banco-mi-build`), las firma en el box (`iphone-mi/scripts/firmar-ipa-en-el-box.sh`, con `CANAL=beta` para la beta) y las sube:
  - **Mi Socio B** a TestFlight de la app beta (id 6845690865), grupo interno "Equipo Socio Virtual" con acceso a todos los builds: le llega sola a Tiago (`scripts/testflight-grupo.py verificar` lo mira).
  - **Mi Socio Virtual** a TestFlight de la app principal (id 6838723464), también al grupo interno "Equipo Socio Virtual" (acceso a todos los builds). Tiago pidió tener la app normal desde TestFlight para elegir versión en "Versiones anteriores" (0.4.4 = la de la tienda, 0.4.5, las que vengan), con las actualizaciones automáticas de esa app apagadas en TestFlight. Queda en Apple lista para el "va".
- Versión: la de `version.json` (hoy 0.4.5, la misma para iPhone, Android y web). Build: minutos UTC desde el 1-dic-2025 al empezar la corrida de ese commit (la misma numeración que `publicar-mi.sh`; siempre creciente y mayor que el de la tienda). **Las dos apps llevan el mismo número de build.**
- User agent de Mi Socio B: `SocioVirtualClientesiPhone/<versión> MiSocioB/<versión>` (la marca `MiSocioB/` se agrega con `CANAL=beta` en `capacitor.config.js`; la app de la tienda lleva solo `SocioVirtualClientesiPhone/<versión>`). Con esa marca nginx le sirve la web nueva a la beta.
- Una sola corrida a la vez. Cada etapa (compilado, firmado, subido a cada app) deja una marca en `~/.local/state/maquina/prueba-ios/corridas/<commit>/`: un reintento sigue donde quedó y no recompila ni sube dos veces. Si Codemagic deja el build en espera más de 2 h lo cancela y reintenta 30 min después (3 intentos por commit; un commit nuevo reinicia la cuenta). Las fallas se avisan en #machine-fixes (primer y último intento). Tarda unos 20 min de compilado más la cola de Codemagic (hoy 40 min o más) y 5 a 20 min de Apple por cada app.
- Un commit que no toca nada de lo que entra a las apps (documentos, esta unidad, los scripts de firma y subida) no genera builds nuevos: la unidad lo anota y sigue.
- Log: `~/.local/state/maquina/prueba-ios/prueba-ios.log`. Nunca manda nada a revisión de Apple ni a Play.

## Cómo es la variante beta
`scripts/build-ios.sh` con `CANAL=beta` llama a `scripts/variante-beta.sh`, que sobre la copia de trabajo del build cambia los bundle ids y perfiles de `ios/App/project.yml`, el nombre (Info.plist de la app y de la extensión, `InfoPlist.strings`) y el ícono (`ios/App/Beta/icon-1024.png`, generado del ícono de la tienda con `scripts/icono-beta.py`). Sin `CANAL`, el build es el de siempre. Perfiles de firma: "Mi Socio B App Store" y "Mi Socio B Actividad App Store" (creados por la API, en `~/.config/apple/appstoreconnect/`).

## El "va" de Tiago: sacar ESE build a las tiendas
Solo con el "va" de Tiago. El build es el de la app principal que subió la unidad: la última corrida de `ios-prueba` que Tiago probó con Mi Socio B (el número de build lo dicen `tiendas_versiones` o `apple_estado`: versión 0.4.5, build N). Como la app principal ya está en Apple, el "va" no compila nada de iPhone.
1. Integrar a `main` lo que se probó (fast-forward o merge normal, gate verde) para que la tienda salga de `main`.
2. Android con ese mismo número: `capacitor-mi/scripts/publicar-mi.sh --version 0.4.5 --solo android --build N --pista internal` (escribe `version.json` en `{0.4.5, N}`).
3. iPhone: `apple_mandar_revision` con `version=0.4.5`, `build=N`, las notas y `mandar=true` (primero en seco). Es el mismo .ipa que ya está en Apple.
4. Android a producción con `play_promover` cuando corresponda; verificar con `tiendas_versiones` que App Store, Play y web queden en 0.4.5 build N.

## Apagar
- Pausa: `touch ~/.local/state/maquina/prueba-ios/PAUSA` (borrarlo la reactiva). Apagada: `systemctl --user disable --now prueba-ios.timer`.
- A mano, una vuelta: `systemctl --user start prueba-ios.service`; en seco (no compila, no sube, no avisa): `PRUEBA_SECO=1 bash ~/.local/state/maquina/prueba-ios/repo/capacitor-mi/scripts/prueba-ios-actualizar.sh`.

## Historia
Primero fue Mi Socio B sola (canal beta), después una sola app (D-2761, 16:24) y por último estas dos (17:42). Registro de Mi Socio B en App Store Connect: id 6845690865.
