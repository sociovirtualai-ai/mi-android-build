package ai.sociovirtual.mi;

import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageManager;
import java.io.BufferedReader;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.List;
import org.json.JSONArray;
import org.json.JSONObject;

/**
 * Stickers de Socio Virtual para WhatsApp (via oficial: github.com/WhatsApp/stickers). El catalogo es assets/stickers/stickers.json (la copia de capacitor-mi/stickers/, la misma que usa iPhone):
 * lo lee StickerContentProvider (WhatsApp le pide los packs) y esta clase arma el pedido "agregar este pack" que la web dispara con {accion:"stickers", id, pack}.
 * Cada pedido se contesta con el evento sv-android-stickers {id, resultado: ok | cancelado | sin-whatsapp | error}.
 */
final class Stickers {
    static final String ACCION_WHATSAPP = "com.whatsapp.intent.action.ENABLE_STICKER_PACK";
    static final String WHATSAPP = "com.whatsapp";
    static final String WHATSAPP_BUSINESS = "com.whatsapp.w4b";

    private static JSONObject catalogo;

    private Stickers() {}

    static String autoridad(Context c) { return c.getPackageName() + ".stickercontentprovider"; }

    /** El catalogo entero (stickers.json de assets), leido una sola vez. */
    static synchronized JSONObject catalogo(Context c) throws Exception {
        if (catalogo != null) return catalogo;
        try (InputStream in = c.getAssets().open("stickers/stickers.json");
             BufferedReader r = new BufferedReader(new InputStreamReader(in, StandardCharsets.UTF_8))) {
            StringBuilder sb = new StringBuilder();
            String linea;
            while ((linea = r.readLine()) != null) sb.append(linea).append('\n');
            catalogo = new JSONObject(sb.toString());
        }
        return catalogo;
    }

    /** El pack con ese identificador, o null si no existe (o el catalogo no se pudo leer). */
    static JSONObject paquete(Context c, String id) {
        if (id == null) return null;
        try {
            JSONArray packs = catalogo(c).getJSONArray("sticker_packs");
            for (int i = 0; i < packs.length(); i++) if (id.equals(packs.getJSONObject(i).getString("identifier"))) return packs.getJSONObject(i);
        } catch (Exception e) { android.util.Log.w(MainActivity.TAG, "stickers: catalogo ilegible: " + e); }
        return null;
    }

    /** Los WhatsApp instalados en el telefono (el normal y el Business), en ese orden. Necesita los <queries> del manifest. */
    static List<String> instalados(Context c) {
        List<String> lista = new ArrayList<>();
        PackageManager pm = c.getPackageManager();
        for (String p : new String[] { WHATSAPP, WHATSAPP_BUSINESS }) {
            try { pm.getPackageInfo(p, 0); lista.add(p); } catch (PackageManager.NameNotFoundException e) { /* no esta */ }
        }
        return lista;
    }

    /** El pedido oficial de WhatsApp. Con un solo WhatsApp instalado va directo a el; con los dos, la persona elige (el selector del sistema). */
    static Intent pedido(Context c, String id, String nombre, List<String> instalados) {
        Intent i = new Intent(ACCION_WHATSAPP);
        i.putExtra("sticker_pack_id", id);
        i.putExtra("sticker_pack_authority", autoridad(c));
        i.putExtra("sticker_pack_name", nombre);
        if (instalados.size() == 1) { i.setPackage(instalados.get(0)); return i; }
        return Intent.createChooser(i, "Agregar a WhatsApp");
    }
}
