// Release 0.4.0 de Mi Socio Virtual (Capacitor): prueba el .apk de RELEASE (R8, firmado con una llave de prueba descartable) en un emulador ya levantado. Node 22 (WebSocket global).
// Entradas: APK_A (el release tal cual, sin depuracion web), APK_B (el mismo release con solo assets/capacitor.config.json cambiado para poder hablarle a la pagina por CDP).
// Salida: cap/*.png, cap/resultados.json, cap/logcat.txt.
import { execFileSync, spawnSync } from 'node:child_process';
import fs from 'node:fs';

const APK_A = process.env.APK_A || 'prueba-firmada.apk';
const APK_B = process.env.APK_B || 'prueba-cdp.apk';
const VERSION = process.env.VERSION || '0.4.0';
const BUILD = process.env.BUILD || '';
const PKG = 'ai.sociovirtual.mi';
const ACT = `${PKG}/.MainActivity`;
const ORIGEN = 'https://mi.sociovirtual.ai';
fs.mkdirSync('cap', { recursive: true });
const R = {};
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const sh = (c) => { const p = spawnSync('bash', ['-c', c], { encoding: 'utf8', maxBuffer: 1 << 26 }); return ((p.stdout || '') + (p.stderr || '')).trim(); };
const adb = (a) => sh('adb ' + a);
const shot = (n) => { try { fs.writeFileSync(`cap/${n}.png`, execFileSync('adb', ['exec-out', 'screencap', '-p'], { maxBuffer: 1 << 28 })); console.log('captura', n); } catch (e) { console.log('captura fallo', n, String(e)); } };
const reg = (k, v) => { R[k] = v; console.log(`### ${k}: ${JSON.stringify(v)}`); fs.writeFileSync('cap/resultados.json', JSON.stringify(R, null, 2)); };
const cima = () => adb('shell dumpsys activity activities | grep -E "topResumedActivity|mResumedActivity" | head -2');

// ---- CDP ----
let ws = null, nextId = 1; const pend = new Map();
async function conectar(esperarUrl = ORIGEN, tope = 90) {
  if (ws) { try { ws.close(); } catch {} ws = null; }
  for (let i = 0; i < tope; i++) {
    const pid = adb(`shell pidof ${PKG}`).split(/\s+/)[0];
    if (pid && /^\d+$/.test(pid)) {
      sh(`adb forward --remove-all`);
      sh(`adb forward tcp:9222 localabstract:webview_devtools_remote_${pid}`);
      try {
        const lista = await (await fetch('http://127.0.0.1:9222/json', { signal: AbortSignal.timeout(5000) })).json();
        const p = lista.find((x) => x.type === 'page' && x.url.startsWith(esperarUrl));
        if (p) {
          ws = new WebSocket(p.webSocketDebuggerUrl);
          await new Promise((res, rej) => { ws.onopen = res; ws.onerror = rej; });
          ws.onmessage = (m) => { const d = JSON.parse(m.data); if (d.id && pend.has(d.id)) { pend.get(d.id)(d); pend.delete(d.id); } };
          await send('Runtime.enable'); await send('Network.enable'); await send('Page.enable');
          return { pid, url: p.url, titulo: p.title };
        }
      } catch {}
    }
    await sleep(2000);
  }
  throw new Error('sin pagina CDP para ' + esperarUrl);
}
function send(method, params = {}) { const id = nextId++; return new Promise((res, rej) => { pend.set(id, (d) => (d.error ? rej(new Error(JSON.stringify(d.error))) : res(d.result))); ws.send(JSON.stringify({ id, method, params })); setTimeout(() => { if (pend.has(id)) { pend.delete(id); rej(new Error('timeout ' + method)); } }, 30000); }); }
async function js(expr) {
  let r; try { r = await send('Runtime.evaluate', { expression: expr, awaitPromise: true, returnByValue: true }); } catch (e) { return { __timeout_o_error: String(e.message || e) }; }
  if (r.exceptionDetails) return { __excepcion: r.exceptionDetails.exception?.description || r.exceptionDetails.text };
  return r.result.value;
}
async function cookies() {
  const r = await send('Network.getCookies', { urls: [ORIGEN + '/'] });
  return r.cookies.map((c) => ({ nombre: c.name, httpOnly: c.httpOnly, secure: c.secure, session: c.session, ...(c.name === 'sv_mi' || c.name.startsWith('piloto') || c.name.startsWith('__Host-piloto') ? { valor: c.value } : {}) }));
}
async function esperarCuerpo(seg = 60) {
  for (let i = 0; i < seg; i++) { const t = await js('document.body ? document.body.innerText.trim().length : 0'); if (typeof t === 'number' && t > 20) return true; await sleep(1000); }
  return false;
}
const llamar = (nombre, metodo, opts) => js(`(async()=>{try{const C=window.Capacitor;let p=C&&C.Plugins&&C.Plugins[${JSON.stringify(nombre)}];let via='Capacitor.Plugins';if(!p&&C&&C.registerPlugin){p=C.registerPlugin(${JSON.stringify(nombre)});via='registerPlugin'}
 if(!p) return {ok:false,error:'sin plugin'}; const v=await Promise.race([p[${JSON.stringify(metodo)}](${JSON.stringify(opts ?? null)} ?? undefined), new Promise((_,rej)=>setTimeout(()=>rej(new Error('timeout 20s')),20000))]); return {ok:true,via,valor:v===undefined?null:v}}catch(e){return {ok:false,error:String(e&&e.message||e),codigo:e&&e.code}}})()`);
