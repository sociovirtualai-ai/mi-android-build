# Piloto: Mi Socio Virtual con Capacitor 8 y la web remota (`server.url`)

Fecha: 26-nov-2026. Mandato de Tiago (12:28): "Evaluá ese Capacitor y qué desventajas o ventajas tiene, a ver si podríamos aplicarlo o no, y si no implicaría hacer todo desde cero".
Qué se midió: si el modo `server.url` anda para nosotros. No es la app final.
La segunda corrida (sección 8) verificó los arreglos. Qué NO se midió está marcado en cada punto. Lo que dice "no medido" es una hipótesis, no un dato.

## 1. Resumen

- **Anda.** La web remota `https://mi.sociovirtual.ai/tiago/` carga dentro de Capacitor 8.6.3 en un emulador Android 15, con la cookie de canal y con el puente nativo (`window.Capacitor`) disponible desde la página remota.
- **No empezamos de cero.** El Swift y el Kotlin de hoy se reusan como complementos (plugins propios). Lo que cambia es la raíz del proyecto y el protocolo entre la web y la cáscara.
- **Capacitor no elimina "hacer cada función dos veces" en todo.** Lo elimina en lo que ya tiene plugin oficial o comunitario. Lo que es solo nuestro (barra de pestañas con Liquid Glass, Live Activity, hoja de Google) sigue siendo Swift, y en Android no existe o es otro código. Lo que sí queda en uno solo es la interfaz que ve la web.
- **Hallazgos de la primera corrida (los tres se arreglaron y se midieron en la segunda, ver sección 8):**
  1. `PushNotifications.register()` sin `google-services.json` **mata la app**. Con la guarda nativa ahora rechaza la promesa y la app sigue viva.
  2. Una cookie puesta por la web se perdía si el sistema mataba la app enseguida. Con `flush` ahora sobrevive a 0,5 s, 3 s y 40 s.
  3. Las llaves de acceso no existían en esa WebView. Con `setWebAuthenticationSupport` existen y llegan al Credential Manager del sistema. La mediación condicional (autocompletar de passkeys) da **false**.
  4. Extra: los links a otro origen (Google) se abrían en Chrome suelto. Con un plugin de ~15 líneas se abren en Custom Tab y la app vuelve a su página.
- **Riesgo que no se mide con un emulador:** la doc de Capacitor dice que `server.url` "is not intended for use in production" y el research 12 lo desaconseja por la guía 4.2 de Apple. Hoy la cáscara de iPhone ya es una web remota en un WKWebView y está en TestFlight, así que el riesgo ya lo tenemos. Lo que lo compensa son las funciones nativas reales (barra, Live Activity, push, biometría).

## 2. Qué se construyó

Carpeta `capacitor-mi/` (rama `capacitor-piloto`):

- `package.json`: Capacitor 8.6.3 (no la 9 rc) y los plugins pedidos: app 8.1.2, haptics 8.0.2, keyboard 8.0.6, status-bar 8.0.4, splash-screen 8.0.2, browser 8.0.5, push-notifications 8.1.3 y `@capgo/capacitor-native-biometric` 8.9.3.
- `capacitor.config.json`: appId `ai.sociovirtual.mi`, appName "Mi Socio Virtual", `server.url` `https://mi.sociovirtual.ai/tiago/`, `webContentsDebuggingEnabled`.
- `android/`: generado con `npx cap add android` en MAIN. `targetSdk 36`, `compileSdk 36`, `minSdk 24` (lo trae la plantilla; `evidencia/build/datos.txt`).
- `scripts/MainActivity.java`, `GuardedPush.java` y `ExternoPlugin.java`: complementos propios. Cookie `sv_mi=tiago` antes de cargar (como `ponerCanal()` de android-mi), `flush` de cookies, WebAuthn, push protegido y links externos en Custom Tab.
- `scripts/build-en-main.sh`: el trabajo que corre en MAIN (npm, `cap add`, `cap sync`, Gradle `assembleDebug`). `ci/build-gh.sh` hace lo mismo en el runner de GitHub (se usó en la segunda corrida).
- `ci/`: el workflow y el script de medición (`medir.mjs`) que corren en GitHub.
- `evidencia/`: capturas, `resultados.json`, logcat.

Cómo se compiló: `granja enviar` a MAIN, `--requiere os=linux`. La compilación de Gradle tardó 11 min 8 s con MAIN cargada (apk de debug de 8,7 MB, `evidencia/build/`). Sin llave de subida, sin tocar `~/.config/google-play`, sin subir nada a Play.

Cómo se midió: GitHub Actions de la cuenta sociovirtualai-ai, repo privado `banco-mi-build`, rama `capacitor-piloto`, runner Ubuntu con emulador Android 15 (API 35, x86_64, KVM) y WebView 124.0.6367.219. Se habla con la página por Chrome DevTools Protocol (webview debugging). Corrida completa: https://github.com/sociovirtualai-ai/banco-mi-build/actions/runs/45856517555 (se canceló al final porque el proceso de medición no cerraba el websocket; todos los pasos ya habían terminado y el artefacto se subió).

Límites de la medición:
- Un emulador, una sola versión de WebView (124). En teléfonos reales el WebView se actualiza y puede dar otro resultado.
- No se probó el login completo (requiere recibir el código por WhatsApp).
- La web medida es `/tiago/`; no se tocó.

## 3. Resultados a-e

### a) Carga `/tiago/` y la cookie de canal

Resultado: **anda.** Al tocar Entrar, la pantalla dice "Te mandamos un código por WhatsApp".

Evidencia (`evidencia/corrida-completa/resultados.json`):
- `a_url`: `https://mi.sociovirtual.ai/tiago/`; `a_texto_inicial`: "Mi Socio Virtual Mirá cómo viene tu empresa con tu Operante y hablale desde acá. Entrar".
- `a_cookies_cdp` (por CDP, que ve las HttpOnly): `sv_mi` con valor `tiago`, `httpOnly: true`, `secure: true`, no de sesión.
- `a_texto_despues`: "Mi Socio Virtual Te mandamos un código por WhatsApp Tu número de WhatsApp +54 Mandarme el código por WhatsApp"; `a_dice_codigo_por_whatsapp: true`.
- Capturas: `a1-carga.png` y `a2-despues-de-entrar.png`.

Control (sin la cookie): se borró `sv_mi` por CDP, se recargó y se tocó Entrar. `g_control_texto`: "TU OPERANTE Tu email Te mandamos un código de 8 dígitos para entrar. Sin contraseña."; `g_control_dice_codigo_por_whatsapp: false`. O sea que la cookie es la que decide el ingreso por WhatsApp, y el complemento de 12 líneas la deja puesta a tiempo. Captura: `g-control-sin-cookie.png`.

### b) `window.Capacitor` en la página remota

Resultado: **existe y anda desde la página remota**, sin que la web cargue nada de Capacitor.

- `b_capacitor`: `existe: true`, `getPlatform: "android"`, `isNativePlatform: true`, `Plugins` y `PluginHeaders` con los doce: App, SystemBars, Keyboard, SplashScreen, Haptics, CapacitorCookies, WebView, NativeBiometric, StatusBar, CapacitorHttp, PushNotifications, Browser.
- Ojo: el puente nativo solo trae `Capacitor.Plugins.<Nombre>`. `registerPlugin` es `undefined`. Una web que empaqueta `@capacitor/core` (lo normal) lo agrega ella. No lo pude medir: el intento de cargar `@capacitor/core` desde jsdelivr dentro de la página no cargó (`b2_core_inyectado`: "no cargo (CSP o red)").

| Llamada desde la página | Resultado medido |
|---|---|
| `App.getInfo()` | `{name:"Mi Socio Virtual", id:"ai.sociovirtual.mi", build:"1", version:"1.0"}` |
| `Haptics.impact({style:"MEDIUM"})` | resolvió sin error (el emulador no vibra, no se pudo sentir) |
| `StatusBar.setStyle({style:"DARK"})` y `"LIGHT"` | resolvieron sin error; `getInfo()` da `{visible:true, style:"LIGHT", overlays:true, height:51}`. El cambio visual no se midió |
| `NativeBiometric.isAvailable()` | respondió `{isAvailable:false, deviceIsSecure:false, errorCode:3}` (el emulador no tiene biometría ni bloqueo de pantalla: la llamada anda, el valor es el esperado) |
| `Browser.open({url:"https://example.com/"})` | abrió una Custom Tab (`CustomTabActivity` arriba de todo), con `BACK` volvió a `ai.sociovirtual.mi/.MainActivity`, llegó el evento `browserFinished` (1) y la página siguió en `https://mi.sociovirtual.ai/acceso/` con `Capacitor=true`. Captura `b-browser-abierto.png` (la pestaña salió en blanco a los 9 s; la prueba es la actividad) |
| `Keyboard.getResizeMode()` | `UNIMPLEMENTED`: ese método es solo de iOS, no es una falla |
| `PushNotifications.checkPermissions/requestPermissions` | `{receive:"granted"}` (con el permiso dado por `adb`) |
| `PushNotifications.register()` | de serie, sin `google-services.json`: **mata la app**. Con la guarda nativa: rechaza con `FCM_NO_CONFIGURADO` y la app sigue viva (punto 6.1) |

