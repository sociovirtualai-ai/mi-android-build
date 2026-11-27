// Prueba en emulador de la vuelta de Google en Android (misociovirtual://google), SIN cuentas reales ni Google: un servidor de prueba hace de la entrada.
// La app (APK debug, abierta con SVOrigen=http://10.0.2.2:8099/) carga la pagina de prueba, que cumple el mismo contrato que acceso/web/entrar.ts:
// escucha `sv-iphone-google`, avisa `google-recibido`, pide `google-pendiente` al cargar, y presenta el secreto con la cookie de su flujo (httpOnly, puesta por el servidor).
// El servidor anota cada confirmacion (secreto + cookie): ahi se ve que el WebView canjea y que lo hace con la cookie de la app. Node 22. Salida: cap/google/*.
import http from 'node:http';
import fs from 'node:fs';
import { spawnSync } from 'node:child_process';

const PKG = 'ai.sociovirtual.mi';
const PUERTO = 8099;
fs.mkdirSync('cap/google', { recursive: true });
const sh = (c) => { const p = spawnSync('bash', ['-c', c], { encoding: 'utf8', maxBuffer: 1 << 26 }); return ((p.stdout || '') + (p.stderr || '')).trim(); };
const adb = (a) => sh('adb ' + a);
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const R = {};
const reg = (k, v) => { R[k] = v; console.log(`### ${k}: ${JSON.stringify(v)}`); fs.writeFileSync('cap/google/resultados.json', JSON.stringify(R, null, 2)); };
const shot = (n) => { try { fs.writeFileSync(`cap/google/${n}.png`, spawnSync('adb', ['exec-out', 'screencap', '-p'], { maxBuffer: 1 << 28 }).stdout); } catch {} };

