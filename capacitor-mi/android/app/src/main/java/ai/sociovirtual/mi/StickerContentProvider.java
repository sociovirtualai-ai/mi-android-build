package ai.sociovirtual.mi;

import android.content.ContentProvider;
import android.content.ContentValues;
import android.content.Context;
import android.content.UriMatcher;
import android.content.res.AssetFileDescriptor;
import android.database.Cursor;
import android.database.MatrixCursor;
import android.net.Uri;
import android.os.ParcelFileDescriptor;
import android.util.Log;
import java.io.File;
import java.io.FileNotFoundException;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.util.List;
import org.json.JSONArray;
import org.json.JSONObject;

/**
 * El ContentProvider que WhatsApp le pide a la app para leer los packs de Socio Virtual (el contrato de github.com/WhatsApp/stickers, Android/StickerContentProvider).
 * Rutas: metadata (todos los packs), metadata/<pack>, stickers/<pack> y stickers_asset/<pack>/<archivo>. Los datos salen de assets/stickers/stickers.json.
 * Solo WhatsApp lo lee (readPermission com.whatsapp.sticker.READ en el manifest). Un archivo se sirve solo si figura en el catalogo (nada de rutas libres).
 */
public class StickerContentProvider extends ContentProvider {
    private static final String METADATA = "metadata";
    private static final String STICKERS = "stickers";
    private static final String STICKERS_ASSET = "stickers_asset";
    private static final int CODIGO_TODOS = 1, CODIGO_UNO = 2, CODIGO_STICKERS = 3, CODIGO_ARCHIVO = 4;

    private static final String PLAY = "https://play.google.com/store/apps/details?id=ai.sociovirtual.mi";
    private static final String APP_STORE = "https://apps.apple.com/ar/app/mi-socio-virtual/id6838723464";

    private UriMatcher matcher;

    @Override
    public boolean onCreate() {
        String autoridad = Stickers.autoridad(requireContext());
        matcher = new UriMatcher(UriMatcher.NO_MATCH);
        matcher.addURI(autoridad, METADATA, CODIGO_TODOS);
        matcher.addURI(autoridad, METADATA + "/*", CODIGO_UNO);
        matcher.addURI(autoridad, STICKERS + "/*", CODIGO_STICKERS);
        matcher.addURI(autoridad, STICKERS_ASSET + "/*/*", CODIGO_ARCHIVO);
        return true;
    }

    @Override
    public Cursor query(Uri uri, String[] projection, String selection, String[] selectionArgs, String sortOrder) {
        try {
            switch (matcher.match(uri)) {
                case CODIGO_TODOS: return metadata(uri, null);
                case CODIGO_UNO: return metadata(uri, uri.getLastPathSegment());
                case CODIGO_STICKERS: return stickers(uri, uri.getLastPathSegment());
                default: throw new IllegalArgumentException("Uri desconocida: " + uri);
            }
        } catch (IllegalArgumentException e) {
            throw e;
        } catch (Exception e) {
            Log.w(MainActivity.TAG, "stickers: query " + uri + ": " + e);
            return null;
        }
    }

    /** Una fila por pack (o la del pack pedido). */
    private Cursor metadata(Uri uri, String soloEste) throws Exception {
        MatrixCursor c = new MatrixCursor(new String[] {
            "sticker_pack_identifier", "sticker_pack_name", "sticker_pack_publisher", "sticker_pack_icon", "android_play_store_link", "ios_app_download_link",
            "sticker_pack_publisher_email", "sticker_pack_publisher_website", "sticker_pack_privacy_policy_website", "sticker_pack_license_agreement_website",
            "image_data_version", "whatsapp_will_not_cache_stickers", "animated_sticker_pack" });
        JSONObject cat = Stickers.catalogo(requireContext());
        JSONArray packs = cat.getJSONArray("sticker_packs");
        for (int i = 0; i < packs.length(); i++) {
            JSONObject p = packs.getJSONObject(i);
            if (soloEste != null && !soloEste.equals(p.getString("identifier"))) continue;
            c.addRow(new Object[] {
                p.getString("identifier"), p.getString("name"), cat.getString("publisher"), p.getString("tray_image_file"), PLAY, APP_STORE,
                "", cat.optString("publisher_website", ""), "", "",
                p.optString("image_data_version", "1"), p.optBoolean("avoid_cache", false) ? 1 : 0, p.optBoolean("animated_sticker_pack", false) ? 1 : 0 });
        }
        c.setNotificationUri(requireContext().getContentResolver(), uri);
        return c;
    }

