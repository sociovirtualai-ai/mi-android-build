package ai.sociovirtual.mi;

import android.Manifest;
import android.app.Activity;
import android.content.ActivityNotFoundException;
import android.content.Intent;
import android.content.pm.ApplicationInfo;
import android.content.res.Configuration;
import android.animation.ArgbEvaluator;
import android.animation.ValueAnimator;
import android.graphics.Color;
import android.graphics.drawable.ColorDrawable;
import android.net.Uri;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.util.Log;
import android.view.View;
import android.webkit.CookieManager;
import android.webkit.PermissionRequest;
import android.webkit.ValueCallback;
import android.webkit.WebSettings;
import android.webkit.WebView;
import androidx.activity.OnBackPressedCallback;
import androidx.activity.result.ActivityResultLauncher;
import androidx.activity.result.contract.ActivityResultContracts;
import androidx.biometric.BiometricManager;
import androidx.biometric.BiometricPrompt;
import androidx.browser.customtabs.CustomTabsIntent;
import androidx.core.content.ContextCompat;
import androidx.core.graphics.Insets;
import androidx.core.view.ViewCompat;
import androidx.core.view.WindowCompat;
import androidx.core.view.WindowInsetsCompat;
import androidx.core.view.WindowInsetsControllerCompat;
import androidx.webkit.WebSettingsCompat;
import androidx.webkit.WebViewCompat;
import androidx.webkit.WebViewFeature;
import com.getcapacitor.Bridge;
import com.getcapacitor.BridgeActivity;
import java.io.File;
import java.util.Collections;
import java.util.Locale;
import org.json.JSONObject;

/**
 * Mi Socio Virtual en Android con Capacitor: la web de la app de clientes (mi.) dentro de la WebView de Capacitor.
 * Hace todo lo que hacia android-mi/MainActivity.kt (cookie de canal, senales svAndroid + user agent, area segura y teclado, barra de estado
 * segun la pagina, adjuntos con Camara y Fotos, microfono, descargas con hoja de compartir, links de afuera, atras, sin conexion)
 * mas lo del piloto (flush de cookies, llaves de acceso, push protegido). El resto de las piezas esta en SVCliente, SVChrome, Descargas y GuardedPush.
 */
public class MainActivity extends BridgeActivity {
    static final String TAG = "SVMi";

    final Handler ui = new Handler(Looper.getMainLooper());
    /** La vuelta de Google que llego por misociovirtual://google y la web todavia no confirmo haber recibido (JSON del evento sv-iphone-google). */
    private String googlePendiente = null;
    private boolean oscuro = false;
    private boolean alFrente = false;
    private View raiz;
    private Uri origen = Uri.parse(BuildConfig.SV_ORIGEN);
    /** Pantalla de "Sin conexion" a la vista (SVCliente la pone y la saca). */
    boolean fallo = false;
    boolean mostrandoAviso = false;

    // adjuntos y microfono (los usa SVChrome)
    ValueCallback<Uri[]> pendienteArchivos;
    Uri fotoUri;
    File fotoArchivo;
    PermissionRequest pendienteMicrofono;

    // Se registran como campos: tienen que existir antes de que la actividad arranque.
    final ActivityResultLauncher<Intent> selectorArchivos = registerForActivityResult(new ActivityResultContracts.StartActivityForResult(), r -> {
        ValueCallback<Uri[]> cb = pendienteArchivos;
        pendienteArchivos = null;
        Uri[] uris = null;
        if (r.getResultCode() == Activity.RESULT_OK) {
            java.util.List<Uri> lista = new java.util.ArrayList<>();
            Intent d = r.getData();
            if (d != null && d.getClipData() != null) for (int i = 0; i < d.getClipData().getItemCount(); i++) lista.add(d.getClipData().getItemAt(i).getUri());
            if (d != null && d.getData() != null && lista.isEmpty()) lista.add(d.getData());
            // La app de camara escribe en el archivo que se le dio y no devuelve datos.
            if (lista.isEmpty() && fotoArchivo != null && fotoArchivo.length() > 0 && fotoUri != null) lista.add(fotoUri);
            uris = lista.toArray(new Uri[0]);
        }
        fotoUri = null;
        fotoArchivo = null;
        if (cb != null) cb.onReceiveValue(uris);
    });