### c) Una cookie puesta por la web sobrevive a `am force-stop`

Resultado: **con el arreglo, sobrevive en los tres casos.** Sin el arreglo (primera corrida) se perdía a 0 s y a 3 s.
Se puso con `document.cookie` `piloto_cN=...; Max-Age=86400; Secure` y su par `__Host-piloto_cN`.

| Caso | Sin arreglo (corrida 45856517555) | Con arreglo (corrida 45866426044, API 35 y 36) |
|---|---|---|
| c1: `force-stop` enseguida (457 a 695 ms después de que volvió el `set`) | perdidas | **sobreviven** (3 de 3 emuladores; `sobrevive_piloto_c1` y `sobrevive_Host_piloto_c1` true) |
| c2: al fondo (HOME), 3 s y `force-stop` | perdidas | **sobreviven** (3 de 3) |
| c3: 40 s y `force-stop` | sobrevive | **sobrevive** (3 de 3) |

- El arreglo está en `scripts/MainActivity.java`: `CookieManager.flush()` en `onPause` y cada 100 ms mientras la app está al frente.
- Por qué cada 100 ms y no solo en `onPause`: `am force-stop` no llama a `onPause`. Con 500 ms (primer intento) c1 se seguía perdiendo (519 y 717 ms de margen, API 35: `evidencia/segunda-corrida-1/`). Con 100 ms sobrevivió las tres veces.
- "0 s" real no se mide: entre que la web pone la cookie y el `force-stop` pasaron 457 a 695 ms por la ida y vuelta de CDP. Un kill a los 50 ms podría perderla.
- Costo del `flush` cada 100 ms: no medido (no escribe si no hay cambios, pero no lo verifiqué ni medí batería).
- Una persona real que cierra la app desliza (pasa por `onPause`), así que el caso que importa es c2.
- No medido: una sesión real de login y las cookies de sesión sin vencimiento (se pierden al reiniciar la app; la cáscara de iPhone hoy las pasa a 30 días en `alIrseAlFondo`).

### d) `window.PublicKeyCredential` (llaves de acceso)

Resultado: **sin el cambio no existe; con el cambio existe, pero la mediación condicional da false.**

| | Primera corrida (sin el cambio) | Segunda (con `setWebAuthenticationSupport`) |
|---|---|---|
| `typeof window.PublicKeyCredential` | `"undefined"` (WebView 124) | `"function"` en WebView 124 (API 35) y en WebView 133 (API 36) |
| `PublicKeyCredential.isUserVerifyingPlatformAuthenticatorAvailable()` | no existe | `true` (124 y 133) |
| `PublicKeyCredential.isConditionalMediationAvailable()` | no existe | **`false`** (124 y 133) |
| `getClientCapabilities()` (solo WebView 133) | no existe | `conditionalGet: false`, `conditionalCreate: false`; las extensiones (`credProps`, `hmacCreateSecret`, etc.) en true |
| `navigator.credentials.get({publicKey, rpId:"mi.sociovirtual.ai"})` | no aplica | queda esperando (sin credencial) y **abre el selector del sistema** (`com.android.credentialmanager/.CredentialSelectorActivity`): la petición llega al Credential Manager |

- El cambio: en `MainActivity.java`, tras crear la WebView, si `WebViewFeature.WEB_AUTHENTICATION` está soportada se llama `WebSettingsCompat.setWebAuthenticationSupport(settings, WEB_AUTHENTICATION_SUPPORT_FOR_APP)`. Logcat: `SVPiloto: webauthn: feature=WEB_AUTHENTICATION soportada=true` y `activado para la app` (124 y 133). Se usó reflexión solo para no atar la compilación; las constantes y el método existen en androidx.webkit 1.14.
- Para la app actual **android-mi** el cambio es el mismo (usa androidx.webkit 1.14.0). La línea que le falta, en `crearWeb()` de `MainActivity.kt`, después de `val s = w.settings`:
  `if (WebViewFeature.isFeatureSupported(WebViewFeature.WEB_AUTHENTICATION)) WebSettingsCompat.setWebAuthenticationSupport(s, WebSettingsCompat.WEB_AUTHENTICATION_SUPPORT_FOR_APP)`
  (hoy hay 0 menciones de WebAuthn en ese archivo). Es una inferencia: no compilé ni medí android-mi.
- Lo que significa `isConditionalMediationAvailable() = false`: sirve el diálogo modal ("Entrar con llave de acceso" con un botón). **No sirve el autocompletado de passkeys en el campo de texto** (conditional UI). La web tiene que ofrecer un botón, no depender del autofill.
- No medido: crear o usar una llave real (el emulador no tiene credenciales ni biometría) y `assetlinks.json`: `https://mi.sociovirtual.ai/.well-known/assetlinks.json` responde **404** (lo consulté el 26-nov a las 17:02), así que para que Android asocie la app con el dominio hay que publicarlo (con la firma de la app). Es un cambio en el servidor de mi.*, no se tocó. Si ese archivo hace falta para WebView en modo "app" no lo probé.
- Capturas: `evidencia/segunda-corrida-2/*/d-passkeys.png`.

### e) Navegar a `/acceso/` y volver a `/tiago/`

Resultado: **el puente sigue.**

- `e_acceso`: URL `https://mi.sociovirtual.ai/acceso/`, título "Entrar · Mi Socio Virtual", `capacitor: true`, `App.getInfo()` responde.
- `e_vuelta`: de vuelta en `/tiago/`, `capacitor: true`, `App.getInfo()` y `Haptics.impact` responden.
- `e_history_back`: `history.back()` anda y mantiene el puente.
- Capturas `e1-acceso.png` y `e2-vuelta-tiago.png`.

### Extra: el inicio de Google (`/acceso/google`)

Resultado: **con el plugin `SVExterno` abre en Custom Tab y vuelve a la app.** Sin él (corrida 45856517555) abría Chrome suelto (`ChromeTabbedActivity`).

- Implementación: `ExternoPlugin.java`, ~15 líneas (lo que hace `abrirAfuera` de android-mi). Capacitor le pregunta a cada plugin en `Bridge.launchIntent` (`Plugin.shouldOverrideLoad`); si el link es https y no es `mi.sociovirtual.ai`, abre `CustomTabsIntent` y devuelve `true`. Necesitó `androidx.browser:browser:1.9.0` en `android/app/build.gradle`.
- Evidencia (3 emuladores, API 35 con y sin Firebase y API 36): `f_google_cima` = `com.android.chrome/.../customtabs.CustomTabActivity`; la WebView queda en `https://mi.sociovirtual.ai/acceso/`. Captura `f-acceso-google.png` (pantalla "Sign in with Google" dentro de la Custom Tab).
- **A dónde vuelve:** con BACK (cerrar la Custom Tab) vuelve a `ai.sociovirtual.mi/.MainActivity` (`f_google_cima_tras_back`), la página sigue en `/acceso/` y `window.Capacitor` sigue ahí (`f_google_pagina_al_volver`). Captura `f2-tras-volver.png`.
- **Lo que no se pudo medir:** terminar el login con una cuenta de Google. El callback vuelve a `https://mi.sociovirtual.ai/...` dentro de la Custom Tab. Para que el sistema reabra la app solo haría falta un App Link, y `assetlinks.json` da 404 hoy. Entonces la vuelta sería cerrar la Custom Tab a mano y que la web mire el resultado en el servidor (como hace hoy la cáscara de iPhone: la web pide el flujo, el servidor guarda el resultado). Esa parte depende de cómo está armada la web y no se probó.
- Una Custom Tab no es "la hoja del sistema" de iPhone (`ASWebAuthenticationSession`), pero es lo mismo que usa android-mi hoy.

## 4. Qué se pierde o se rompe

| Qué | Efecto | Arreglo |
|---|---|---|
| `register()` de push sin `google-services.json` | La app se cierra (FATAL EXCEPTION en el hilo `CapacitorPlugins`) | **Arreglado y medido**: guarda nativa `GuardedPush` (6.1) |
| Cookies de la web sin `flush` | Se pierden si matan la app en los primeros segundos | **Arreglado y medido**: `flush` en `onPause` y cada 100 ms |
| Llaves de acceso | No existían en el WebView medido | **Arreglado y medido**: `setWebAuthenticationSupport`. Queda: la mediación condicional da false y falta `assetlinks.json` (404) |
| Links externos | Abrían en Chrome, no en Custom Tab | **Arreglado y medido**: `ExternoPlugin` |
| Plantilla de Capacitor | `allowBackup="true"`, sin `networkSecurityConfig`, sin permiso de micrófono, sin `FileProvider` propio, ni el `windowSoftInputMode`/`singleTask` finos de android-mi | Se vuelven a poner en el manifest (son archivos, no código) |
| Protocolo web-cáscara | La web hoy mira `window.svIphone` y `webkit.messageHandlers.svIphone` (lo vi en el chunk de entrada del JS publicado de `/tiago/`; `svAndroid` no apareció ahí y no busqué en los demás chunks); pasa a mirar `Capacitor.getPlatform()` y los plugins | Un adaptador en la web (lo hace otra sesión; no se tocó) |
| Versionado de la web | La web se actualiza sola y puede llamar a un plugin que un binario viejo no tiene | Mirar `Capacitor.isPluginAvailable(...)` y `App.getInfo().build`, como hoy con `svIphone.barra` |
| Seguridad | El puente nativo se inyecta en toda página del origen cargado. Un script de terceros o un XSS en mi.sociovirtual.ai podría llamar a los plugins | Hoy `svIphone`/`svAndroid` exponen acciones puntuales (archivo, barra, Face ID, push). Con Capacitor la página puede llamar a **todos** los plugins instalados: la superficie es mayor. Mitigación: CSP estricta en la web, `allowNavigation` mínimo y no instalar plugins que no se usan |
| Doc de Capacitor | "server.url is not intended for use in production" | Riesgo de producto, no medible en emulador. Ver 7 |
| Apple 4.2 | Lo que ya dice el research 12 | Las funciones nativas de la sección 5 son lo que lo sostiene |