const botones = () => js(`Array.from(document.querySelectorAll('button,a,[role=button]')).map(e=>(e.innerText||e.getAttribute('aria-label')||'').trim().replace(/\\s+/g,' ')).filter(Boolean).slice(0,30)`);
async function tocarEntrar() {
  const hay = await js(`(()=>{const els=Array.from(document.querySelectorAll('button,a,[role=button]'));const e=els.find(x=>/^entrar/i.test((x.innerText||'').trim()))||els.find(x=>/entrar/i.test((x.innerText||'').trim()));if(!e)return null;const t=(e.innerText||'').trim();e.click();return t})()`);
  return hay;
}
const textoCuerpo = () => js(`document.body.innerText.replace(/\\s+/g,' ').trim().slice(0,400)`);

const jsG = async (expr) => { let r; try { r = await send('Runtime.evaluate', { expression: expr, awaitPromise: true, returnByValue: true, userGesture: true }); } catch (e) { return { __error: String(e.message || e) }; } return r.exceptionDetails ? { __excepcion: r.exceptionDetails.exception?.description || r.exceptionDetails.text } : r.result.value; };
const uiDump = () => { sh('adb shell uiautomator dump /sdcard/ui.xml'); return sh('adb shell cat /sdcard/ui.xml'); };
const textosUI = (x) => [...x.matchAll(/(?:text|content-desc)="([^"]+)"/g)].map((m) => m[1]).filter(Boolean);
const logSV = (patron) => sh(`adb logcat -d -s SVMi:V Capacitor:V Capacitor/Plugin:V | grep -iE "${patron}" | cut -c1-240 | head -6`);
const paso = async (nombre, fn) => { try { await fn(); } catch (e) { reg(`error_${nombre}`, String((e && e.stack) || e).slice(0, 600)); } };
const abrir = async (tope = 60) => { adb(`shell am start -n ${ACT}`); const c = await conectar(ORIGEN, 60); await esperarCuerpo(tope); await sleep(1500); return c; };
const vivo = () => adb(`shell pidof ${PKG}`) !== '';
const pantalla = () => js('({w:innerWidth,h:innerHeight,dpr:devicePixelRatio,marca:window.__marca||null,oscuro:matchMedia("(prefers-color-scheme: dark)").matches})');