    final ActivityResultLauncher<String> permisoMicrofono = registerForActivityResult(new ActivityResultContracts.RequestPermission(), ok -> {
        PermissionRequest p = pendienteMicrofono;
        pendienteMicrofono = null;
        if (p != null) {
            if (ok) p.grant(new String[] { PermissionRequest.RESOURCE_AUDIO_CAPTURE });
            else p.deny();
        }
    });

    /** El pedido de "agregar pack" a WhatsApp que espera respuesta (id del pedido de la web). La pantalla de WhatsApp devuelve OK o cancelado con el motivo. */
    private String stickersPendiente = null;
    final ActivityResultLauncher<Intent> agregarStickers = registerForActivityResult(new ActivityResultContracts.StartActivityForResult(), r -> {
        String id = stickersPendiente;
        stickersPendiente = null;
        if (id == null) return;
        String motivo = r.getData() == null ? null : r.getData().getStringExtra("validation_error");
        if (motivo != null) Log.w(TAG, "stickers: WhatsApp rechazo el pack: " + motivo);
        responderStickers(id, r.getResultCode() == Activity.RESULT_OK ? "ok" : motivo != null ? "error" : "cancelado");
    });

    // La cookie del navegador a disco: flush() al pasar al fondo (como onPause de android-mi) y cada 100 ms al frente,
    // porque `am force-stop` no llama a onPause y Chromium solo vuelca cada ~30 s (medido en el piloto).
    private final Runnable volcado = new Runnable() {
        @Override public void run() {
            if (!alFrente) return;
            CookieManager.getInstance().flush();
            ui.postDelayed(this, 100);
        }
    };

    // Lee el color de la barra que la web mantiene segun su tema (meta theme-color) y deja la barra de estado clara u oscura para que se lea.
    private final Runnable vigia = new Runnable() {
        @Override public void run() {
            if (!alFrente) return;
            Bridge b = getBridge();
            if (b != null) {
                b.getWebView().evaluateJavascript(
                    "(function(){var m=document.querySelectorAll('meta[name=theme-color]');for(var i=0;i<m.length;i++){var q=m[i].media;if(!q||matchMedia(q).matches)return m[i].content}return ''})()",
                    r -> {
                        String c = r == null ? "" : r.replace("\"", "");
                        Integer color = parseHex(c);
                        if (color != null && raiz != null && (animBarra == null || !animBarra.isRunning())) {
                            double lum = 0.299 * Color.red(color) + 0.587 * Color.green(color) + 0.114 * Color.blue(color);
                            boolean osc = lum < 150;
                            raiz.setBackgroundColor(color);   // detras de las barras del sistema: el color de la pagina, sin franjas
                            if (osc != oscuro) { oscuro = osc; aplicarBarras(); }
                        }
                    });
            }
            ui.postDelayed(this, 1500);
        }
    };

