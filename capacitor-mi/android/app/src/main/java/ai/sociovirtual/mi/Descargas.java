package ai.sociovirtual.mi;

import android.content.ActivityNotFoundException;
import android.content.Intent;
import android.net.Uri;
import android.util.Log;
import android.webkit.CookieManager;
import android.webkit.URLUtil;
import android.widget.Toast;
import androidx.core.content.FileProvider;
import java.io.File;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.util.UUID;
import org.json.JSONObject;

/** Descargas: el archivo baja y se ofrece guardarlo o compartirlo (la hoja de compartir del sistema), como android-mi. */
final class Descargas {
    private Descargas() {}

    static void alBajar(MainActivity a, String url, String ua, String disposicion, String mime) {
        String nombre = URLUtil.guessFileName(url, disposicion, mime);
        Log.i(MainActivity.TAG, "descarga: " + (url.length() > 40 ? url.substring(0, 40) : url) + " nombre=" + nombre + " mime=" + mime);
        if (url.startsWith("blob:") || url.startsWith("data:")) {
            // Un blob solo existe dentro de la pagina: se lo pide a la pagina, que lo manda por el puente (svAndroidPuente).
            // XMLHttpRequest y no fetch: la web envuelve window.fetch y rechaza todo lo que no sea del mismo origen ("ErrorRed: Solo se pide al mismo origen"), blob: incluido (medido en el emulador).
            String js = "(function(){function e(m){svAndroidPuente.postMessage(JSON.stringify({accion:'error',mensaje:String(m)}))}try{var x=new XMLHttpRequest();x.open('GET'," + JSONObject.quote(url) + ");x.responseType='blob';"
                + "x.onerror=function(){e('xhr')};x.onload=function(){var b=x.response;var f=new FileReader();f.onerror=function(){e('lectura')};"
                + "f.onload=function(){svAndroidPuente.postMessage(JSON.stringify({accion:'archivo',nombre:" + JSONObject.quote(nombre) + ",mime:b.type||" + JSONObject.quote(mime != null ? mime : "application/octet-stream")
                + ",datos:String(f.result).split(',')[1]||''}))};f.readAsDataURL(b)};x.send()}catch(err){e(err)}})()";
            a.getBridge().getWebView().evaluateJavascript(js, null);
            return;
        }
        if (!url.startsWith("https://") && !url.startsWith("http://")) return;
        Toast.makeText(a, R.string.descargando, Toast.LENGTH_SHORT).show();
        final String cookie = CookieManager.getInstance().getCookie(url);
        new Thread(() -> {
            try {
                HttpURLConnection c = (HttpURLConnection) new URL(url).openConnection();
                c.setConnectTimeout(15000);
                c.setReadTimeout(60000);
                if (cookie != null) c.setRequestProperty("Cookie", cookie);
                if (ua != null) c.setRequestProperty("User-Agent", ua);
                if (c.getResponseCode() < 200 || c.getResponseCode() > 299) throw new IllegalStateException("http " + c.getResponseCode());
                File f = archivoDeDescarga(a, nombre);
                try (InputStream in = c.getInputStream(); FileOutputStream out = new FileOutputStream(f)) {
                    byte[] buf = new byte[16384];
                    int n;
                    while ((n = in.read(buf)) > 0) out.write(buf, 0, n);
                }
                String tipo = mime != null ? mime : (c.getContentType() != null ? c.getContentType() : "application/octet-stream");
                a.ui.post(() -> compartir(a, f, tipo));
            } catch (Exception e) {
                Log.w(MainActivity.TAG, "descarga fallo: " + e);
                a.ui.post(() -> Toast.makeText(a, R.string.no_se_pudo_bajar, Toast.LENGTH_LONG).show());
            }
        }, "descarga").start();
    }

    static void alRecibirMensaje(MainActivity a, String datos) {
        if (datos == null) return;
        try {
            JSONObject j = new JSONObject(datos);
            Log.i(MainActivity.TAG, "descarga: mensaje de la web accion=" + j.optString("accion"));
            if ("error".equals(j.optString("accion"))) {
                Log.w(MainActivity.TAG, "descarga: la web no pudo leer el archivo: " + j.optString("mensaje"));
                Toast.makeText(a, R.string.no_se_pudo_bajar, Toast.LENGTH_LONG).show();
                return;
            }
            if ("archivo".equals(j.optString("accion"))) {
                byte[] bytes = android.util.Base64.decode(j.getString("datos"), android.util.Base64.DEFAULT);
                File f = archivoDeDescarga(a, j.optString("nombre", "archivo"));
                try (FileOutputStream out = new FileOutputStream(f)) { out.write(bytes); }
                String mime = j.optString("mime", "application/octet-stream");
                compartir(a, f, mime.trim().isEmpty() ? "application/octet-stream" : mime);
            }
        } catch (Exception e) {
            Log.w(MainActivity.TAG, "mensaje de la web no entendido: " + e);
            Toast.makeText(a, R.string.no_se_pudo_bajar, Toast.LENGTH_LONG).show();
        }
    }

    private static File archivoDeDescarga(MainActivity a, String nombre) {
        int barra = nombre.lastIndexOf('/');
        String limpio = (barra >= 0 ? nombre.substring(barra + 1) : nombre).replaceAll("[^\\p{L}\\p{N}._ -]", "_");
        if (limpio.trim().isEmpty()) limpio = "archivo";
        File carpeta = new File(a.getCacheDir(), "descargas/" + UUID.randomUUID());
        carpeta.mkdirs();
        return new File(carpeta, limpio);
    }

    private static void compartir(MainActivity a, File f, String mime) {
        Uri uri = FileProvider.getUriForFile(a, a.getPackageName() + ".archivos", f);
        Intent i = new Intent(Intent.ACTION_SEND).setType(mime).putExtra(Intent.EXTRA_STREAM, uri).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
        try { a.startActivity(Intent.createChooser(i, a.getString(R.string.compartir_archivo)).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)); }
        catch (ActivityNotFoundException e) { Toast.makeText(a, R.string.no_se_pudo_bajar, Toast.LENGTH_LONG).show(); }
    }

    static void limpiarViejas(MainActivity a) {
        new Thread(() -> {
            long limite = System.currentTimeMillis() - 24L * 3600_000L;
            for (String n : new String[] { "descargas", "adjuntos" }) {
                File[] hijos = new File(a.getCacheDir(), n).listFiles();
                if (hijos != null) for (File h : hijos) if (h.lastModified() < limite) borrar(h);
            }
        }, "limpieza").start();
    }

    private static void borrar(File f) {
        File[] hijos = f.listFiles();
        if (hijos != null) for (File h : hijos) borrar(h);
        f.delete();
    }
}