No medido (queda como hipótesis): micrófono (`getUserMedia` en la WebView de Capacitor necesita `RECORD_AUDIO` en el manifest y el manejo de permisos del `WebChromeClient`), selector de archivos y cámara, descargas y compartir, ventanas nuevas (`target=_blank`), pantalla de "Sin conexión" (`server.errorPath` existe en la config), recuperación si muere el proceso de render, botón atrás.

## 5. Mapa de funciones: qué plugin resuelve cada una

Leyenda: **oficial** (plugin de Capacitor), **comunitario** (nombre) o **propio** (a escribir; con las líneas de Swift/Kotlin que se reusan).
Líneas: `iphone-mi/SocioVirtual/*.swift` suman 1.530 (con Compartido) y la extensión 76; `android-mi/.../MainActivity.kt` tiene 548.

| Función | iPhone hoy | Android hoy | Con Capacitor |
|---|---|---|---|
| Cargar la web y guardar sesión (cookies) | `WebVista.swift`: `WKWebView` con `websiteDataStore .default` | `crearWeb()` | Núcleo de Capacitor (medido). La cookie de canal `sv_mi`: **propio**, `MainActivity.java` 12 líneas (medido), en iPhone `HTTPCookieStore.setCookie` antes de cargar, ~6 líneas nuevas |
| Cookies de sesión a 30 días | `alIrseAlFondo()`, ~15 líneas | `flush()` en `onPause` | **Propio**: se reusan esas ~15 líneas Swift. En Android el `flush` ya está escrito y medido (`MainActivity.java`) |
| Señal "soy la app" (`window.svIphone`/`svAndroid`) | JS inyectado, `WebVista.swift` líneas 69 a 78 | `addDocumentStartJavaScript` | **Oficial**: `Capacitor.isNativePlatform()` + `App.getInfo()` (medido). La config `appendUserAgent` reemplaza el sufijo del user agent |
| Origen configurable (`origen-nativo.txt`, `-SVOrigen`) | `Controlador.origen`, ~30 líneas | `elegirOrigen()` | **Propio, en el script**: el script de build escribe `server.url` en `capacitor.config.json` desde `origen-nativo.txt` (~10 líneas de shell) |
| Barra de estado según `theme-color` | `leerTema()`, ~25 líneas | `vigia` + `aplicarBarras()` | **Oficial** `@capacitor/status-bar` (medido que responde) + la web llama `setStyle` al cambiar de tema |
| Teclado y área segura | región de teclado de SwiftUI | `OnApplyWindowInsetsListener` + `ime` | **Oficial** `@capacitor/keyboard` + config; Capacitor 8 maneja edge-to-edge (la captura `a1-carga.png` muestra la barra de estado respetada). Teclado real no medido |
| Pantalla de carga con el isotipo latiendo | `CargaLogo.swift` 102 líneas + `CuadrosIsotipo.swift` 53 | tema de arranque | **Oficial** `@capacitor/splash-screen` para lo estático. La animación ya la dibuja la propia web (`.arranque` inline en el HTML de `/tiago/`), por lo que `CargaLogo.swift` se podría soltar. Si se quiere nativa: **propio**, reuso íntegro |
| Barra de pestañas nativa con Liquid Glass | `BarraNativa.swift` 295 líneas | no existe | **Propio, el más grande.** No hay plugin que reemplace al `UITabBarController` raíz. Estimo que se reusan unas 230 de las 295 líneas (pestañas, globitos, latido por cuadros, mensajes con la web). Hay que reescribir la raíz: pasa de SwiftUI a un `UITabBarController` que contiene al `CAPBridgeViewController` |
| Face ID / huella | `pedirFaceID()` + `biometria()`, ~50 líneas | no tiene | **Comunitario**: `@capgo/capacitor-native-biometric` (medido en Android: responde; iOS no medido). Se sueltan esas ~50 líneas |
| Google en hoja segura | `abrirGoogle()` con `ASWebAuthenticationSession`, ~35 líneas | Custom Tabs (`abrirAfuera`) | **Propio.** `@capacitor/browser` oficial abre Custom Tab (medido) o `SFSafariViewController`, pero no devuelve la sesión a la app como `ASWebAuthenticationSession`. Se reusan las ~35 líneas. Hay plugins comunitarios genéricos, no evalué ninguno |
| Links externos afuera | `decidePolicyFor` | `shouldOverrideUrlLoading` + `abrirAfuera` | **Oficial** `@capacitor/browser` (medido) + **propio** `ExternoPlugin` ~15 líneas para la navegación automática (medido: Custom Tab; ver extra de 3) |
| Ventanas nuevas y diálogos JS | `createWebViewWith`, `runJavaScript*Panel` | `onCreateWindow`, `onJs*` | Diálogos: el núcleo de Capacitor los maneja (no medido). Ventanas nuevas: **propio** si hace falta, ~25 líneas de `onCreateWindow` |
| Micrófono (notas de voz) | `requestMediaCapturePermission` | `onPermissionRequest` + permiso | Núcleo + manifest/`Info.plist` (no medido) |
| Adjuntar archivos y cámara | `WKWebView` nativo | `onShowFileChooser` + `FileProvider` | Núcleo de Capacitor (no medido); `@capacitor/camera` si se quiere más control |
| Descargas con hoja de compartir | `WKDownload`, ~25 líneas | `alBajar` + `svAndroidPuente` + `FileProvider`, ~60 líneas | **Oficial** `@capacitor/filesystem` + `@capacitor/share` (no están en el piloto; la web llama con los bytes). Las descargas por URL: **propio**, se reusan las líneas de hoy |
| Notificaciones push (token, tocar abre el chat, con la app al frente) | `AppDelegado` + `pedirNotificaciones()`, ~60 líneas en `Actividad.swift` | no tiene | **Oficial** `@capacitor/push-notifications`: `registration`, `pushNotificationActionPerformed` (abrir chat) y `presentationOptions`. En Android necesita `google-services.json` (sin él, el plugin de serie mata la app; con `GuardedPush` solo rechaza, punto 6.1) y FCM v1 en el servidor, que no existe hoy |
| Live Activity "Operante está pensando" | `Actividad.swift` 187 + `ActividadWidget.swift` 76 + `PensandoAtributos.swift` 14 | no tiene (Android 16 Live Update es otra cosa) | **Propio** (el widget es Swift sí o sí). Se reusa casi todo; se suma una clase `CAPPlugin` de ~40 líneas que reemplaza al `messageHandler`. Hay plugins comunitarios de Live Activities, no evalué ninguno |
| Aviso de versión nueva (SideStore) | `Version.swift` 43 líneas | no tiene | **Se suelta.** Con las tiendas lo manejan Apple y Google |
| Pantalla "Sin conexión" con Reintentar | `mostrarSinConexion()` | `mostrarAviso()` | **Config** `server.errorPath` + un HTML local en `www/` (no medido); se reusa el texto |
| Botón atrás de Android | no aplica | `OnBackPressedCallback` | **Oficial** `@capacitor/app` evento `backButton` (no medido) |
| Diagnóstico en Debug | `Depuracion.swift` 95 líneas | `WebView.setWebContentsDebuggingEnabled` | Config `webContentsDebuggingEnabled` (medido: sirvió para todo este piloto); `Depuracion.swift` queda para la barra nativa |
| Entitlements, `PrivacyInfo.xcprivacy`, textos de permisos | archivos del proyecto | `AndroidManifest.xml` | Se copian tal cual al proyecto iOS de Capacitor (`cap add ios`). El push, Associated Domains y los perfiles de firma no cambian |
| Passkeys | entitlement ya preparado | no está prendido | Android: ver d). iPhone: no cambia (Associated Domains) |

Lectura rápida de las 23 filas: 5 se resuelven con plugin oficial, 1 con comunitario (biometría), 6 son núcleo, configuración o archivos que se copian, 4 quedan como complemento propio grande (barra de pestañas, Live Activity, hoja de Google, cookies a 30 días; en Android ya hay tres propios chicos escritos y medidos: cookies, push protegido y Custom Tab) y el resto son mixtas (plugin oficial más un retoque propio chico) o se sueltan (aviso de versión). Los propios reusan el código que ya existe. Los porcentajes de reuso de líneas son estimaciones mías, no medidas.

## 6. Los hallazgos con más detalle

### 6.1 Push sin `google-services.json`: el plugin de serie **mata la app**; con la guarda no

Primera corrida (corridas 45855347226, 45856517555 y la API 35 sin guarda efectiva de la segunda). Logcat:

```
E Capacitor: Caused by: java.lang.IllegalStateException: Default FirebaseApp is not initialized in this process ai.sociovirtual.mi. Make sure to call FirebaseApp.initializeApp(Context) first.
E Capacitor:   at com.google.firebase.messaging.FirebaseMessaging.getInstance(FirebaseMessaging.java:120)
E Capacitor:   at com.capacitorjs.plugins.pushnotifications.PushNotificationsPlugin.register(PushNotificationsPlugin.java:114)
E AndroidRuntime: FATAL EXCEPTION: CapacitorPlugins
```

La excepción cae en un hilo nativo: no se puede atajar desde JS. La app reabre bien después (no queda estado roto).

**Prueba 1: un `google-services.json` de prueba con datos falsos** (`scripts/google-services.falso.json`, project_id `piloto-falso`, clave `AIzaSyFALSO...`; no se commitea dentro de `android/`). Resultado: **ya no muere.** `register()` resuelve y llega el evento `registrationError` con "Please set a valid API key..." (Firebase se inicializa y falla en forma asíncrona). `b_push_app_viva: true`, `z_fatales: "0"`. Es decir que con el archivo puesto, aunque sea falso, no hay crash; con datos reales entregaría el token.

**Prueba 2: sin ningún archivo, con guarda nativa** (`scripts/GuardedPush.java`, ~30 líneas). Subclase de `PushNotificationsPlugin` con el mismo nombre. Si `FirebaseApp.getApps()` está vacío, `register()` **no llama a Firebase**: manda el evento `registrationError` y rechaza la promesa con el código `FCM_NO_CONFIGURADO`. Si hay configuración, sigue al plugin de serie.
- Resultado en API 35 (WebView 124) y API 36 (WebView 133): `b_push_register` = `{"ok":false,"error":"FCM no configurado (falta google-services.json)","codigo":"FCM_NO_CONFIGURADO"}`; `b_push_eventos` = `{"error":"FCM no configurado ..."}`; `b_push_app_viva: true`; `b_push_fatales: ""`; `z_fatales: "0"`. Logcat: `SVPiloto: push: Firebase no configurado, register() rechazado sin llamar a Firebase`.
- Con el archivo falso presente, el mismo apk con la guarda dice `push: Firebase configurado, register() sigue al plugin de serie` y no crashea.
- Detalle que costó una corrida: el plugin hay que registrarlo **después** de `super.onCreate()` con `getBridge().registerPlugin(GuardedPush.class)`. `BridgeActivity` agrega los plugins de `capacitor.plugins.json` después de los que se registran antes y el último con el mismo nombre gana. Registrado antes, el de serie pisaba a la guarda y la app seguía cayendo (`evidencia/segunda-corrida-1/`).
- Lo que anda sin Firebase: `checkPermissions` y `requestPermissions`.
- iPhone: `register()` entrega el token de APNs sin Firebase, como hoy. No medido (sin Mac).
- No medido: recibir un push real en Android (necesita proyecto de Firebase real y FCM v1 en el servidor).

### 6.2 Cookies

Ver c). Era un hueco de pocas líneas, pero de los que pasan desapercibidos: la web "anda" y la sesión no queda. Quedó arreglado y medido.

## 7. Cuánto llevaría pasar el iPhone

Es una estimación, **sin compilar iPhone**. Tiempo de la máquina (agentes en paralelo), rango corto.

| Pieza | Qué es | Estimado |
|---|---|---|
| Proyecto iOS | `npx cap add ios` (SPM), copiar entitlements, `PrivacyInfo`, `Info.plist` y los íconos del proyecto actual; bundle `ai.sociovirtual.mi.iphone`; cookie de canal | 1 a 2 h |
| Barra nativa | Pasar `BarraNativa.swift` a plugin y raíz `UITabBarController` con `CAPBridgeViewController`; globitos, latido, esconder con teclado | 3 a 4 h (la parte difícil: la raíz de la app cambia) |
| Live Activity | Extensión sin cambios + clase `CAPPlugin` que reemplaza al `messageHandler` | 1 a 2 h |
| Google y cookies a 30 días | Reusar `abrirGoogle()` y `alIrseAlFondo()` como plugin | 1 h |
| Biometría y push | Plugins `native-biometric` y `push-notifications`; el token de APNs sigue yendo por el servidor de hoy | 1 h |
| Adaptador en la web | `svIphone` / `svAndroid` a `Capacitor` (barra, Face ID, actividad, push, versión) con detección de funciones | 2 h (otra sesión; la web no se tocó acá) |
| Pruebas | Simulador de iOS con capturas y un envío real de push por TestFlight | 2 h **si hay Mac** |

- Total: del orden de **1 día de máquina**, con tres agentes en paralelo (barra, actividad, adaptador web).
- Lo que lo frena no es el código: es **dónde compilar iOS**. Hoy el corredor Mac de la granja figura revocado y sin latido (`granja estado`), y el LEEME de iphone-mi dice que GitHub no tiene minutos de macOS hasta el 1-dic. Sin Mac no hay forma de ver el Liquid Glass ni la isla.
- Durante el pase, el iPhone actual sigue andando (regla "siempre uno funcionando"): se arma el Capacitor en paralelo en otra rama y se cambia cuando la barra y la isla se vean igual.

## 8. Segunda corrida (verificación de los arreglos)

La cola de MAIN seguía trabada (el trabajo `montaje` de otra sesión llevaba más de 45 min), así que se compiló con el runner Linux de GitHub, como se indicó.

Cómo: workflow `capacitor-piloto` en `banco-mi-build`, rama `capacitor-piloto`. Un job `compilar` (JDK 21, `npm install`, `cap sync`, `gradlew assembleDebug`, ~3,5 min) con dos variantes del apk (sin `google-services.json` y con el falso) y un job `emulador` en tres emuladores con KVM: API 35 sin Firebase (WebView 124), API 36 sin Firebase (WebView 133) y API 35 con el archivo falso. Mismas mediciones por CDP.