    @Override
    public void onCreate(Bundle savedInstanceState) {
        // La cookie que elige la entrada se pone ANTES de que Capacitor cargue server.url.
        ponerCanal();
        oscuro = (getResources().getConfiguration().uiMode & Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES;
        super.onCreate(savedInstanceState);
        Bridge b = getBridge();
        if (b == null) return;
        WebView w = b.getWebView();
        // Orden: el plugin de push propio se registra DESPUES de crear el bridge (el ultimo con el mismo nombre gana; medido en el piloto).
        b.registerPlugin(GuardedPush.class);
        b.setWebViewClient(new SVCliente(b, this));
        w.setWebChromeClient(new SVChrome(b, this));
        w.setDownloadListener((url, ua, disposicion, mime, largo) -> Descargas.alBajar(this, url, ua, disposicion, mime));
        w.setOverScrollMode(View.OVER_SCROLL_NEVER);   // la pagina no se estira; lo que scrollea es cada lista de la web
        w.setVerticalScrollBarEnabled(false);
        w.setBackgroundColor(getColor(R.color.fondo));

        // La web se queda dentro del area segura (barra de estado, muesca, barra de gestos) y se achica con el teclado:
        // con targetSdk 35+ Android dibuja de borde a borde y el teclado ya no redimensiona la ventana solo.
        raiz = (View) w.getParent();
        raiz.setBackgroundColor(getColor(R.color.fondo));
        ViewCompat.setOnApplyWindowInsetsListener(raiz, (v, insets) -> {
            Insets barras = insets.getInsets(WindowInsetsCompat.Type.systemBars() | WindowInsetsCompat.Type.displayCutout());
            Insets teclado = insets.getInsets(WindowInsetsCompat.Type.ime());
            v.setPadding(barras.left, barras.top, barras.right, Math.max(barras.bottom, teclado.bottom));
            return WindowInsetsCompat.CONSUMED;
        });
        aplicarBarras();
        Descargas.limpiarViejas(this);

        // Atras: la web va hacia atras; en la pantalla de "Sin conexion" o en la primera pagina se sale de la app.
        getOnBackPressedDispatcher().addCallback(this, new OnBackPressedCallback(true) {
            @Override public void handleOnBackPressed() {
                Bridge br = getBridge();
                WebView wv = br == null ? null : br.getWebView();
                boolean atras = wv != null && wv.canGoBack() && !mostrandoAviso;
                Log.i(TAG, "atras: canGoBack=" + (wv != null && wv.canGoBack()) + " aviso=" + mostrandoAviso + " -> " + (atras ? "la web va atras" : "salir"));
                if (atras) wv.goBack();
                else moveTaskToBack(true);   // en la primera pagina se sale a la pantalla de inicio (lo que hace Android con una actividad raiz)
            }
        });

        Uri pedido = elegirOrigen(getIntent());
        if (pedido != null && !pedido.equals(origen)) { origen = pedido; w.loadUrl(origen.toString()); }
        Uri enlace = enlaceDeStickers(getIntent());
        if (enlace != null) w.loadUrl(enlace.toString());
        recibirGoogle(getIntent());
    }

    /** El WebView se prepara antes de que Capacitor cargue la pagina: las senales de la app tienen que estar desde el primer documento. */
    @Override
    protected void load() {
        WebView w = findViewById(com.getcapacitor.android.R.id.webview);
        if (w != null) prepararWeb(w);
        super.load();
    }

    private void prepararWeb(WebView w) {
        WebSettings s = w.getSettings();
        s.setSupportZoom(false);
        s.setBuiltInZoomControls(false);
        s.setDisplayZoomControls(false);
        s.setSupportMultipleWindows(true);   // window.open y target=_blank pasan por onCreateWindow (SVChrome)
        s.setAllowFileAccess(false);
        s.setAllowContentAccess(false);
        if (WebViewFeature.isFeatureSupported(WebViewFeature.ALGORITHMIC_DARKENING)) WebSettingsCompat.setAlgorithmicDarkeningAllowed(s, false);
        // Llaves de acceso (WebAuthn) para la app: sin esto PublicKeyCredential no existe en la WebView (medido en el piloto).
        if (WebViewFeature.isFeatureSupported(WebViewFeature.WEB_AUTHENTICATION)) {
            WebSettingsCompat.setWebAuthenticationSupport(s, WebSettingsCompat.WEB_AUTHENTICATION_SUPPORT_FOR_APP);
            Log.i(TAG, "webauthn: activado para la app");
        } else Log.w(TAG, "webauthn: este WebView no lo soporta");

        // Senal 2 que la web ve de la app: window.svAndroid (la de escritorio es window.sv y la web la tomaria por una compu). La senal 1 es el user agent (capacitor.config.js).
        String regla = reglaDeOrigen();
        if (WebViewFeature.isFeatureSupported(WebViewFeature.DOCUMENT_START_SCRIPT)) {
            WebViewCompat.addDocumentStartJavaScript(w,
                "window.svAndroid = { version: \"" + BuildConfig.VERSION_NAME + "\", build: \"" + BuildConfig.VERSION_CODE + "\", barra: 0, google: 1, biometria: 1, biometriaTipo: \"" + tipoDeBiometria() + "\", stickers: 1 };",
                Collections.singleton(regla));
        }
        if (WebViewFeature.isFeatureSupported(WebViewFeature.WEB_MESSAGE_LISTENER)) {
            WebViewCompat.addWebMessageListener(w, "svAndroidPuente", Collections.singleton(regla),
                (view, mensaje, uri, esPrincipal, respuesta) -> { if (!esPrincipal) return; String datos = mensaje.getData(); if (!aplicarColorDeBarra(datos) && !mensajeGoogle(datos) && !mensajeBiometria(datos) && !mensajeStickers(datos)) Descargas.alRecibirMensaje(this, datos); });
        }
    }

    /** Un aparato nuevo no trae la cookie que elige la entrada (la misma que pone /acceso/canal-tiago): sin ella el ingreso cae en el de otra version. */
    private void ponerCanal() {
        if (BuildConfig.SV_CANAL.isEmpty()) return;
        CookieManager c = CookieManager.getInstance();
        c.setAcceptCookie(true);
        c.setCookie(BuildConfig.SV_ORIGEN, "sv_mi=" + BuildConfig.SV_CANAL + "; Path=/; Max-Age=31536000; Secure; HttpOnly; SameSite=Lax");
        c.flush();
    }

    String reglaDeOrigen() {
        Uri o = Uri.parse(BuildConfig.SV_ORIGEN);
        return o.getScheme() + "://" + o.getHost() + (o.getPort() != -1 ? ":" + o.getPort() : "");
    }

    @Override
    protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        Uri nuevo = elegirOrigen(intent);
        Bridge b = getBridge();
        if (nuevo != null && b != null && !nuevo.equals(origen)) { origen = nuevo; b.getWebView().loadUrl(origen.toString()); }
        Uri enlace = enlaceDeStickers(intent);
        if (enlace != null && b != null) b.getWebView().loadUrl(enlace.toString());
        recibirGoogle(intent);
    }

