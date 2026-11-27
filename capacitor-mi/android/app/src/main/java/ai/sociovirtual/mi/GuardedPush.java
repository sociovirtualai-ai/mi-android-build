package ai.sociovirtual.mi;

import android.Manifest;
import android.content.Context;
import android.util.Log;
import com.capacitorjs.plugins.pushnotifications.PushNotificationsPlugin;
import com.getcapacitor.JSObject;
import com.getcapacitor.PluginCall;
import com.getcapacitor.PluginMethod;
import com.getcapacitor.annotation.CapacitorPlugin;
import com.getcapacitor.annotation.Permission;
import java.util.List;

/**
 * PushNotifications con una guarda: si Firebase no esta configurado (no hay google-services.json), register() NO llama a Firebase
 * (el plugin de serie tira IllegalStateException en un hilo nativo y mata la app). En su lugar rechaza la promesa y manda el
 * evento registrationError, que es lo que la web ya sabe atender.
 */
@CapacitorPlugin(
    name = "PushNotifications",
    permissions = @Permission(strings = { Manifest.permission.POST_NOTIFICATIONS }, alias = "receive")
)
public class GuardedPush extends PushNotificationsPlugin {
    private boolean firebaseListo() {
        try {
            Class<?> fa = Class.forName("com.google.firebase.FirebaseApp");
            List<?> apps = (List<?>) fa.getMethod("getApps", Context.class).invoke(null, getContext());
            return apps != null && !apps.isEmpty();
        } catch (Throwable t) {
            Log.w("SVMi", "push: no se pudo consultar FirebaseApp: " + t);
            return false;
        }
    }

    @PluginMethod
    @Override
    public void register(PluginCall call) {
        if (!firebaseListo()) {
            Log.i("SVMi", "push: Firebase no configurado, register() rechazado sin llamar a Firebase");
            JSObject e = new JSObject();
            e.put("error", "FCM no configurado (falta google-services.json)");
            notifyListeners("registrationError", e, true);
            call.reject("FCM no configurado (falta google-services.json)", "FCM_NO_CONFIGURADO");
            return;
        }
        Log.i("SVMi", "push: Firebase configurado, register() sigue al plugin de serie");
        super.register(call);
    }
}