(async () => {
  adb('root'); await sleep(2000);
  reg('0_sdk', adb('shell getprop ro.build.version.sdk'));
  reg('0_webview', sh('adb shell dumpsys webviewupdate | grep -iE "Current WebView package|versionName" | head -4'));
  reg('0_root', adb('shell id'));
  for (let k = 0; k < 10; k++) { if (!/100% packet loss|unreachable/i.test(adb('shell ping -c1 -W2 8.8.8.8'))) break; await sleep(4000); }
  reg('0_ping_mi', adb('shell ping -c1 -W3 mi.sociovirtual.ai').split('\n').slice(0, 2).join(' | '));
  sh(`adb shell "echo '_ --disable-fre --no-default-browser-check --no-first-run --disable-notifications' > /data/local/tmp/chrome-command-line; chmod 755 /data/local/tmp/chrome-command-line"`);
  adb('shell am set-debug-app --persistent com.android.chrome');
  adb('shell pm grant com.android.chrome android.permission.POST_NOTIFICATIONS');

  // ================= A. el release tal cual (sin depuracion web): arranca, carga, deja la cookie y no se puede inspeccionar =================
  await paso('A', async () => {
    reg('A_instala', adb(`install -r ${APK_A}`));
    reg('A_paquete', adb(`shell dumpsys package ${PKG}`).split('\n').filter((l) => /versionName|versionCode|targetSdk|minSdk|flags=|allowBackup|firstInstallTime/.test(l)).map((l) => l.trim()).slice(0, 8));
    adb('logcat -c');
    reg('A_arranque', adb(`shell am start -W -n ${ACT}`).split('\n').filter((l) => /Status|TotalTime|ThisTime/.test(l)).join(' | '));
    await sleep(20000);
    shot('A1-release-carga');
    const pidA = adb(`shell pidof ${PKG}`).split(/\s+/)[0];
    reg('A_sockets_de_depuracion_web', { de_la_app: sh(`adb shell cat /proc/net/unix | grep -c webview_devtools_remote_${pidA} || true`), todos_los_del_telefono: sh('adb shell cat /proc/net/unix | grep -o webview_devtools_remote_[0-9]* | sort -u | tr "\\n" " "'), pid_app: pidA });
    reg('A_texto_en_pantalla', textosUI(uiDump()).slice(0, 25));
    reg('A_cookie_sv_mi_en_disco', sh(`adb shell "grep -c sv_mi /data/data/${PKG}/app_webview/Default/Cookies"`));
    reg('A_proceso_vivo', vivo());
    reg('A_fatales', sh('adb logcat -d | grep -c "FATAL EXCEPTION" || true'));
    reg('A_log_app', logSV('origen|webauthn|cargada|inicio|error'));
    adb(`shell am force-stop ${PKG}`);
  });

  // ================= B. el mismo release con la depuracion web prendida (solo cambia assets/capacitor.config.json): se le habla a la pagina por CDP =================
  adb(`shell pm clear ${PKG}`);   // instalacion limpia: la cookie de canal la tiene que poner la app
  reg('B_instala', adb(`install -r ${APK_B}`));
  adb(`shell pm grant ${PKG} android.permission.POST_NOTIFICATIONS`);
  adb('logcat -c');
  reg('B_arranque', adb(`shell am start -W -n ${ACT}`).split('\n').filter((l) => /Status|TotalTime|ThisTime/.test(l)).join(' | '));
  reg('B_cdp', await conectar());
  reg('B_cuerpo_listo', await esperarCuerpo(60));
  await sleep(3000);

  // ---- 1-3. carga de /tiago/, Entrar, cookie de canal ----
  await paso('carga', async () => {
    shot('B1-carga');
    reg('1_url', await js('location.href'));
    reg('1_texto_inicial', await textoCuerpo());
    reg('3_cookie_sv_mi_instalacion_limpia', (await cookies()).filter((c) => c.nombre === 'sv_mi'));
    reg('2_toque_saltar_onboarding', await js(`(()=>{const e=Array.from(document.querySelectorAll('button,a,[role=button]')).find(x=>/^saltar/i.test((x.innerText||'').trim()));if(!e)return null;e.click();return 'saltar'})()`));
    await sleep(3000);
    shot('B1b-despues-de-saltar');
    reg('2_botones_tras_saltar', await botones());
    reg('2_toque_entrar', await tocarEntrar());
    await sleep(6000);
    shot('B2-despues-de-entrar');
    reg('2_texto_despues', await textoCuerpo());
    reg('2_dice_codigo_por_whatsapp', /te mandamos un c[oó]digo por whatsapp/i.test(await js('document.body.innerText')));
    await js(`setTimeout(()=>location.assign('/tiago/'),50);1`); await sleep(6000); await conectar(ORIGEN, 30); await esperarCuerpo(30);
  });

  // ---- 4. Capacitor y plugins desde la pagina remota; senales de la app ----
  await paso('capacitor', async () => {
    reg('4_capacitor', await js(`(()=>{const C=window.Capacitor;if(!C)return {existe:false};const o={existe:true};try{o.getPlatform=C.getPlatform()}catch(e){};try{o.isNativePlatform=C.isNativePlatform()}catch(e){};o.plugins=C.Plugins?Object.keys(C.Plugins).sort():null;return o})()`));
    reg('4_App.getInfo', await llamar('App', 'getInfo'));
    reg('4_Haptics.impact', await llamar('Haptics', 'impact', { style: 'MEDIUM' }));
    reg('4_StatusBar.getInfo', await llamar('StatusBar', 'getInfo'));
    reg('4_NativeBiometric.isAvailable', await llamar('NativeBiometric', 'isAvailable'));
    reg('4_senal_svAndroid', await js('JSON.stringify(window.svAndroid||null)'));
    reg('4_senal_user_agent', await js(`(navigator.userAgent.match(/SocioVirtualClientesAndroid\\/[^ ]+/)||[null])[0]`));
    reg('4_senal_svAndroidPuente', await js('typeof window.svAndroidPuente'));
    reg('4_version_esperada', { version: VERSION, build: BUILD });
    reg('4_ruta_interna_de_capacitor_cortada', await js(`fetch('/_capacitor_file_/data/data/${PKG}/shared_prefs/CapacitorStorage.xml').then(r=>r.status).catch(e=>'error: '+e)`));
  });

  // ---- 5. cookies tras force-stop (c1: enseguida; c2: al fondo y 3 s; c3: 40 s) ----
  await paso('cookies', async () => {
    const marca = Date.now();
    const sobrevive = async (n) => (await cookies()).some((c) => c.nombre === n);
    await js(`document.cookie='piloto_c1=${marca}; Max-Age=86400; Path=/; Secure; SameSite=Lax'; document.cookie='__Host-piloto_c1=${marca}; Max-Age=86400; Path=/; Secure; SameSite=Lax'; 1`);
    const tSet = Date.now();
    adb(`shell am force-stop ${PKG}`); reg('5_c1_ms_entre_el_set_y_el_force_stop', Date.now() - tSet); await sleep(2000);
    await abrir();
    reg('5_c1_force_stop_inmediato', { piloto_c1: await sobrevive('piloto_c1'), Host_piloto_c1: await sobrevive('__Host-piloto_c1'), sv_mi: await sobrevive('sv_mi') });
    await js(`document.cookie='piloto_c2=${marca}; Max-Age=86400; Path=/; Secure; SameSite=Lax'; document.cookie='__Host-piloto_c2=${marca}; Max-Age=86400; Path=/; Secure; SameSite=Lax'; 1`);
    adb('shell input keyevent KEYCODE_HOME'); await sleep(3000);
    adb(`shell am force-stop ${PKG}`); await sleep(2000);
    await abrir();
    reg('5_c2_HOME_3s_y_force_stop', { piloto_c2: await sobrevive('piloto_c2'), Host_piloto_c2: await sobrevive('__Host-piloto_c2') });
    await js(`document.cookie='piloto_c3=${marca}; Max-Age=86400; Path=/; Secure; SameSite=Lax'; 1`);
    await sleep(40000);
    adb(`shell am force-stop ${PKG}`); await sleep(2000);
    await abrir();
    reg('5_c3_40s_y_force_stop', { piloto_c3: await sobrevive('piloto_c3') });
    shot('B5-reabierta');
  });

  // ---- 6. llaves de acceso ----
  await paso('passkeys', async () => {
    reg('6_PublicKeyCredential', await js(`(async()=>{const o={tipo:typeof window.PublicKeyCredential,secure:window.isSecureContext};
      if(window.PublicKeyCredential){try{o.isUVPAA=await PublicKeyCredential.isUserVerifyingPlatformAuthenticatorAvailable()}catch(e){o.isUVPAAErr=String(e)}
      try{o.condicional=PublicKeyCredential.isConditionalMediationAvailable?await PublicKeyCredential.isConditionalMediationAvailable():'sin metodo'}catch(e){o.condErr=String(e)}
      try{const ch=crypto.getRandomValues(new Uint8Array(32));const r=await Promise.race([navigator.credentials.get({publicKey:{challenge:ch,rpId:'mi.sociovirtual.ai',timeout:6000,userVerification:'preferred'}}),new Promise((_,rej)=>setTimeout(()=>rej(new Error('sin respuesta en 8s')),8000))]);o.get='devolvio '+(r?r.type:'null')}catch(e){o.get=(e.name||'')+': '+(e.message||e)}}return o})()`));
    reg('6_cima_tras_get', cima());
    shot('B6-passkeys');
    adb('shell input keyevent KEYCODE_BACK'); await sleep(2500);
    if (!/ai.sociovirtual.mi/.test(cima())) { adb(`shell am start -n ${ACT}`); await sleep(3000); }
    await conectar(ORIGEN, 20);
    reg('6_log_webauthn', logSV('webauthn'));
  });

  // ---- 7. push con el Firebase real del proyecto: register() tiene que devolver un token FCM de verdad (no se imprime entero: largo y prefijo) ----
  await paso('push', async () => {
    reg('7_push_checkPermissions', await llamar('PushNotifications', 'checkPermissions'));
    reg('7_google_play_services', sh('adb shell pm list packages | grep -E "com.google.android.gms$|com.android.vending$" || true'));
    await js(`(async()=>{window.__push={};const p=window.Capacitor.Plugins.PushNotifications;await p.addListener('registrationError',e=>{window.__push.error=JSON.stringify(e).slice(0,300)});await p.addListener('registration',t=>{const v=(t&&t.value)||'';window.__push.token_largo=v.length;window.__push.token_prefijo=v.slice(0,6)});return 1})()`);
    adb('logcat -c');
    reg('7_push_register', await llamar('PushNotifications', 'register'));
    for (let i = 0; i < 40; i++) { const e = await js('window.__push'); if (e && (e.token_largo || e.error)) break; await sleep(1000); }
    reg('7_push_token_o_error', await js('window.__push'));
    reg('7_push_app_viva', vivo());
    reg('7_push_fatales', sh('adb logcat -d | grep -c "FATAL EXCEPTION" || true'));
    reg('7_push_log', logSV('push'));
  });

  // ---- 8. Google y links externos en Custom Tab; la pagina queda donde estaba ----
  await paso('externos', async () => {
    await js(`setTimeout(()=>location.assign('/acceso/google'),50);1`);
    await sleep(10000);
    reg('8_google_cima', cima());
    shot('B8-google-custom-tab');
    adb('shell input keyevent KEYCODE_BACK'); await sleep(5000);
    reg('8_google_cima_tras_back', cima());
    await conectar(ORIGEN, 20);
    reg('8_google_pagina_al_volver', { url: await js('location.href'), capacitor: await js('!!window.Capacitor') });
    // window.open con gesto (target=_blank) a otro origen
    await jsG(`window.open('https://example.com/','_blank');1`);
    await sleep(7000);
    reg('8_window_open_cima', cima());
    shot('B8-window-open');
    adb('shell input keyevent KEYCODE_BACK'); await sleep(4000);
    // navegacion de la pagina principal a otro origen
    await conectar(ORIGEN, 20);
    await js(`setTimeout(()=>location.assign('https://example.com/'),50);1`);
    await sleep(7000);
    reg('8_navegar_a_otro_origen_cima', cima());
    adb('shell input keyevent KEYCODE_BACK'); await sleep(4000);
    await conectar(ORIGEN, 20);
    reg('8_pagina_tras_externos', await js('location.href'));
    reg('8_log', logSV('Custom|abrir|externo'));
  });

  // el Custom Tab de antes puede seguir arriba (cierra distinto segun la imagen): se trae la app al frente
  adb(`shell am start -n ${ACT}`); await sleep(2500); await conectar(ORIGEN, 30);
  // ---- 9. adjuntar: selector con Camara y Fotos ----
  await paso('adjuntar', async () => {
    await jsG(`(()=>{const i=document.createElement('input');i.type='file';i.accept='image/*';i.id='__f';i.style.cssText='position:fixed;top:0;left:0;width:80px;height:40px;z-index:99999';document.body.appendChild(i);i.click();return 1})()`);
    await sleep(5000);
    reg('9_cima', cima());
    const t = textosUI(uiDump());
    reg('9_textos_del_selector', t.slice(0, 40));
    reg('9_selector_ofrece_camara', t.some((x) => /c[aá]mara|camera/i.test(x)));
    reg('9_selector_ofrece_fotos_o_archivos', t.some((x) => /fotos|photos|galer|media picker|files|archivos|documents|documentos|recent|recientes|im[aá]genes|images/i.test(x)));
    shot('B9-adjuntar');
    adb('shell input keyevent KEYCODE_BACK'); await sleep(2000);
    if (!/ai.sociovirtual.mi/.test(cima())) { adb('shell input keyevent KEYCODE_BACK'); await sleep(2000); }
    await conectar(ORIGEN, 20);
    reg('9_la_app_sigue_viva', vivo());
  });

  // ---- 10. descargas: un blob (por el puente) y una URL (con la cookie) -> hoja de compartir ----
  await paso('descarga', async () => {
    adb('logcat -c');
    await jsG(`(()=>{const b=new Blob(['hola desde el blob'],{type:'text/plain'});const a=document.createElement('a');a.href=URL.createObjectURL(b);a.download='prueba-blob.txt';document.body.appendChild(a);a.click();return 1})()`);
    await sleep(5000);
    reg('10_blob_cima', cima());
    reg('10_blob_textos_hoja', textosUI(uiDump()).slice(0, 15));
    reg('10_blob_log', logSV('descarga'));
    reg('10_blob_archivo_en_cache', sh(`adb shell "ls -lR /data/data/${PKG}/cache/descargas; cat /data/data/${PKG}/cache/descargas/*/*.txt"`));
    shot('B10-descarga-blob');
    reg('10_blob_archivo_en_cache', sh(`adb shell "find /data/data/${PKG}/cache/descargas -type f | head -3; cat /data/data/${PKG}/cache/descargas/*/prueba-blob.txt"`));
    adb('shell input keyevent KEYCODE_BACK'); await sleep(2500);
    await conectar(ORIGEN, 20);
    adb('logcat -c');
    await jsG(`(()=>{const a=document.createElement('a');a.href='/tiago/favicon.ico';a.download='prueba-url.ico';document.body.appendChild(a);a.click();return 1})()`);
    await sleep(6000);
    reg('10_url_cima', cima());
    shot('B10-descarga-url');
    reg('10_url_archivo_en_cache', sh(`adb shell "ls -lR /data/data/${PKG}/cache/descargas"`));
    reg('10_url_log', logSV('descarga'));
    adb('shell input keyevent KEYCODE_BACK'); await sleep(2500);
    if (!/ai.sociovirtual.mi/.test(cima())) { adb('shell input keyevent KEYCODE_BACK'); await sleep(2000); }
    await conectar(ORIGEN, 20);
  });

  // ---- 11. atras ----
  await paso('atras', async () => {
    await js(`setTimeout(()=>location.assign('/acceso/'),50);1`);
    await sleep(6000); await conectar(ORIGEN, 20);
    reg('11_en_acceso', await js('location.href'));
    adb('shell input keyevent KEYCODE_BACK'); await sleep(4000);
    await conectar(ORIGEN, 20);
    reg('11_atras_vuelve_a', { url: await js('location.href'), app_al_frente: /ai.sociovirtual.mi/.test(cima()) });
    adb(`shell am force-stop ${PKG}`); await sleep(1500); await abrir();   // arranque limpio: la primera pagina de la pila
    reg('11_pila_de_la_web_al_arrancar', await js('history.length'));
    adb('shell input keyevent KEYCODE_BACK'); await sleep(3000);
    reg('11_atras_log', logSV('atras'));
    reg('11_atras_en_la_primera_pagina_sale_de_la_app', { cima: cima(), app_al_frente: /ai.sociovirtual.mi/.test(cima()) });
    await abrir();
  });

  // ---- 12-13. rotar y modo oscuro sin recargar ----
  await paso('girar', async () => {
    await js('window.__marca=Date.now();1');
    reg('12_antes', await pantalla());
    adb('shell settings put system accelerometer_rotation 0');
    adb('shell settings put system user_rotation 1');
    await sleep(3500);
    reg('12_rotado', await pantalla());
    shot('B12-rotada');
    adb('shell settings put system user_rotation 0');
    await sleep(3500);
    reg('12_vuelta', await pantalla());
    reg('12_proceso_y_pagina_sin_recargar', { vivo: vivo(), marca_sigue: (await js('window.__marca||null')) !== null });
  });
  await paso('oscuro', async () => {
    await js('window.__marca2=Date.now();1');
    reg('13_antes', await js('({oscuro:matchMedia("(prefers-color-scheme: dark)").matches,marca:window.__marca2||null})'));
    shot('B13-claro');
    adb('shell cmd uimode night yes'); await sleep(4000);
    reg('13_oscuro', await js('({oscuro:matchMedia("(prefers-color-scheme: dark)").matches,marca:window.__marca2||null,tema:document.documentElement.getAttribute("data-theme")})'));
    shot('B13-oscuro');
    adb('shell cmd uimode night no'); await sleep(4000);
    reg('13_claro_otra_vez', await js('({oscuro:matchMedia("(prefers-color-scheme: dark)").matches,marca:window.__marca2||null})'));
    reg('13_proceso_vivo', vivo());
  });

  // ---- 14. area segura y teclado ----
  await paso('area', async () => {
    const t = await js(`(()=>{const v=window.visualViewport;return {innerH:innerHeight,innerW:innerWidth,dpr:devicePixelRatio,pantallaCSS:{h:screen.height,w:screen.width}}})()`);
    reg('14_area_segura', { ...t, wm_size: adb('shell wm size'), barra_estado_dp: await llamar('StatusBar', 'getInfo') });
    // campo de texto: tocar y mirar el teclado
    await js(`setTimeout(()=>location.assign('/acceso/'),50);1`); await sleep(6000); await conectar(ORIGEN, 20); await esperarCuerpo(30);
    await js(`(()=>{const b=Array.from(document.querySelectorAll('button,a,[role=button]')).find(x=>/whatsapp/i.test(x.innerText||''));if(b)b.click();return !!b})()`); await sleep(2500);
    const c = await js(`(()=>{const i=document.querySelector('input:not([type=hidden])');if(!i)return null;const r=i.getBoundingClientRect();return {x:r.left+r.width/2,y:r.top+r.height/2,dpr:devicePixelRatio,h:innerHeight}})()`);
    reg('14_campo', c);
    if (c) {
      adb('shell settings put secure show_ime_with_hard_keyboard 1');
      const off = await js(`({ox:window.screenX||0})`);
      const barra = Math.round(24 * c.dpr);   // desplazamiento aproximado de la barra de estado en px; se corrige con la captura
      adb(`shell input tap ${Math.round(c.x * c.dpr)} ${Math.round(c.y * c.dpr) + barra}`);
      await sleep(3000);
      reg('14_teclado_visible', sh('adb shell dumpsys input_method | grep -E "mInputShown|isInputViewShown" | head -3'));
      reg('14_viewport_con_teclado', await js('({innerH:innerHeight,visualH:visualViewport.height})'));
      shot('B14-teclado');
      adb('shell input keyevent KEYCODE_BACK'); await sleep(1500);
    }
  });

  // ---- 15. sin conexion con Reintentar ----
  await paso('sinconexion', async () => {
    adb(`shell am force-stop ${PKG}`);
    adb('shell svc wifi disable'); adb('shell svc data disable'); await sleep(3000);
    reg('15_red_cortada', adb('shell ping -c1 -W2 8.8.8.8').slice(0, 80));
    adb(`shell am start -n ${ACT}`); await sleep(12000);
    const x = uiDump();
    reg('15_textos', textosUI(x).slice(0, 10));
    reg('15_dice_sin_conexion_y_reintentar', { sin_conexion: /sin conexi/i.test(x), reintentar: /reintentar/i.test(x) });
    shot('B15-sin-conexion');
    adb('shell svc wifi enable'); adb('shell svc data enable'); await sleep(8000);
    reg('15_red_repuesta', adb('shell ping -c1 -W3 mi.sociovirtual.ai').split('\n').slice(0, 2).join(' | '));
    // volver a la app (onResume) o tocar Reintentar
    adb('shell input keyevent KEYCODE_HOME'); await sleep(1500);
    adb(`shell am start -n ${ACT}`); await sleep(12000);
    const y = uiDump();
    reg('15_tras_volver_con_red', { sin_conexion: /sin conexi/i.test(y), textos: textosUI(y).slice(0, 6) });
    shot('B15-recuperada');
  });

  // ---- 16. costo del volcado de cookies cada 100 ms: CPU del proceso con la app quieta al frente ----
  await paso('cpu', async () => {
    await abrir(); await sleep(5000);
    const pid = adb(`shell pidof ${PKG}`).split(/\s+/)[0];
    const lee = () => { const f = adb(`shell cat /proc/${pid}/stat`).split(' '); return Number(f[13]) + Number(f[14]); };
    const t0 = lee(); await sleep(30000); const t1 = lee();
    reg('16_cpu_proceso_app_quieta_30s', { ticks: t1 - t0, segundos_de_cpu: (t1 - t0) / 100, porcentaje_de_un_nucleo: ((t1 - t0) / 100 / 30 * 100).toFixed(2) + ' %' });
  });

  // ================= C. variante SIN google-services.json (solo prueba): el push protegido no tiene que matar la app =================
  await paso('C', async () => {
    reg('C_instala', adb(`install -r ${process.env.APK_C || 'apk/prueba-sin-firebase.apk'}`));
    adb(`shell pm clear ${PKG}`); adb(`shell pm grant ${PKG} android.permission.POST_NOTIFICATIONS`);
    adb('logcat -c');
    await abrir();
    reg('C_push_register', await llamar('PushNotifications', 'register'));
    await sleep(3000);
    reg('C_push_app_viva', vivo());
    reg('C_push_fatales', sh('adb logcat -d | grep -c "FATAL EXCEPTION" || true'));
    reg('C_push_log', logSV('push'));
  });

  reg('z_fatales', sh('adb logcat -d | grep -c "FATAL EXCEPTION" || true'));
  sh('adb logcat -d | grep -iE "SVMi|Capacitor|AndroidRuntime|FATAL|ai.sociovirtual" | tail -500 > cap/logcat.txt');
})().catch((e) => { console.log('ERROR GENERAL', e && e.stack || e); reg('error_general', String(e && e.stack || e)); sh('adb logcat -d | tail -300 > cap/logcat-error.txt'); }).finally(() => { try { ws && ws.close(); } catch {} setTimeout(() => process.exit(0), 500); });
