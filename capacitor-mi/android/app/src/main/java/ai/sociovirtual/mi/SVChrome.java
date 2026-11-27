package ai.sociovirtual.mi;

import android.content.Intent;
import android.graphics.Bitmap;
import android.net.Uri;
import android.os.Message;
import android.provider.MediaStore;
import android.util.Log;
import android.webkit.GeolocationPermissions;
import android.webkit.PermissionRequest;
import android.webkit.ValueCallback;
import android.webkit.WebResourceRequest;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import androidx.core.content.FileProvider;
import com.getcapacitor.Bridge;
import com.getcapacitor.BridgeWebChromeClient;
import java.io.File;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;

/**
 * El cliente "chrome" de la WebView: lo de Capacitor (dialogos JS, pantalla completa de video) y lo de android-mi:
 * ventanas nuevas, microfono solo para la pagina propia, y el selector de adjuntos con Camara y Fotos.
 */
public class SVChrome extends BridgeWebChromeClient {
    private final MainActivity a;

    public SVChrome(Bridge bridge, MainActivity a) {
        super(bridge);
        this.a = a;
    }

    @Override
    public boolean onCreateWindow(WebView view, boolean isDialog, boolean isUserGesture, Message resultMsg) {
        // target=_blank y window.open: lo propio se abre en la misma pantalla, lo de afuera en el navegador.
        final WebView temporal = new WebView(view.getContext());
        final boolean[] resuelto = { false };
        final java.util.function.Consumer<Uri> destino = u -> {
            if (!resuelto[0] && u != null && !u.toString().equals("about:blank")) {
                resuelto[0] = true;
                if (a.esPropio(u)) view.loadUrl(u.toString()); else a.abrirAfuera(u);
                a.ui.post(() -> { temporal.stopLoading(); temporal.destroy(); });
            }
        };
        temporal.setWebViewClient(new WebViewClient() {
            @Override public boolean shouldOverrideUrlLoading(WebView v, WebResourceRequest r) { destino.accept(r.getUrl()); return true; }
            @Override public void onPageStarted(WebView v, String url, Bitmap f) { destino.accept(Uri.parse(url)); }
        });
        ((WebView.WebViewTransport) resultMsg.obj).setWebView(temporal);
        resultMsg.sendToTarget();
        return true;
    }

    @Override
    public void onPermissionRequest(PermissionRequest request) {
        // Microfono solo para la pagina propia. La camara por la API de captura no se da (adjuntar una foto va por el selector).
        Uri o = request.getOrigin();
        boolean propio = "https".equals(o.getScheme()) && o.getHost() != null && a.esPropio(o);
        boolean soloAudio = request.getResources().length > 0;
        for (String r : request.getResources()) if (!PermissionRequest.RESOURCE_AUDIO_CAPTURE.equals(r)) soloAudio = false;
        if (!propio || !soloAudio) { request.deny(); return; }
        if (a.tienePermisoMicrofono()) {
            request.grant(new String[] { PermissionRequest.RESOURCE_AUDIO_CAPTURE });
        } else {
            if (a.pendienteMicrofono != null) a.pendienteMicrofono.deny();
            a.pendienteMicrofono = request;
            a.permisoMicrofono.launch(android.Manifest.permission.RECORD_AUDIO);
        }
    }

    @Override
    public void onGeolocationPermissionsShowPrompt(String origin, GeolocationPermissions.Callback callback) {
        callback.invoke(origin, false, false);   // la ubicacion no se pide (como android-mi)
    }

    @Override
    public boolean onShowFileChooser(WebView view, ValueCallback<Uri[]> cb, FileChooserParams params) {
        if (a.pendienteArchivos != null) a.pendienteArchivos.onReceiveValue(null);
        a.pendienteArchivos = cb;
        List<String> tipos = new ArrayList<>();
        for (String t : params.getAcceptTypes()) if (t != null && !t.trim().isEmpty()) tipos.add(t);
        boolean aceptaImagen = tipos.isEmpty();
        for (String t : tipos) if (t.startsWith("image") || t.equals("*/*")) aceptaImagen = true;
        Intent camara = aceptaImagen ? intentDeCamara() : null;
        Intent intent;
        try {
            if (params.isCaptureEnabled() && camara != null) intent = camara;
            else {
                intent = Intent.createChooser(params.createIntent(), a.getString(R.string.elegir_archivo));
                if (camara != null) intent.putExtra(Intent.EXTRA_INITIAL_INTENTS, new Intent[] { camara });
            }
        } catch (Exception e) { a.pendienteArchivos = null; cb.onReceiveValue(null); return true; }
        try { a.selectorArchivos.launch(intent); }
        catch (Exception e) {
            Log.w(MainActivity.TAG, "no se pudo abrir el selector: " + e);
            a.pendienteArchivos = null; a.fotoUri = null; a.fotoArchivo = null; cb.onReceiveValue(null);
        }
        return true;
    }

    /** La app de camara del sistema, escribiendo en un archivo propio (no hace falta el permiso de camara). */
    private Intent intentDeCamara() {
        Intent i = new Intent(MediaStore.ACTION_IMAGE_CAPTURE);
        if (i.resolveActivity(a.getPackageManager()) == null) return null;
        try {
            File carpeta = new File(a.getCacheDir(), "adjuntos");
            carpeta.mkdirs();
            File f = new File(carpeta, "foto-" + System.currentTimeMillis() + ".jpg");
            Uri uri = FileProvider.getUriForFile(a, a.getPackageName() + ".archivos", f);
            a.fotoArchivo = f;
            a.fotoUri = uri;
            i.putExtra(MediaStore.EXTRA_OUTPUT, uri);
            i.addFlags(Intent.FLAG_GRANT_WRITE_URI_PERMISSION | Intent.FLAG_GRANT_READ_URI_PERMISSION);
            return i;
        } catch (Exception e) { return null; }
    }
}