    @Override
    public void onResume() {
        super.onResume();
        Bridge b = getBridge();
        if (fallo && b != null) { fallo = false; mostrandoAviso = false; b.getWebView().loadUrl(origen.toString()); }
        alFrente = true;
        ui.post(volcado);
        ui.post(vigia);
    }

    @Override
    public void onPause() {
        alFrente = false;
        ui.removeCallbacks(volcado);
        ui.removeCallbacks(vigia);
        // La sesion (cookie) queda guardada en disco apenas la app se va al fondo.
        CookieManager.getInstance().flush();
        super.onPause();
    }

    @Override
    public void onDestroy() {
        if (pendienteArchivos != null) { pendienteArchivos.onReceiveValue(null); pendienteArchivos = null; }
        super.onDestroy();
    }

    @Override
    public void onConfigurationChanged(Configuration nueva) {
        super.onConfigurationChanged(nueva);
        // El telefono paso de claro a oscuro (o al reves) con la app abierta: el tema se actualiza solo (uiMode en configChanges), la web sigue prefers-color-scheme.
        if (raiz != null) raiz.setBackgroundColor(getColor(R.color.fondo));
        oscuro = (nueva.uiMode & Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES;
        aplicarBarras();
    }

    // ---------- origen ----------

    /** `--es SVOrigen <url>` al abrir (para probar otro canal). Otra app puede abrir esta actividad: solo se acepta uno de Socio Virtual, salvo en una app de depuracion. */
    private Uri elegirOrigen(Intent i) {
        if (i == null) return null;
        String s = i.getStringExtra("SVOrigen");
        if (s == null) return null;
        Uri u = Uri.parse(s.trim());
        if (!origenValido(u)) return null;
        boolean depurable = (getApplicationInfo().flags & ApplicationInfo.FLAG_DEBUGGABLE) != 0;
        String host = u.getHost() == null ? "" : u.getHost().toLowerCase(Locale.ROOT);
        return (depurable || host.equals("sociovirtual.ai") || host.endsWith(".sociovirtual.ai")) ? u : null;
    }

    private boolean origenValido(Uri u) {
        String host = u.getHost() == null ? "" : u.getHost().toLowerCase(Locale.ROOT);
        if (host.isEmpty()) return false;
        String es = u.getScheme();
        if ("https".equals(es)) return true;
        if ("http".equals(es)) return host.equals("localhost") || host.equals("10.0.2.2") || host.matches("[0-9.]+");
        return false;
    }

    /** Vuelve a abrir la web (lo usa el reintento solo de la pantalla "Sin conexion"). */
    void recargarOrigen() {
        if (getBridge() != null) getBridge().getWebView().loadUrl(origen.toString());
    }

    boolean esPropio(Uri u) {
        String es = u.getScheme();
        String host = u.getHost();
        String miHost = origen.getHost();
        return ("https".equals(es) || "http".equals(es)) && host != null && miHost != null && host.equalsIgnoreCase(miHost);
    }

    // ---------- barras ----------

    private void aplicarBarras() {
        WindowInsetsControllerCompat c = WindowCompat.getInsetsController(getWindow(), getWindow().getDecorView());
        c.setAppearanceLightStatusBars(!oscuro);
        c.setAppearanceLightNavigationBars(!oscuro);
    }

    // La web avisa el color de la barra apenas cambia ({"accion":"barra","color":"#rrggbb"}, color-barra.ts): se pinta con un fundido de 200 ms.
    // Sin esto el color se leía solo cada 1,5 s (vigia) y al pasar a Control la barra de estado quedaba clara hasta 1,5 s con la pantalla ya oscura.
    private ValueAnimator animBarra;

    /** true si el mensaje era de la barra (no se lo pasa a Descargas). */
    private boolean aplicarColorDeBarra(String datos) {
        if (datos == null || !datos.contains("\"barra\"")) return false;
        try {
            JSONObject j = new JSONObject(datos);
            if (!"barra".equals(j.optString("accion"))) return false;
            Integer color = parseHex(j.optString("color", ""));
            if (color != null) ui.post(() -> pintarBarra(color));
        } catch (Exception e) { Log.w(TAG, "color de barra no entendido: " + e); }
        return true;
    }

    private void pintarBarra(int color) {
        if (raiz == null) return;
        double lum = 0.299 * Color.red(color) + 0.587 * Color.green(color) + 0.114 * Color.blue(color);
        boolean osc = lum < 150;
        if (osc != oscuro) { oscuro = osc; aplicarBarras(); }
        int desde = raiz.getBackground() instanceof ColorDrawable ? ((ColorDrawable) raiz.getBackground()).getColor() : color;
        if (animBarra != null) animBarra.cancel();
        if (desde == color) { raiz.setBackgroundColor(color); return; }
        animBarra = ValueAnimator.ofObject(new ArgbEvaluator(), desde, color);
        animBarra.setDuration(200);
        animBarra.addUpdateListener(a -> raiz.setBackgroundColor((int) a.getAnimatedValue()));
        animBarra.start();
    }

    private static Integer parseHex(String s) {
        String h = s.trim();
        if (!h.startsWith("#")) return null;
        h = h.substring(1);
        if (h.length() == 3) { StringBuilder sb = new StringBuilder(); for (char ch : h.toCharArray()) sb.append(ch).append(ch); h = sb.toString(); }
        if (h.length() != 6) return null;
        try { return 0xFF000000 | Integer.parseInt(h, 16); } catch (NumberFormatException e) { return null; }
    }

    boolean esOscuro() { return oscuro; }

    // ---------- vuelta de Google (igual que el iPhone: misociovirtual://google?estado=...&c=<secreto de un solo uso>) ----------

    /** El servidor termina la vuelta de Google con un redirect a misociovirtual://google; la pestana del sistema se cierra sola al abrirse la app (singleTask). Se avisa a la web con el mismo evento que el iPhone. */
    void recibirGoogle(Intent i) {
        Uri u = i == null ? null : i.getData();
        if (u == null || !"misociovirtual".equals(u.getScheme()) || !"google".equals(u.getHost())) return;
        String c = u.getQueryParameter("c");
        String detalle = "{\"fin\":\"completo\"";
        if (c != null && c.length() <= 64 && c.matches("[A-Za-z0-9_-]+")) detalle += ",\"c\":\"" + c + "\"";
        googlePendiente = detalle + "}";
        i.setData(null);   // un solo uso: si la actividad se recrea no se vuelve a entregar
        entregarGoogle();
    }

    /** Se entrega solo a una pagina de Socio Virtual, y se repite hasta que la web avisa que lo recibio (la pagina puede estar cargando o no haber nacido todavia). */
    void entregarGoogle() {
        Bridge b = getBridge();
        if (googlePendiente == null || b == null) return;
        WebView w = b.getWebView();
        String url = w.getUrl();
        if (url == null || !esPropio(Uri.parse(url))) return;
        w.evaluateJavascript("window.dispatchEvent(new CustomEvent('sv-iphone-google',{detail:" + googlePendiente + "}))", null);
    }

    /** La web pide lo pendiente (al cargar o al volver al frente) o avisa que ya lo recibio. */
    private boolean mensajeGoogle(String datos) {
        try {
            String a = new JSONObject(datos).optString("accion");
            if ("google-pendiente".equals(a)) { ui.post(this::entregarGoogle); return true; }
            if ("google-recibido".equals(a)) { googleRecibido(); return true; }
        } catch (Exception e) { /* no es de Google */ }
        return false;
    }

    void googleRecibido() { googlePendiente = null; }

    // ---------- huella / rostro / PIN del telefono (igual que el Face ID del iPhone: la web manda {accion:"biometria",motivo,id} y la app contesta con el evento sv-android-biometria) ----------

    /** Que tiene el aparato para desbloquear: 'huella', 'rostro' o 'ninguno' (solo PIN, patron o clave). Android no dice cual usa la persona: se mira el hardware. */
    String tipoDeBiometria() {
        android.content.pm.PackageManager pm = getPackageManager();
        if (pm.hasSystemFeature(android.content.pm.PackageManager.FEATURE_FINGERPRINT)) return "huella";
        if (pm.hasSystemFeature("android.hardware.biometrics.face") || pm.hasSystemFeature("android.hardware.face")) return "rostro";
        return "ninguno";
    }

    private static final int AUTENTICADORES = BiometricManager.Authenticators.BIOMETRIC_WEAK | BiometricManager.Authenticators.DEVICE_CREDENTIAL;
    private boolean biometriaEnCurso = false;

    private boolean mensajeBiometria(String datos) {
        if (datos == null || !datos.contains("\"biometria\"")) return false;
        try {
            JSONObject j = new JSONObject(datos);
            if (!"biometria".equals(j.optString("accion"))) return false;
            String id = j.optString("id", "");
            String motivo = j.optString("motivo", "Entrar a Mi Socio Virtual");
            if (id.isEmpty() || !id.matches("[A-Za-z0-9_-]{1,64}")) return true;
            ui.post(() -> pedirBiometria(motivo, id));
        } catch (Exception e) { Log.w(TAG, "biometria no entendida: " + e); }
        return true;
    }

    /** Huella o rostro y, si no hay o falla, el PIN del telefono. 'no-disponible': el telefono no tiene nada configurado. */
    private void pedirBiometria(String motivo, String id) {
        if (biometriaEnCurso) { responderBiometria(id, "cancelado"); return; }
        int puede = BiometricManager.from(this).canAuthenticate(AUTENTICADORES);
        if (puede != BiometricManager.BIOMETRIC_SUCCESS) { Log.i(TAG, "biometria: no disponible (" + puede + ")"); responderBiometria(id, "no-disponible"); return; }
        biometriaEnCurso = true;
        BiometricPrompt.PromptInfo info = new BiometricPrompt.PromptInfo.Builder()
            .setTitle("Mi Socio Virtual")
            .setSubtitle(motivo.length() > 120 ? motivo.substring(0, 120) : motivo)
            .setAllowedAuthenticators(AUTENTICADORES)
            .build();
        BiometricPrompt prompt = new BiometricPrompt(this, ContextCompat.getMainExecutor(this), new BiometricPrompt.AuthenticationCallback() {
            @Override public void onAuthenticationSucceeded(BiometricPrompt.AuthenticationResult r) { biometriaEnCurso = false; responderBiometria(id, "ok"); }
            @Override public void onAuthenticationError(int codigo, CharSequence msg) {
                biometriaEnCurso = false;
                boolean sinNada = codigo == BiometricPrompt.ERROR_NO_BIOMETRICS || codigo == BiometricPrompt.ERROR_HW_NOT_PRESENT || codigo == BiometricPrompt.ERROR_HW_UNAVAILABLE || codigo == BiometricPrompt.ERROR_NO_DEVICE_CREDENTIAL;
                Log.i(TAG, "biometria: error " + codigo);
                responderBiometria(id, sinNada ? "no-disponible" : "cancelado");
            }
        });
        try { prompt.authenticate(info); } catch (Exception e) { biometriaEnCurso = false; Log.w(TAG, "biometria: " + e); responderBiometria(id, "cancelado"); }
    }

    private void responderBiometria(String id, String resultado) {
        Bridge b = getBridge();
        if (b == null) return;
        b.getWebView().evaluateJavascript("window.dispatchEvent(new CustomEvent('sv-android-biometria',{detail:{id:\"" + id + "\",resultado:\"" + resultado + "\"}}))", null);
    }

    // ---------- stickers de WhatsApp (la web manda {accion:"stickers",id,pack}; se contesta con el evento sv-android-stickers {id,resultado}) ----------

    /** El link https://mi.sociovirtual.ai/stickers (App Link) abre la app en la pantalla de stickers: la ruta de la web es #/inicio/stickers. null si el intent es otra cosa. */
    private Uri enlaceDeStickers(Intent i) {
        Uri u = i == null ? null : i.getData();
        if (u == null || !"https".equals(u.getScheme()) || u.getHost() == null || !u.getHost().equalsIgnoreCase(origen.getHost())) return null;
        String ruta = u.getPath() == null ? "" : u.getPath();
        if (!ruta.equals("/stickers") && !ruta.startsWith("/stickers/")) return null;
        i.setData(null);   // un solo uso: si la actividad se recrea no se vuelve a abrir
        return origen.buildUpon().fragment("/inicio/stickers").build();
    }

    private boolean mensajeStickers(String datos) {
        if (datos == null || !datos.contains("\"stickers\"")) return false;
        try {
            JSONObject j = new JSONObject(datos);
            if (!"stickers".equals(j.optString("accion"))) return false;
            String id = j.optString("id", "");
            String pack = j.optString("pack", "");
            if (id.isEmpty() || !id.matches("[A-Za-z0-9_-]{1,64}")) return true;
            ui.post(() -> pedirStickers(id, pack));
        } catch (Exception e) { Log.w(TAG, "stickers no entendido: " + e); }
        return true;
    }

    /** Abre WhatsApp en "agregar este pack". 'sin-whatsapp': no hay ningun WhatsApp instalado; 'error': el pack no existe o este WhatsApp no sabe recibir packs (hay que actualizarlo). */
    private void pedirStickers(String id, String pack) {
        if (stickersPendiente != null) { responderStickers(id, "cancelado"); return; }
        org.json.JSONObject p = Stickers.paquete(this, pack);
        if (p == null) { responderStickers(id, "error"); return; }
        java.util.List<String> instalados = Stickers.instalados(this);
        if (instalados.isEmpty()) { responderStickers(id, "sin-whatsapp"); return; }
        try {
            stickersPendiente = id;
            agregarStickers.launch(Stickers.pedido(this, pack, p.getString("name"), instalados));
        } catch (ActivityNotFoundException e) {
            stickersPendiente = null; Log.w(TAG, "stickers: WhatsApp no recibe packs: " + e); responderStickers(id, "error");
        } catch (Exception e) {
            stickersPendiente = null; Log.w(TAG, "stickers: " + e); responderStickers(id, "error");
        }
    }

    private void responderStickers(String id, String resultado) {
        Bridge b = getBridge();
        if (b == null) return;
        b.getWebView().evaluateJavascript("window.dispatchEvent(new CustomEvent('sv-android-stickers',{detail:{id:\"" + id + "\",resultado:\"" + resultado + "\"}}))", null);
    }

    // ---------- links de afuera (login de Google incluido: ventana del sistema, nunca en la WebView) ----------

    void abrirAfuera(Uri u) {
        String esquema = u.getScheme() == null ? "" : u.getScheme().toLowerCase(Locale.ROOT);
        try {
            switch (esquema) {
                case "https":
                    new CustomTabsIntent.Builder().setShowTitle(true)
                        .setColorScheme(oscuro ? CustomTabsIntent.COLOR_SCHEME_DARK : CustomTabsIntent.COLOR_SCHEME_LIGHT).build().launchUrl(this, u);
                    break;
                case "http":
                case "mailto":
                case "tel":
                case "sms":
                    startActivity(new Intent(Intent.ACTION_VIEW, u));
                    break;
                default:
                    Log.w(TAG, "esquema no abierto: " + esquema);
            }
        } catch (ActivityNotFoundException e) {
            try { startActivity(new Intent(Intent.ACTION_VIEW, u)); } catch (Exception e2) { Log.w(TAG, "nada abre " + u); }
        }
    }

    boolean tienePermisoMicrofono() {
        return checkSelfPermission(Manifest.permission.RECORD_AUDIO) == android.content.pm.PackageManager.PERMISSION_GRANTED;
    }
}
