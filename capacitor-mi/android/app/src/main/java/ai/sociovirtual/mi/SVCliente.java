package ai.sociovirtual.mi;

import android.graphics.Bitmap;
import android.net.Uri;
import android.util.Log;
import android.webkit.RenderProcessGoneDetail;
import android.webkit.WebResourceError;
import android.webkit.WebResourceRequest;
import android.webkit.WebResourceResponse;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import com.getcapacitor.Bridge;
import com.getcapacitor.BridgeWebViewClient;
import java.io.ByteArrayInputStream;
import java.util.Arrays;
import java.util.List;
import java.util.Locale;

/**
 * El cliente de la WebView: lo de Capacitor (puente, listeners de los plugins) mas lo de android-mi:
 * links de afuera en Custom Tab, pantalla de "Sin conexion" con Reintentar y recuperacion si muere el proceso de la web.
 */
public class SVCliente extends BridgeWebViewClient {
    private final MainActivity a;

    private static final List<Integer> CODIGOS_DE_RED = Arrays.asList(
        WebViewClient.ERROR_HOST_LOOKUP, WebViewClient.ERROR_CONNECT, WebViewClient.ERROR_TIMEOUT, WebViewClient.ERROR_IO,
        WebViewClient.ERROR_PROXY_AUTHENTICATION, WebViewClient.ERROR_FAILED_SSL_HANDSHAKE, WebViewClient.ERROR_UNKNOWN);

    /** Reintentos solos desde la pantalla "Sin conexion" (3, 6, 12, 24, 30, 30 s). En el emulador limpio la primera carga a veces no tiene red todavia (26-nov). */
    private int intentos = 0;
    private static final int MAX_INTENTOS = 6;

    public SVCliente(Bridge bridge, MainActivity a) {
        super(bridge);
        this.a = a;
    }

    @Override
    public boolean shouldOverrideUrlLoading(WebView view, WebResourceRequest request) {
        Uri u = request.getUrl();
        String esquema = u.getScheme() == null ? "" : u.getScheme().toLowerCase(Locale.ROOT);
        if (rutaInterna(u)) return true;
        if (esquema.equals("about") || esquema.equals("blob") || esquema.equals("data") || a.esPropio(u)) return false;
        // Un iframe de otro origen puede cargar; la pagina principal de otro origen se abre afuera (como en la app de escritorio y en iPhone).
        if (!request.isForMainFrame() && esquema.equals("https")) return false;
        if (request.isForMainFrame() || request.hasGesture()) a.abrirAfuera(u);
        return true;
    }

    /**
     * Capacitor sirve archivos locales y un proxy HTTP en rutas /_capacitor_* del origen cargado. Con la web remota esa superficie no se usa:
     * se corta, para que un script de la pagina no pueda pedirle al telefono archivos de la app.
     */
    private static boolean rutaInterna(Uri u) {
        String p = u.getPath();
        return p != null && (p.startsWith("/_capacitor_file_") || p.startsWith("/_capacitor_content_") || p.startsWith("/_capacitor_http_interceptor_"));
    }

    @Override
    public WebResourceResponse shouldInterceptRequest(WebView view, WebResourceRequest request) {
        if (rutaInterna(request.getUrl())) {
            Log.w(MainActivity.TAG, "ruta interna de Capacitor cortada: " + request.getUrl().getPath());
            return new WebResourceResponse("text/plain", "utf-8", 404, "Not Found", null, new ByteArrayInputStream(new byte[0]));
        }
        return super.shouldInterceptRequest(view, request);
    }

    @Override
    public void onPageFinished(WebView view, String url) {
        super.onPageFinished(view, url);
        if (url.startsWith("http") && !a.fallo) intentos = 0;
        Log.i(MainActivity.TAG, "cargada " + url + " titulo=" + view.getTitle());
    }

    @Override
    public void onPageStarted(WebView view, String url, Bitmap favicon) {
        super.onPageStarted(view, url, favicon);
        // Un intento nuevo de abrir la web (Reintentar, volver a la app): se limpia el aviso. Si falla otra vez, onReceivedError lo vuelve a poner.
        // (No se limpia en onPageFinished: la pagina de error de Chromium termina con la URL que fallo y borraria el aviso apenas se pone.)
        if (url.startsWith("http")) { a.fallo = false; a.mostrandoAviso = false; }
        Log.i(MainActivity.TAG, "inicio " + url);
    }

    @Override
    public void onReceivedError(WebView view, WebResourceRequest request, WebResourceError error) {
        super.onReceivedError(view, request, error);
        Log.w(MainActivity.TAG, "error " + error.getErrorCode() + " " + error.getDescription() + " en " + request.getUrl() + " principal=" + request.isForMainFrame());
        if (request.isForMainFrame() && CODIGOS_DE_RED.contains(error.getErrorCode())) mostrarAviso(view);
    }

    @Override
    public boolean onRenderProcessGone(WebView view, RenderProcessGoneDetail detail) {
        super.onRenderProcessGone(view, detail);
        // El proceso de la web murio (o lo mato el sistema por memoria): sin esto se cae la app. Se arma la actividad de nuevo (web nueva, misma sesion).
        Log.w(MainActivity.TAG, "proceso de la web terminado; se recrea la pantalla");
        a.ui.post(a::recreate);
        return true;
    }

    /** Pantalla propia con "Reintentar" para cuando la web no se puede mostrar (sin internet). */
    private void mostrarAviso(WebView view) {
        a.fallo = true;
        a.mostrandoAviso = true;
        boolean osc = a.esOscuro();
        String fondo = osc ? "#0e0f11" : "#ffffff";
        String texto = osc ? "#f4f4f2" : "#111111";
        String origen = Uri.parse(BuildConfig.SV_ORIGEN).toString();
        String html = "<!doctype html><html lang=\"es\"><head><meta charset=\"utf-8\"><meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">"
            + "<style>body{margin:0;min-height:100vh;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:12px;font:17px system-ui,sans-serif;background:" + fondo + ";color:" + texto + ";text-align:center;padding:24px}"
            + "a{font:inherit;color:inherit;border:1px solid currentColor;border-radius:10px;padding:10px 18px;text-decoration:none}p{margin:0;opacity:.7}</style></head>"
            + "<body><h1 style=\"font-size:22px;margin:0\">" + a.getString(R.string.sin_conexion) + "</h1><p>" + a.getString(R.string.no_se_pudo_abrir) + "</p>"
            + "<a href=\"" + origen + "\">" + a.getString(R.string.reintentar) + "</a></body></html>";
        view.loadDataWithBaseURL(null, html, "text/html", "utf-8", null);
        if (intentos < MAX_INTENTOS) {
            long espera = Math.min(30_000L, 3_000L << intentos);
            intentos++;
            Log.i(MainActivity.TAG, "sin conexion: reintento solo " + intentos + " en " + espera + " ms");
            a.ui.postDelayed(() -> { if (a.mostrandoAviso && !a.isFinishing()) a.recargarOrigen(); }, espera);
        }
    }
}