- Primera pasada de la segunda corrida (https://github.com/sociovirtualai-ai/banco-mi-build/actions/runs/45864418702, `evidencia/segunda-corrida-1/`): `flush` cada 500 ms: c2 y c3 sobrevivieron, c1 no (519 y 717 ms). WebAuthn: sí. Push con archivo falso: sin crash. Push sin archivo: **seguía cayendo** porque la guarda estaba registrada antes que el plugin de serie. Links de Google: ya en Custom Tab.
- Segunda pasada (https://github.com/sociovirtualai-ai/banco-mi-build/actions/runs/45866426044, `evidencia/segunda-corrida-2/`): `flush` cada 100 ms y la guarda registrada después de `super.onCreate()`. Todo en verde en los tres emuladores.

| Pedido | Resultado | Evidencia (`resultados.json`) |
|---|---|---|
| 1. Cookies a 0 s, 3 s y 40 s | **Sobreviven las tres** en 3 de 3 emuladores | `c_c1_despues_force_stop_inmediato`, `c_c2_...`, `c_c3_...`; `c_c1_ms_entre_volver_el_set_y_el_force_stop` = 457, 556 y 695 |
| 2. WebAuthn | `PublicKeyCredential` existe (`function`); `isConditionalMediationAvailable()` = **false**; el selector del sistema se abre | `d_PublicKeyCredential`, `d_cima_tras_get`, `1_svpiloto_webauthn` |
| 3. Push no mata la app | Con archivo falso: no muere. Sin archivo y con guarda nativa: no muere y rechaza con `FCM_NO_CONFIGURADO` | `b_push_register`, `b_push_eventos`, `b_push_app_viva`, `z_fatales` |
| 4. `/acceso/google` en Custom Tab | **Sí** (`CustomTabActivity`); BACK vuelve a la app en `/acceso/` con el puente vivo | `f_google_cima`, `f_google_cima_tras_back`, `f_google_pagina_al_volver` |

Límites: sigue siendo emulador (x86_64, sin biometría, sin credenciales, sin Google Play). No se hizo un login real con Google ni un push real.

Lo que cambió en el código (todo en `capacitor-mi/scripts/`, que `build-en-main.sh` y `ci/build-gh.sh` copian dentro de `android/`):
- `MainActivity.java`: cookie de canal, `flush` (en `onPause` y cada 100 ms), WebAuthn, registro de `GuardedPush` (después de `super.onCreate`) y de `ExternoPlugin`.
- `GuardedPush.java` (nuevo), `ExternoPlugin.java` (nuevo).
- `android/app/build.gradle`: `implementation "androidx.browser:browser:1.9.0"`.

## 9. Cómo quedaría UN solo script de versiones para las dos tiendas

Hoy hay dos caminos: iPhone (`enviar-a-la-granja.sh` en la Mac, `firmar-ipa-en-el-box.sh` en el box y `subir-build-api.py` a TestFlight, con `MARKETING_VERSION` en `project.yml`) y Android (`android-mi.yml` con `-Pversion_name` y `-Pversion_code`, y subida manual a Play; no hay un script de subida en el repo).

Con Capacitor queda un proyecto y una versión. Propuesta `scripts/publicar-mi.sh [--version 0.4.0] [--solo android|ios]`:

1. **Versión (una sola fuente).** `capacitor-mi/VERSION` con el semver y `versiones.json`. El número de build se calcula una vez: minutos UTC desde el 1-ene-2026 (lo que ya hace android-mi para `versionCode`), y vale para `versionCode` de Android y `CFBundleVersion` de iOS. El script frena si el build no es mayor que el último publicado o si el árbol de git está sucio.
2. **Sincronizar una vez.** `npm ci` y `npx cap sync`, en MAIN.
3. **Android (granja, `os=linux`).** `./gradlew bundleRelease -Pversion_name=$V -Pversion_code=$B` y se genera el `.aab` sin firmar.
4. **iOS (granja, `os=macos`).** `xcodebuild archive` con `CODE_SIGNING_ALLOWED=NO MARKETING_VERSION=$V CURRENT_PROJECT_VERSION=$B` y el `.ipa` sin firmar (lo que hoy hace `enviar-a-la-granja.sh`).
5. **Firmar en el box.** `.ipa` con `firmar-ipa-en-el-box.sh` (rcodesign, perfiles y certificado de `~/.config/apple`). `.aab` con `jarsigner`/`apksigner` y la llave de subida de `~/.config/google-play`. Ningún secreto sale del box.
6. **Subir.** TestFlight con `subir-build-api.py` (ya existe, sigue el procesamiento de Apple). Google Play con un `subir-play.py` **nuevo** (API `androidpublisher`: `edits.insert`, `bundles.upload`, `tracks.update` en `internal`, `commit`). Pide una cuenta de servicio de Play, o sea una credencial nueva: requiere OK de Pedro, que es el dueño de la cuenta.
7. **Cerrar.** Tag `mi-v$V+$B`, línea en el ESTADO del frente y una tabla con el estado de cada tienda (procesando, listo, en revisión).

Lo que no necesita el script: la web. Con `server.url` cada deploy de la web llega a las dos apps sin tienda. Un binario nuevo solo hace falta cuando cambia algo nativo (un plugin, la barra, el manifest). Por eso el número de versión del binario cuenta solo la superficie nativa, y la web decide qué usar mirando `App.getInfo().build` y `isPluginAvailable`.

## 10. Estado de los pasos y lo que falta

- Hecho con evidencia: 1 (proyecto `capacitor-mi/`), 2 (apk de debug en MAIN por la granja, 11 min 8 s; la segunda corrida se compiló en GitHub), 3 a-e (más el extra de Google y el control sin cookie), 4 (este informe) y la segunda corrida de los cuatro pedidos de la central.
- Falta (no medido): login real completo con Google, crear o usar una llave de acceso real, `assetlinks.json` publicado (hoy 404), push real por FCM, micrófono, adjuntos, descargas, teclado real, costo en batería del `flush` cada 100 ms, un teléfono real y todo iPhone.
- Los commits de la carpeta están en la rama `capacitor-piloto` del worktree (nada integrado a master ni empujado a `sociovirtual-ai/banco-mi`). En `sociovirtualai-ai/banco-mi-build` solo existe la rama `capacitor-piloto` con el workflow, `capacitor-mi/` (sin evidencia) y los apk como artefactos de las corridas.
- Los apk de debug de la segunda corrida: artefactos `apk-sin` y `apk-falso` de la corrida 45866426044 (y `/home/ec2-user/.claude-aasdk/jobs/a6b034e4/tmp/piloto-cap/res5/apk-sin/sin.apk`). El de MAIN (primera versión) quedó en `/home/ec2-user/.claude-aasdk/jobs/a6b034e4/tmp/piloto-cap/salida1/out/app-debug.apk`.

## 11. Release 0.4.0 (26-nov-2026): la app de Android que va a Play

Mandato de Tiago (26-nov, 12:28 y 12:43): "Unificá todo... Probar esta versión en Capacitor y migrar a Capacitor. No quiero perder cosas nativas de cada dispositivo." Decisión D-1858: Capacitor 8 cargando la web remota `https://mi.sociovirtual.ai/tiago/`.
Esto reemplaza a `android-mi/` (que no se tocó). Todo lo de esta sección se midió sobre el .apk de release (R8 activo), firmado con una llave de prueba descartable que se genera en la corrida y se borra. La llave de subida no se usó.

### 11.1 Qué es la 0.4.0

- `applicationId` `ai.sociovirtual.mi`, nombre "Mi Socio Virtual", ícono adaptativo del isotipo oficial (de `identidad-operante.../logo/svg/sv-isotipo-currentcolor.svg`, la carpeta que cita `ops/internas/marca/ESTADO.md`) y pantalla de arranque con el mismo isotipo (claro y oscuro).
- `versionName` **0.4.0**, `versionCode` **498783** (Play ya tiene la 0.3.1 con 498782). `minSdk` 26, `targetSdk` 36, `allowBackup` false, `networkSecurityConfig` sin texto plano (solo localhost y 10.0.2.2), R8 y `shrinkResources` activos (`mapping.txt` se guarda junto al .aab para Play). Verificado con `aapt` en el .apk (`evidencia/release-0.4.0/datos-del-paquete.txt`, `manifest-claves.txt`).
- Permisos (todos se usan): `INTERNET`, `RECORD_AUDIO` y `MODIFY_AUDIO_SETTINGS` (notas de voz), `POST_NOTIFICATIONS` (avisos), `VIBRATE` (háptico), `USE_BIOMETRIC` y `USE_FINGERPRINT` (biometría), y los de FCM (`ACCESS_NETWORK_STATE`, `WAKE_LOCK`, `c2dm.RECEIVE`). **La cámara no se declara a propósito:** sacar una foto va por la app de cámara del sistema (`ACTION_IMAGE_CAPTURE`) y, si se declarara sin tener el permiso concedido, esa app falla con `SecurityException`. Es lo que ya hace android-mi.
- Un solo número de versión para las dos tiendas: `capacitor-mi/version.json` (`version` y `build`). Lo leen `capacitor.config.js` (el sufijo del user agent), `android/app/build.gradle` (`versionName` y `versionCode`) y la prueba. iPhone lo va a leer del mismo archivo cuando se pase (`CFBundleShortVersionString` y `CFBundleVersion`). Para subir de versión se edita ese archivo y nada más.
- `capacitor-mi/scripts/compilar-android.sh [--donde gh|main] [--sin-pruebas]` compila el **.aab y el .apk SIN firmar** y, con `gh` (el camino que se usó), también los prueba en emuladores API 35 y 36. Usa el runner Linux de GitHub de `banco-mi-build` (rama `capacitor-piloto`) con la llave `GH_ACTIONS_SOCIOVIRTUAL_AI_GMAILCOM`, que se lee como variable y no se imprime. Con `main` encola un trabajo de la granja (`os=linux`); **esa ruta no se corrió** (la cola de MAIN estaba ocupada en la corrida anterior y alcanzó con GitHub).
- Salida de la corrida final (https://github.com/sociovirtualai-ai/banco-mi-build/actions/runs/45875291324): `MiSocioVirtual-0.4.0-build498783-SIN-FIRMAR.aab` (3,3 MB), el `.apk` (2,3 MB), `mapping-0.4.0-build498783.txt`, `sha256.txt` y `datos-del-paquete.txt`. Copia local para la central: `/home/ec2-user/.claude-aasdk/jobs/a6b034e4/tmp/cap-android/entrega/` (el artefacto de GitHub vence a los 30 días).
- Firebase: `google-services.json` real del proyecto `sociovirtual-ai` (la app `ai.sociovirtual.mi` ya está registrada). Va como secreto cifrado `GOOGLE_SERVICES_JSON_B64` del repo `banco-mi-build`; `build-android-release.sh` lo escribe en `android/app/` solo durante la compilación y lo borra al terminar (también cubre `GOOGLE_SERVICES_JSON` por si se compila en la granja con `--secreto`). No está en git ni en ningún log. El .apk lleva adentro los identificadores de Firebase como cualquier app (no son secretos).
- La firma la hace la central en el box con la llave de subida: el .aab sale sin firma a propósito.

### 11.2 Qué cambió en el código respecto del piloto

- `scripts/*.java` desaparecen: `android/app/src/main/java/ai/sociovirtual/mi/` es ahora la fuente (ya no se copia nada antes de compilar). `MainActivity.java` (ciclo de vida, canal, área segura, barras, atrás, flush), `SVCliente.java` (links de afuera, sin conexión, proceso de la web caído), `SVChrome.java` (ventanas nuevas, micrófono, adjuntos), `Descargas.java`, `GuardedPush.java` (sin cambios de fondo). `ExternoPlugin` se retiró: lo reemplaza `SVCliente`, que distingue la página principal de un iframe (el plugin abría Custom Tab también para iframes).
- `capacitor.config.json` pasó a `capacitor.config.js` para leer la versión de `version.json`.
- Se borraron los scripts del piloto (`build-en-main.sh`, `ci/build-gh.sh`, workflow `capacitor-piloto`): quedan en el historial de git; la evidencia del piloto sigue en `evidencia/` y en las secciones 1 a 10.

### 11.3 Resultados en emulador (API 35 con WebView 124 y API 36 con WebView 133, imágenes Google APIs)

Evidencia: `evidencia/release-0.4.0/api35/` y `api36/` (`resultados.json`, capturas, logcat). Cada fila cita la clave de `resultados.json`.

| Pedido | Resultado | Clave |
|---|---|---|
| Release tal cual (A) | Instala, `versionName 0.4.0`, `versionCode 498783`, `targetSdk 36`, `minSdk 26`, sin `DEBUGGABLE`, arranca en 4 a 6 s, carga `/tiago/`, cookie `sv_mi` en disco, 0 fatales. La **depuración web apagada no se pudo demostrar con un socket**: en estas imágenes (userdebug, `adb root`) el WebView abre `webview_devtools_remote_<pid>` aunque la app la tenga apagada, así que la prueba no distingue. Sí está apagada por configuración: el `assets/capacitor.config.json` del .apk de release trae `"webContentsDebuggingEnabled": false` (verificado con `unzip -p`) y la B solo cambia eso a true. Falta probarlo en un teléfono de producción | `A_*` |
| Carga `/tiago/`, Entrar lleva a WhatsApp | Sí. En instalación limpia la web muestra primero la presentación (Saltar / Siguiente); tras "Saltar" y "Entrar": "Te mandamos un código por WhatsApp" | `2_dice_codigo_por_whatsapp` = true |
| Cookie de canal | `sv_mi=tiago`, HttpOnly, Secure, no de sesión, en una instalación limpia (`pm clear`) | `3_cookie_sv_mi_instalacion_limpia` |
| Capacitor y plugins en la página remota | `getPlatform` android; plugins App, Browser, CapacitorCookies, CapacitorHttp, Haptics, Keyboard, NativeBiometric, PushNotifications, SplashScreen, StatusBar, SystemBars, WebView. `App.getInfo` = 0.4.0 / 498783 | `4_*` |
| Señales de la app | `window.svAndroid` = `{"version":"0.4.0","build":"498783","barra":0}`; user agent con `SocioVirtualClientesAndroid/0.4.0`; `svAndroidPuente` = object | `4_senal_*` |
| Cookies tras `force-stop` | c2 (HOME, 3 s) y c3 (40 s): **sobreviven en 2 de 2**. c1 (kill a los 66 a 108 ms de poner la cookie): **se pierde en 2 de 2**; con 303 a 390 ms (corridas anteriores, API 35) sobrevivió. O sea: el volcado cada 100 ms no cubre un kill en menos de ~150 ms. No es un caso de uso real (el usuario desliza y pasa por `onPause`) | `5_*` |
| `PublicKeyCredential` | `function`, `isUserVerifyingPlatformAuthenticatorAvailable` true, mediación condicional **false**, `navigator.credentials.get` abre el selector del sistema (`CredentialSelectorActivity`) | `6_*` |
| Push con el Firebase real | `register()` resuelve y llega el evento `registration` con un **token FCM real**: 142 caracteres, prefijos `cdiV8V` (API 35) y `dIxxOX` (API 36). Sin crash | `7_push_token_o_error` |
| Push sin Firebase (variante solo de prueba, nunca se publica) | `register()` rechaza con `FCM_NO_CONFIGURADO` y la app sigue viva, 0 fatales | `C_push_*` |
| Google en Custom Tab | `/acceso/google` abre `CustomTabActivity`; con atrás vuelve a la app y la página sigue (la web redirige `/acceso/google` a `/tiago/` en esta WebView); `window.open` a otro origen y navegar a otro origen también abren Custom Tab y la página no se mueve | `8_*` |
| Adjuntar | El selector ofrece "Camera" y "Media picker" (API 35) o "Photos & videos" (API 36) | `9_*` |
| Descarga | URL (con la cookie) y blob (por el puente): en las dos aparece la hoja de compartir (`ChooserActivityLauncher`) y el archivo queda en `cache/descargas/<uuid>/` | `10_*` |
| Link externo | Ver Google arriba | `8_*` |
| Atrás | Desde `/acceso/` vuelve a `/tiago/`; en la primera página (pila de 1) sale a la pantalla de inicio | `11_*` |
| Rotar | 412x839 a 863x360 y vuelta, el proceso sigue y la marca puesta en la página sigue (no recargó) | `12_*` |
| Modo oscuro | `prefers-color-scheme` pasa a dark y vuelve, sin recargar (la marca sigue). La web de `/tiago/` no cambia de colores sola (su `data-theme` queda en `light`): eso es de la web, no de la app | `13_*` |
| Área segura y teclado | La página arranca debajo de la barra de estado y encima de la barra de gestos; con el teclado, `innerHeight` baja de 839 a 571 | `14_*`, capturas `B14-teclado.png` |
| Sin conexión | Con la red cortada se ve "Sin conexión / Reintentar" (captura); al volver la red y reabrir la app carga la web sola | `15_*`, `B15-*.png` |
| Costo del volcado de cookies cada 100 ms | App quieta al frente 30 s: 0,13 a 0,22 s de CPU (0,43 % y 0,73 % de un núcleo) en el emulador. Batería real no medida | `16_*` |
| Ruta interna de Capacitor | `fetch('/_capacitor_file_/...')` desde la página da 404 | `4_ruta_interna_de_capacitor_cortada` |

Nota: `A_sockets_de_depuracion_web` da 1 socket del pid de la app en la variante A por lo que se explica en la fila de arriba (imagen userdebug); no es evidencia de que esté prendida en producción.

### 11.4 Hallazgos de esta ronda

1. **La descarga de blobs de android-mi no funciona contra la web de hoy.** La web envuelve `window.fetch` y rechaza todo lo que no sea del mismo origen (`ErrorRed: Solo se pide al mismo origen`), `blob:` incluido. android-mi lee el blob con `fetch`. En la 0.4.0 se lee con `XMLHttpRequest` (medido: funciona). **Sigue sin probarse** una exportación real de la web (un PDF o un Excel de verdad), solo un blob de prueba creado en la página.
2. **La pantalla "Sin conexión" de android-mi se borraba sola** (`onPageFinished` limpiaba el aviso porque la página de error de Chromium termina con la URL que falló), así que al volver la red no se reintentaba. Corregido (el aviso se limpia al empezar un intento nuevo) y medido.
3. **Atrás en la primera página** de una actividad raíz: en Android 12+ el comportamiento estándar es pasar a la pantalla de inicio, y es lo que hace (medido).
4. **Superficie del puente.** Capacitor sirve archivos locales y un proxy HTTP en rutas `/_capacitor_*` del origen cargado; con la web remota no se usan y se cortan en `SVCliente` (404). La superficie de plugins sigue siendo mayor que la de `svAndroid`: mitigar con CSP en la web y no sumar plugins que no se usen.
5. **El WebView de Capacitor no inyecta variables CSS de área segura** porque se apagó `SystemBars.insetsHandling`; la web no las necesita en Android (el padding es nativo, como en android-mi).

### 11.5 Paridad android-mi contra capacitor-mi

| Función | android-mi (Kotlin) | capacitor-mi (0.4.0) | Estado |
|---|---|---|---|
| Cookie de canal `sv_mi` (se pone antes de cargar) | `ponerCanal()` | `MainActivity.ponerCanal()` antes de `super.onCreate`; medido en instalación limpia (`3_cookie_sv_mi_instalacion_limpia`: `sv_mi=tiago`, HttpOnly, Secure) | igual |
| Señal `window.svAndroid` | `addDocumentStartJavaScript` | igual, registrado en `load()` antes de que Capacitor cargue la página (medido: `{"version":"0.4.0","build":"498783","barra":0}`) | igual |
| Señal user agent `SocioVirtualClientesAndroid/<versión>` | `userAgentString +=` | `android.appendUserAgent` en `capacitor.config.js`, con la versión de `version.json` (medido) | igual |
| Puente `svAndroidPuente` (blob de descarga) | `addWebMessageListener` | igual (medido: `typeof window.svAndroidPuente` = object) | igual |
| Micrófono solo para la página propia | `onPermissionRequest` | `SVChrome.onPermissionRequest` (mismo criterio: solo audio, solo origen propio, cámara denegada) | igual. No medido con una nota de voz real |
| Adjuntar con Cámara y Fotos | `onShowFileChooser` + `FileProvider` | `SVChrome.onShowFileChooser` (selector con la app de cámara del sistema y el selector de fotos; medido) | igual |
| Descargas con hoja de compartir (URL con cookie y blob) | `alBajar` | `Descargas.java` (el blob se lee con XHR, ver hallazgos) | igual (medido en las dos: la hoja de compartir aparece con la URL y con el blob) |
| Links externos afuera (Custom Tab) | `abrirAfuera` | `MainActivity.abrirAfuera` desde `SVCliente` y `SVChrome` (medido: navegación, `window.open` y `/acceso/google`; la página queda donde estaba) | igual |
| Ventanas nuevas (`target=_blank`, `window.open`) | `onCreateWindow` | `SVChrome.onCreateWindow` | igual |
| Botón atrás | `OnBackPressedCallback` | igual (medido) | igual |
| Tema claro/oscuro sin recargar | `uiMode` en `configChanges` | igual, más `Theme.AppCompat.DayNight` y `values-night` (medido: `prefers-color-scheme` cambia y la marca de la página sigue) | igual |
| Barra de estado según `theme-color` | `vigia` cada 1,5 s | igual | igual |
| Área segura y teclado | `OnApplyWindowInsetsListener` | igual sobre el contenedor de la WebView, con `SystemBars.insetsHandling = disable` (medido: la página arranca debajo de la barra de estado y con el teclado `innerHeight` baja de 839 a 571) | igual |
| Pantalla "Sin conexión" con Reintentar | `mostrarAviso()` | `SVCliente.mostrarAviso()` (medido) | igual |
| Si muere el proceso de la web | recrea la WebView | recrea la actividad | igual en intención; no medido |
| Origen para pruebas (`--es SVOrigen`) | `elegirOrigen` | igual (solo `*.sociovirtual.ai` en release) | igual; no medido |
| Pantalla de arranque | tema + ícono | tema `Theme.SplashScreen` con el isotipo oficial, sin la de Capacitor | igual |
| Ícono | de la marca | isotipo oficial (carpeta `identidad-operante.../logo`), adaptativo | igual |
| `allowBackup=false`, sin texto plano, R8, targetSdk 36, minSdk 26 | sí | sí (medido con aapt en el .apk) | igual |
| Cookies a disco (flush) | `onPause` | `onPause` y cada 100 ms al frente | mejor (sobrevive a `force-stop` a los 3 s y a los 40 s; ver costo) |
| Llaves de acceso (WebAuthn) | no estaba prendido | `setWebAuthenticationSupport` | mejor (`PublicKeyCredential` existe; autocompletar condicional da false) |
| Push (FCM) | no tenía | `@capacitor/push-notifications` con el Firebase real y `GuardedPush` | mejor (token FCM real medido) |
| Biometría | no tenía | `@capgo/capacitor-native-biometric` | mejor (la llamada responde; sin biometría en el emulador) |
| Vibración / barra de estado / teclado / app | no tenía | plugins oficiales | mejor |
| Superficie de plugins hacia la web | 3 acciones (`svAndroid`, puente) | todos los plugins instalados | falta (más superficie; mitigación: rutas `/_capacitor_*` cortadas, solo plugins usados, CSP en la web) |
| Cookies de sesión sin vencimiento a 30 días (como iPhone) | no | no | falta (tampoco lo hace android-mi) |

Lectura: las 20 funciones de android-mi están (igual), 5 son mejores que android-mi y 2 faltan (superficie de plugins y cookies de sesión a 30 días, esta última tampoco la tenía android-mi).

### 11.6 Lo que no se midió

- Depuración web apagada en el release medida desde afuera (solo se verificó la configuración del .apk; en la imagen de prueba el WebView la abre igual).
- Una nota de voz real (el micrófono se probó solo por el permiso y la política), una exportación real, `RenderProcessGone`, `--es SVOrigen`, el `Reintentar` por toque (se probó la recuperación al volver a la app).
- Un teléfono real, otras versiones de WebView, batería.
- Login real completo con Google, crear o usar una llave de acceso real, `assetlinks.json` (sigue en 404).
- Recibir un push real de una notificación enviada desde el servidor (solo el token).
- Compilar por MAIN (`--donde main`).
- Que Play acepte el .aab firmado con la llave de subida: lo hace la central.

## 12. iPhone con Capacitor 8 (T-348, D-1858, 26-nov-2026)

Mandato de Tiago: la misma app en iPhone, Android y web; el iPhone pasa a Capacitor 8 cargando la web remota y NO pierde nada de la app de hoy (barra Liquid Glass, Face ID cada vez que lo pide, avisos, Live Activity, chats, logo de carga). Sale como build aparte en TestFlight y no reemplaza a la actual hasta que Tiago la pruebe. La web no se toca: la app expone exactamente el mismo `window.svIphone`.

### 12.1 Qué se hizo

- `capacitor-mi/ios/`: proyecto iOS de Capacitor 8.6.3 (SPM, `CapApp-SPM`). Bundle `ai.sociovirtual.mi.iphone`, extensión de la Live Activity `ai.sociovirtual.mi.iphone.actividad`, `server.url` `https://mi.sociovirtual.ai/tiago/` (el mismo que Android, de `capacitor.config.js`), versión y build de `version.json` (hoy 0.4.0 build 498783, los mismos que Android).
- El Swift de `iphone-mi/` se reusó **copiado**: 11 archivos quedaron idénticos byte a byte (`Actividad`, `CargaLogo`, `CuadrosIsotipo`, `Depuracion`, `Version`, `SocioVirtualApp`, `PensandoAtributos`, `SVIsotipo`, `ActividadWidget`, `PrivacyInfo.xcprivacy`, `SocioVirtual.entitlements`, más el catálogo de imágenes). Los que cambian: `WebVista.swift` pasa a `Controlador.swift` (61 líneas distintas: la web ya no la crea la cáscara, la crea Capacitor), `BarraNativa.swift` (3 líneas: suma el puente como hijo de la raíz) y `Info.plist` (sin `SVOrigen`). El archivo nuevo es `SVBridgeViewController.swift`, el `CAPBridgeViewController` propio.
- Cómo encaja: la raíz sigue siendo `RaizControlador` (el `UITabBarController` con el vidrio). El `WKWebView` es la vista del `SVBridgeViewController` (hijo de la raíz, debajo de la barra). En `capacitorDidLoad()` (antes de que cargue la página) la cáscara le pone el mismo JS de `window.svIphone`, el mismo `messageHandler` `svIphone`, los mismos delegados y la pantalla de carga. El navegador de Capacitor sigue recibiendo `didStart/didFinish/didFail` (reinicia su puente).
- Config de iPhone (`capacitor.config.js`, sección `ios`): `appendUserAgent`, `contentInset: never`, `includePlugins: []` (ningún plugin entra a iPhone: Face ID, avisos y actividad son el Swift de hoy, no `@capgo/native-biometric` ni `push-notifications`), `handleApplicationNotifications: false` (Capacitor no le pisa a `AppDelegado` el delegado de avisos que abre el chat tocado).
- El proyecto de Xcode se genera con XcodeGen (`ios/App/project.yml`, no se commitea el `.xcodeproj`); `scripts/build-ios.sh` hace `npm ci`, `cap sync ios`, `xcodegen` y `xcodebuild`. Los nombres (`SocioVirtual.app`, `SocioVirtualActividad.appex`, bundle ids, perfiles) son los de `iphone-mi`, así que `iphone-mi/scripts/firmar-ipa-en-el-box.sh` firma este `.ipa` sin cambios.

### 12.2 Tabla del puente: qué expone iphone-mi y qué expone la versión Capacitor

Líneas de `iphone-mi/SocioVirtual/WebVista.swift` (hoy) contra `capacitor-mi/ios/App/App/Controlador.swift` (Capacitor); `Actividad.swift`, `BarraNativa.swift` y `CargaLogo.swift` son los mismos archivos o casi (ver 12.1).

| Puente | iphone-mi hoy | Capacitor |
|---|---|---|
| `window.svIphone` (version, build, nuevaVersion, barra, faceid, biometria, google, actividad, push, buscarVersion) | `WebVista.swift:76` | `Controlador.swift:87`, mismo texto de JS |
| Inyección al inicio del documento, solo frame principal | `WebVista.swift:79` | `Controlador.swift:92` (sobre el controlador de contenido de Capacitor) |
| `messageHandler` `svIphone` | `WebVista.swift:90` | `Controlador.swift:93` |
| User agent `SocioVirtualClientesiPhone/<versión>` | `WebVista.swift:67` (`applicationNameForUserAgent`) | `capacitor.config.js` `ios.appendUserAgent` + `SVBridgeViewController.swift` (reemplaza el nombre de aplicación, ver 12.4) |
| acción `buscarVersion` | `WebVista.swift:373` | `Controlador.swift:384` |
| acción `barra` (barra nativa Liquid Glass con píldora, globitos, isotipo, latido y punto) | `WebVista.swift:374` → `BarraNativa.swift:75` | `Controlador.swift:385` → `BarraNativa.swift:78` |
| acción `pinto` (saca el logo de carga) | `WebVista.swift:375` | `Controlador.swift:386` |
| acción `actividad` (Live Activity) | `WebVista.swift:376` → `Actividad.swift:40` | `Controlador.swift:387` → `Actividad.swift:40` (idéntico) |
| acción `notificaciones` (permiso y token de APNs) | `WebVista.swift:377` → `Actividad.swift:164` | `Controlador.swift:388` → `Actividad.swift:164` (idéntico) |
| acción `abrirVisto` | `WebVista.swift:378` | `Controlador.swift:389` |
| acción `faceid` (Face ID o código del iPhone) | `WebVista.swift:379` → `:406` | `Controlador.swift:390` → `:417` |
| acción `google` (hoja segura ASWebAuthenticationSession) | `WebVista.swift:380` → `:450` | `Controlador.swift:391` → `:461` |
| eventos a la web `sv-iphone-barra`, `-faceid`, `-google`, `-version`, `-actividad`, `-push` | `BarraNativa.swift:12`, `WebVista.swift:434, 453, 216`, `Actividad.swift:120, 167` | los mismos archivos y líneas (`Controlador.swift:445, 464, 220`) |
| aviso tocado abre el chat (`window.svIphone.abrir`, `AppDelegado`) | `Actividad.swift:128-186` | `Actividad.swift:128-186` (idéntico) |
| logo de carga nativo (isotipo latiendo hasta que la web pinta) | `CargaLogo.swift:7`, `WebVista.swift:132` | `CargaLogo.swift:7` (idéntico), `Controlador.swift:136` |
| cookies a 30 días al irse al fondo | `WebVista.swift:178` | `Controlador.swift:182` |
| micrófono solo para el origen propio, descargas con hoja de compartir, diálogos JS, "Sin conexión" con Reintentar, links externos afuera | `WebVista.swift:252-340, 477` | `Controlador.swift:256-351, 488` (copia) |
| grabadora nativa | no existe en `iphone-mi` de `main` (3b72412) | no existe |

Lo que cambia, dicho entero (para que nadie lo descubra después): (1) la web ve además `window.Capacitor` (`getPlatform() === "ios"`); lo trae el puente de Capacitor y no rompe nada, pero `lados.ts` tiene que seguir mirando `svIphone` primero. (2) Capacitor activa que el teclado se pueda abrir desde JS sin toque (`setKeyboardShouldRequireUserInteraction(false)`); en WKWebView puro hoy no. (3) La versión (0.4.0) y el build (498783) salen de `version.json`; la app de hoy dice 0.3.9 y build `AAAAMMDDHHMM`.

### 12.3 Builds de Codemagic (sin firma, cuenta gratis, Mac mini M2, Xcode 26.6, SDK iOS 26.5)

| Build | Flujo | Resultado | Duración |
|---|---|---|---|
| `6b088c37a5cf9084cc570c41` | `ios-compilar` (simulador Debug y aparato Release sin firma) | finished, `** BUILD SUCCEEDED **` y `** ARCHIVE SUCCEEDED **`, 0 errores | 2 min |
| `6b088f0aeaae09528ea5c14a` | `ios-comparar` (las dos apps en el simulador, 22 escenas) | finished | 10 min |
| `6b0891e3c324b976442b738b` | `ios-puente` (con el arreglo del user agent) | finished | unos 5 min |
| `6b088c07729aeda2a269dc2c` | `ios-compilar` primer intento | failed al leer el yaml (un nombre de paso con dos puntos), sin gastar minutos | 0 |

Total gastado: unos 17 min de los 500 del mes. Resultado sin firma: `SocioVirtual-0.4.0-build498783-SIN-FIRMAR.ipa` (sha256 `000f73ca1db245da147c237c3c75f188bb9c1fa482f982912cf7fa99d01fe5d6`, 0,5 MB) y `SocioVirtual.xcarchive.zip`. El `Info.plist` de adentro dice bundle `ai.sociovirtual.mi.iphone`, versión 0.4.0, build 498783, nombre "Mi Socio Virtual", mínimo iOS 16.0, SDK `iphoneos26.5`. Trae la extensión `PlugIns/SocioVirtualActividad.appex` y dos frameworks dinámicos (`Capacitor.framework` y `Cordova.framework`): al firmar con rcodesign hay que firmar también `Frameworks/*.framework` (la central tiene que ver que `rcodesign sign` recorra los anidados; `iphone-mi` no tenía frameworks).

### 12.4 Comparación lado a lado en el simulador (iPhone 17 Pro, iOS 26.5; izquierda hoy, derecha Capacitor)

Imágenes: `/home/ec2-user/.claude-aasdk/jobs/d051f43c/tmp/cap-ios/lado-a-lado/*.png` y `compare.html` ahí mismo (22 escenas, una imagen por pantalla). Origen de las capturas: `out/cap-src/capturas/` (las sueltas por app y `escenas.json`).

- Inicio con la barra nativa Liquid Glass (con píldora, tres íconos, isotipo al centro): `03-inicio-barra-nativa.png`. Se ven iguales, con la misma posición de la barra y de la tarjeta de bienvenida.
- Arranque con logo de carga (isotipo latiendo antes de que la web pinte): `01-arranque-logo-de-carga.png`. Igual.
- Barra de la página de prueba en claro y oscuro, logo del Operante latiendo y con punto de "te escribieron" (3 cuadros cada uno), Live Activity en la isla (pensando y al contestar), Face ID en la página de prueba: `09`, `13`, `14`, `15`, `16`, `10`, `11`, `12`. Iguales a la vista. El diagnóstico de Debug da lo mismo en las dos (`diag-*-diagnostico.json`): ventana 402 x 874, safe-area superior 62 px, inferior 34 px, y la barra mide `ocupa` 83 en las dos.
- Lo que ve la web (`puente-hoy.json` y `puente-cap.json`, página `ios/prueba/puente.html`): `window.svIphone` igual clave por clave y valor por valor salvo `version` (0.3.9 contra 0.4.0) y `build`; `messageHandlers.svIphone` existe en las dos; `window.sv` y `window.svAndroid` indefinidos en las dos.
- **Hallazgo y arreglo, user agent.** La primera corrida mostró una diferencia: hoy `... (KHTML, like Gecko) SocioVirtualClientesiPhone/0.3.9`, Capacitor `... (KHTML, like Gecko) Mobile/15E148 SocioVirtualClientesiPhone/0.4.0`, porque Capacitor agrega al nombre de aplicación y WKWebView ya trae `Mobile/15E148`. `SVBridgeViewController.webViewConfiguration(for:)` ahora lo reemplaza. Segunda corrida (`ios-puente`): el user agent es idéntico salvo la versión. Las 22 capturas de arriba son de la corrida previa al arreglo (no cambia nada visual).

### 12.5 Lo que NO se pudo verificar (dicho sin adornos)

- **Chat del Operante, Conversaciones y la hoja de seguridad de la segunda entrada**: en la corrida `ios-comparar` las capturas `04` a `07` quedaron en el Inicio con la tarjeta de bienvenida ("1 de 3") en las dos apps, porque `simctl` no toca. El chat y Conversaciones sí quedaron capturados después con una prueba de interfaz (12.6, XCUITest que toca "Saltar" y las pestañas). Sigue sin verse la hoja de seguridad de Face ID de la segunda entrada y Ajustes: falta sumar ese toque a la misma prueba.
- **Face ID real** (el rostro de un aparato), **avisos push reales** por APNs (en simulador no se prueba la entrega ni tocar el aviso que abre el chat: `AppDelegado` es el mismo archivo, pero sin un envío real no está visto), y la **Live Activity actualizada con la app cerrada**: no se pueden ver en simulador. En el simulador, el Face ID se simuló con `notifyutil` solo en la página de prueba.
- **Firma, perfiles y TestFlight con el .ipa de Capacitor**: no se hizo (prohibido en este carril). Falta confirmar que el `.ipa` con dos frameworks dinámicos firma bien con `iphone-mi/scripts/firmar-ipa-en-el-box.sh` y que Apple lo procesa; lo hace la central en el box.
- **Un iPhone real** (iOS más viejo que el 26, sin Liquid Glass; teclado real; gesto de volver) y **ejecución con la web nueva** (`mi-mock/lados.ts` y sus rutas) en la cáscara de Capacitor: no medido.
- El riesgo de Apple por `server.url` (guía 4.2) es el mismo que hoy: la app de hoy ya es una web remota en un WKWebView.

### 12.6 La franja de arriba (el blur bajo la Dynamic Island), pedido de Tiago de las 17:12

Tiago: "sigo sin ver correctamente la parte superior, el blurreo". Prueba de interfaz (`ios/ui-pruebas/`, `scripts/comparar-ios.py --franja`, flujo `ios-franja`, build Codemagic `6b08935c734b3ac15f0df8ec` hoy y Capacitor en el mismo iPhone 17 Pro, iOS 26.5, `?demo` con la web publicada a las 17:12): Inicio en reposo, Inicio con scroll de 300 pt, Conversaciones en reposo y con scroll, chat del Operante (Mica) en reposo y con scroll. Recortes de los primeros 200 pt a 3x en `/home/ec2-user/.claude-aasdk/jobs/d051f43c/tmp/cap-ios/franja/franja-*.png` y `franja.html`; pantalla entera lado a lado en los otros `*.png` de esa carpeta.

- **Lo visto: la franja es igual en la cáscara de hoy y en la de Capacitor.** El degradado del título y el contenido que se desvanece y corta al pasar por debajo de la hora (barras del gráfico, la tarjeta, la lista de Conversaciones, los mensajes del chat) se ven iguales en las dos, a pixel de diferencia de contenido. Eso apunta a que el blur lo dibuja la web (CSS) y no la cáscara; migrar a Capacitor no lo empeora ni lo mejora. No es una conclusión sobre qué ve Tiago en su iPhone: el simulador no es su aparato.
- Parece haber un corte duro (lectura mía de las capturas, a confirmar con Tiago): con scroll de 300 pt el contenido (la tarjeta del gráfico, la lista) queda recortado en una línea recta justo debajo de la fila de la hora, sin desvanecerse hacia el borde de arriba, y la hora y los íconos de estado se ven sobre fondo liso. Si lo que Tiago espera es un blur real de contenido bajo la isla, esa franja es lo que hay que cambiar en la web (`mi-mock`), igual para las tres plataformas.
- Limitaciones: la captura del simulador (`XCUIScreen`) no dibuja la isla negra, solo el contenido; el scroll es un arrastre de 300 pt con el dedo (puede quedar algo de inercia); un solo modelo e iOS.