const eventos = [];   // lo que ve el servidor de prueba
const PAGINA = `<!doctype html><meta charset=utf-8><meta name=viewport content="width=device-width"><title>entrada de prueba</title><body><p id=e>cargando</p><script>
const log = (t, d) => fetch('/log', { method: 'POST', body: JSON.stringify({ t, ...d }) });
const p = window.svAndroidPuente;
log('pagina', { sv: JSON.stringify(window.svAndroid || null), google: window.svAndroid && window.svAndroid.google, ua: navigator.userAgent.slice(-40), svIphone: !!window.svIphone });
window.addEventListener('sv-iphone-google', async (ev) => {
  const d = ev.detail || {};
  p && p.postMessage(JSON.stringify({ accion: 'google-recibido' }));
  log('evento', { fin: d.fin, c: d.c || null });
  if (d.fin === 'completo' && d.c) {
    const r = await fetch('/confirmar', { method: 'POST', credentials: 'same-origin', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ valor: d.c }) });
    const j = await r.json(); document.getElementById('e').textContent = j.estado; log('canje', j);
  }
});
if (window.svAndroid && window.svAndroid.google === 1 && p) { p.postMessage(JSON.stringify({ accion: 'google-pendiente' })); document.addEventListener('visibilitychange', () => { if (document.visibilityState === 'visible') p.postMessage(JSON.stringify({ accion: 'google-pendiente' })); }); }
</script></body>`;
const usados = new Set();
const srv = http.createServer((req, res) => {
  let cuerpo = ''; req.on('data', (d) => (cuerpo += d)); req.on('end', () => {
    if (req.method === 'GET') { res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8', 'Set-Cookie': 'flujo=FLUJO-DE-LA-APP; Path=/; HttpOnly; Max-Age=600', 'Cache-Control': 'no-store' }); return res.end(PAGINA); }
    if (req.url === '/log') { const e = JSON.parse(cuerpo || '{}'); eventos.push(e); console.log('[servidor]', JSON.stringify(e)); res.writeHead(204); return res.end(); }
    if (req.url === '/confirmar') {
      const v = JSON.parse(cuerpo || '{}').valor; const conCookie = /flujo=FLUJO-DE-LA-APP/.test(req.headers.cookie || '');
      const estado = !conCookie ? 'nada' : usados.has(v) ? 'nada' : (usados.add(v), 'entrado');
      eventos.push({ t: 'confirmar', valor: v, conCookie, estado }); console.log('[servidor] confirmar', v, conCookie, estado);
      res.writeHead(200, { 'Content-Type': 'application/json' }); return res.end(JSON.stringify({ estado }));
    }
    res.writeHead(404); res.end();
  });
}).listen(PUERTO, '0.0.0.0');

const esperar = async (f, seg, nombre) => { for (let i = 0; i < seg; i++) { const v = f(); if (v) return v; await sleep(1000); } console.log('NO LLEGO:', nombre); return null; };
const abrir = () => adb(`shell am start -n ${PKG}/.MainActivity`);
// El link va entre comillas simples para el shell del telefono (el & de la URL no puede cortar el comando).
const vuelta = (q) => adb(`shell "am start -a android.intent.action.VIEW -c android.intent.category.BROWSABLE -d '${q}' ${PKG}"`);
const cima = () => adb('shell dumpsys activity activities | grep -E "topResumedActivity" | head -1');

adb('install -r -t app-debug.apk | tail -1'); reg('instalada', adb(`shell pm list packages ${PKG}`));
reg('filtro_en_el_sistema', adb(`shell dumpsys package ${PKG} | grep -B2 -A6 "misociovirtual" | head -14`));
adb(`shell pm grant ${PKG} android.permission.POST_NOTIFICATIONS`);

// 1) app abierta en la entrada: la pagina ve svAndroid.google = 1
abrir();
const pag = await esperar(() => eventos.find((e) => e.t === 'pagina'), 90, 'pagina de prueba');
reg('1_pagina_cargada_en_la_app', pag); shot('1-entrada');

// 2) la vuelta de Google (redirect a misociovirtual://google) abre la app y la pagina canjea el secreto con la cookie del flujo
const n0 = eventos.length;
reg('2_intent', vuelta('misociovirtual://google?estado=confirmar&c=Secreto_2-ok'));
const canje = await esperar(() => eventos.slice(n0).find((e) => e.t === 'confirmar'), 30, 'canje 2');
reg('2_canje', canje); reg('2_actividad_al_frente', cima()); shot('2-despues-del-canje');

// 3) un solo uso: repetir el mismo secreto no entra otra vez
const n1 = eventos.length; vuelta('misociovirtual://google?estado=confirmar&c=Secreto_2-ok');
reg('3_repetido', await esperar(() => eventos.slice(n1).find((e) => e.t === 'confirmar'), 30, 'canje 3'));

// 4) la vuelta con error (sin secreto) llega a la pagina como "completo" sin c: la pagina pregunta al servidor, no canjea nada
const n2 = eventos.length; vuelta('misociovirtual://google?estado=fallo');
reg('4_sin_secreto', await esperar(() => eventos.slice(n2).find((e) => e.t === 'evento'), 30, 'evento 4'));
await sleep(2000); reg('4_no_hubo_canje', !eventos.slice(n2).some((e) => e.t === 'confirmar'));

// 5) un secreto con caracteres raros no se inyecta en la pagina: llega sin c
const n3 = eventos.length; vuelta("misociovirtual://google?estado=confirmar&c=%27%29%3Balert%281%29%2F%2F");
const ev5 = await esperar(() => eventos.slice(n3).find((e) => e.t === 'evento'), 30, 'evento 5');
reg('5_secreto_raro', ev5); await sleep(1500); reg('5_no_hubo_canje', !eventos.slice(n3).some((e) => e.t === 'confirmar'));

// 6) la app cerrada por el sistema: el secreto espera y se entrega cuando la pagina carga y lo pide
adb(`shell am force-stop ${PKG}`); await sleep(2000);
const n4 = eventos.length;
adb(`shell "am start -n ${PKG}/.MainActivity -a android.intent.action.VIEW -d 'misociovirtual://google?estado=confirmar&c=Secreto_6-frio'"`);
reg('6_arranque_en_frio', await esperar(() => eventos.slice(n4).find((e) => e.t === 'confirmar'), 60, 'canje 6'));

// 7) un esquema de otra app (otro host) no dispara nada
const n5 = eventos.length; adb(`shell "am start -a android.intent.action.VIEW -d 'misociovirtual://otro?c=Secreto_7' ${PKG}"`); await sleep(5000);
reg('7_otro_host_ignorado', !eventos.slice(n5).some((e) => e.t === 'confirmar' || (e.t === 'evento')));

adb('logcat -d -s SVMi:V AndroidRuntime:E > cap/google/logcat.txt');
reg('cierres_de_la_app', adb('logcat -d -s AndroidRuntime:E | grep -c "FATAL EXCEPTION" || true'));
const ok = R['1_pagina_cargada_en_la_app']?.google === 1 && R['2_canje']?.estado === 'entrado' && R['2_canje']?.conCookie === true && R['3_repetido']?.estado === 'nada'
  && R['4_no_hubo_canje'] && R['5_secreto_raro'] && R['5_no_hubo_canje'] && R['6_arranque_en_frio']?.estado === 'entrado' && R['7_otro_host_ignorado'] && R['cierres_de_la_app'] === '0';
reg('RESULTADO', ok ? 'TODO BIEN' : 'FALLO');
srv.close(); process.exit(ok ? 0 : 1);