    /** Una fila por sticker del pack: archivo, emojis (separados por coma) y texto de accesibilidad. */
    private Cursor stickers(Uri uri, String id) throws Exception {
        MatrixCursor c = new MatrixCursor(new String[] { "sticker_file_name", "sticker_emoji", "sticker_accessibility_text" });
        JSONObject p = Stickers.paquete(requireContext(), id);
        if (p != null) {
            JSONArray lista = p.getJSONArray("stickers");
            for (int i = 0; i < lista.length(); i++) {
                JSONObject s = lista.getJSONObject(i);
                JSONArray emojis = s.getJSONArray("emojis");
                StringBuilder e = new StringBuilder();
                for (int j = 0; j < emojis.length(); j++) { if (j > 0) e.append(','); e.append(emojis.getString(j)); }
                c.addRow(new Object[] { s.getString("image_file"), e.toString(), s.optString("accessibility_text", "") });
            }
        }
        c.setNotificationUri(requireContext().getContentResolver(), uri);
        return c;
    }

    @Override
    public AssetFileDescriptor openAssetFile(Uri uri, String mode) throws FileNotFoundException {
        if (matcher.match(uri) != CODIGO_ARCHIVO) throw new IllegalArgumentException("Uri desconocida: " + uri);
        List<String> partes = uri.getPathSegments();
        if (partes.size() != 3) throw new IllegalArgumentException("Uri desconocida: " + uri);
        String id = partes.get(1), archivo = partes.get(2);
        if (!figura(id, archivo)) throw new FileNotFoundException("no figura en el catalogo: " + id + "/" + archivo);
        try {
            File copia = copiarAlCache(id, archivo);
            return new AssetFileDescriptor(ParcelFileDescriptor.open(copia, ParcelFileDescriptor.MODE_READ_ONLY), 0, copia.length());
        } catch (IOException e) {
            throw new FileNotFoundException(id + "/" + archivo + ": " + e.getMessage());
        }
    }

    /** El archivo es la bandeja o uno de los stickers de ese pack. */
    private boolean figura(String id, String archivo) {
        JSONObject p = Stickers.paquete(requireContext(), id);
        if (p == null) return false;
        try {
            if (archivo.equals(p.getString("tray_image_file"))) return true;
            JSONArray lista = p.getJSONArray("stickers");
            for (int i = 0; i < lista.length(); i++) if (archivo.equals(lista.getJSONObject(i).getString("image_file"))) return true;
        } catch (Exception e) { Log.w(MainActivity.TAG, "stickers: catalogo: " + e); }
        return false;
    }

    /** El asset sale a un archivo del cache (un descriptor de archivo anda aunque el asset este comprimido en el .apk). Se escribe a un temporal y se renombra. */
    private File copiarAlCache(String id, String archivo) throws IOException {
        File carpeta = new File(requireContext().getCacheDir(), "stickers/" + id);
        if (!carpeta.isDirectory() && !carpeta.mkdirs()) throw new IOException("no se pudo crear " + carpeta);
        File destino = new File(carpeta, archivo);
        if (destino.isFile() && destino.length() > 0) return destino;
        File temporal = new File(carpeta, archivo + ".tmp");
        try (InputStream in = requireContext().getAssets().open("stickers/" + id + "/" + archivo); OutputStream out = new FileOutputStream(temporal)) {
            byte[] buf = new byte[16384];
            int n;
            while ((n = in.read(buf)) > 0) out.write(buf, 0, n);
        }
        if (!temporal.renameTo(destino)) throw new IOException("no se pudo guardar " + destino);
        return destino;
    }

    @Override
    public String getType(Uri uri) {
        String autoridad = Stickers.autoridad(requireContext());
        switch (matcher.match(uri)) {
            case CODIGO_TODOS: return "vnd.android.cursor.dir/vnd." + autoridad + "." + METADATA;
            case CODIGO_UNO: return "vnd.android.cursor.item/vnd." + autoridad + "." + METADATA;
            case CODIGO_STICKERS: return "vnd.android.cursor.dir/vnd." + autoridad + "." + STICKERS;
            case CODIGO_ARCHIVO: return uri.getLastPathSegment().endsWith(".png") ? "image/png" : "image/webp";
            default: throw new IllegalArgumentException("Uri desconocida: " + uri);
        }
    }

    @Override public Uri insert(Uri uri, ContentValues values) { throw new UnsupportedOperationException("solo lectura"); }
    @Override public int delete(Uri uri, String selection, String[] selectionArgs) { throw new UnsupportedOperationException("solo lectura"); }
    @Override public int update(Uri uri, ContentValues values, String selection, String[] selectionArgs) { throw new UnsupportedOperationException("solo lectura"); }
}
