import Foundation
import UIKit
import ActivityKit
import UserNotifications

/// La Live Activity "<Operante> está pensando" en la Dynamic Island y la pantalla de bloqueo (T-325 TIAGO-7, 24-nov-2026; Tiago 14:27) y el puente de las notificaciones.
/// La web manda (por `window.webkit.messageHandlers.svIphone`):
///   {accion: "actividad", estado: "pensando" | "listo" | "fin", nombre, texto, detalle?, estimado?}   -> inicia, actualiza o cierra la actividad
///   `detalle` (opcional, 27-nov): qué está haciendo, en palabras simples ("Revisando el stock"); cuando cambia empieza una fase nueva (el logo saluda y la barra arranca de cero).
///   `estimado` (opcional): segundos que se estiman para esa fase (5 a 300; sin él, 30).
///   {accion: "notificaciones"}                                                     -> pide el permiso (si ya se dio, no vuelve a preguntar) y registra el aparato en APNs (devuelve el token)
///   {accion: "abrirVisto"}                                                         -> la web ya abrió el chat del aviso tocado (0.3.7)
/// y la cáscara contesta con eventos de la página: `sv-iphone-actividad` {tipo: "lista" | "falla" | "token", ...} y `sv-iphone-push` {tipo: "permiso" | "token" | "falla", ...}.
/// Lo que se puede (Apple, "Displaying live data with Live Activities"): una actividad se INICIA solo con la app en primer plano; se puede ACTUALIZAR o CERRAR con la app en segundo plano
/// mientras corra (un trabajo en segundo plano, unos 25-30 s) o por notificación push de ActivityKit desde el servidor. Con la app suspendida y sin push, la isla queda con lo último
/// que se le dijo; por eso la actividad lleva una fecha de "vencida" (`staleDate`, 2 minutos) que la web va corriendo mientras el Operante sigue trabajando: si se corta, el sistema la marca como desactualizada.
final class Actividad {
    private weak var controlador: Controlador?
    private var tareaFondo: UIBackgroundTaskIdentifier = .invalid
    private static let vencimiento: TimeInterval = 120

    init(controlador: Controlador) {
        self.controlador = controlador
        // Una actividad que quedó de una corrida anterior (la app se cerró pensando) no tiene a nadie que la cierre: se cierra al arrancar.
        if #available(iOS 16.2, *) {
            Task { for a in Activity<PensandoAtributos>.activities { await a.end(nil, dismissalPolicy: .immediate) } }
        }
        #if DEBUG
        // Solo Debug (simulador): `-SVActividadDemo 1` corre una secuencia de prueba (dos fases y "listo") sin la web, para sacar capturas (capacitor-mi/ios/ui-pruebas). Un build de tienda no la tiene.
        if UserDefaults.standard.string(forKey: "SVActividadDemo") != nil {
            let corta = UserDefaults.standard.string(forKey: "SVActividadDemo") == "2"
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: 3_500_000_000)
                self?.recibir(["accion": "actividad", "estado": "pensando", "nombre": "Mica", "texto": "Mica está pensando", "detalle": "Revisando el stock", "estimado": 14])
                try? await Task.sleep(nanoseconds: corta ? 6_000_000_000 : 7_000_000_000)
                self?.recibir(["accion": "actividad", "estado": "pensando", "nombre": "Mica", "texto": "Mica está pensando", "detalle": "Armando la cotización", "estimado": 14])
                try? await Task.sleep(nanoseconds: corta ? 6_000_000_000 : 8_000_000_000)
                self?.recibir(["accion": "actividad", "estado": "listo", "nombre": "Mica", "texto": "Mica contestó"])
            }
        }
        #endif
    }

    /// Las que andan de verdad: una terminada o descartada sigue figurando en `activities` un rato y no sirve para actualizar (un `update` sobre ella no hace nada y la isla quedaría vacía).
    @available(iOS 16.2, *)
    private static func vivas() -> [Activity<PensandoAtributos>] {
        Activity<PensandoAtributos>.activities.filter { $0.activityState == .active || $0.activityState == .stale }
    }

    /// ¿Se pueden usar Live Activities? (iOS 16.2 o más y la persona no las apagó en Ajustes)
    static var disponible: Bool {
        if #available(iOS 16.2, *) { return ActivityAuthorizationInfo().areActivitiesEnabled }
        return false
    }

    func recibir(_ c: [String: Any]) {
        guard #available(iOS 16.2, *) else { avisar(["tipo": "falla", "motivo": "ios"]); return }
        let estado = (c["estado"] as? String) ?? "fin"
        let nombre = ((c["nombre"] as? String)?.trimmingCharacters(in: .whitespaces)).flatMap { $0.isEmpty ? nil : String($0.prefix(40)) } ?? "Operante"
        let texto = ((c["texto"] as? String)?.trimmingCharacters(in: .whitespaces)).flatMap { $0.isEmpty ? nil : String($0.prefix(80)) } ?? (estado == "listo" ? "\(nombre) contestó" : "\(nombre) está pensando")
        let detalle = ((c["detalle"] as? String)?.trimmingCharacters(in: .whitespaces)).flatMap { $0.isEmpty ? nil : String($0.prefix(60)) }
        let estimado = min(300, max(5, (c["estimado"] as? NSNumber)?.doubleValue ?? 30))
        // En el hilo principal: ActivityKit no lo necesita, pero lo que avisa a la web (avisar -> evaluateJavaScript) si (T-412, 10-dic).
        Task { @MainActor in
            switch estado {
            case "pensando": await pensando(nombre: nombre, texto: texto, detalle: detalle, estimado: estimado)
            case "listo": await cerrar(texto: texto, detalle: detalle, listo: true)
            default: await cerrar(texto: texto, detalle: nil, listo: false)
            }
        }
    }

    @available(iOS 16.2, *)
    private func pensando(nombre: String, texto: String, detalle: String?, estimado: Double) async {
        let ahora = Date()
        let vence = ahora.addingTimeInterval(Self.vencimiento)
        if let a = Self.vivas().first {
            // Ya está andando: se corre su vencimiento. Si cambió lo que hace (`detalle`) empieza una fase nueva (el logo saluda, la barra arranca de cero); si es el mismo aviso de siempre, la barra sigue su curso.
            let antes = a.content.state
            let nueva = detalle != nil && detalle != antes.detalle
            let e = PensandoAtributos.ContentState(estado: "pensando", texto: texto, desde: antes.desde, detalle: detalle ?? antes.detalle,
                                                   fase: nueva ? antes.fase + 1 : antes.fase, faseDesde: nueva || antes.estado == "listo" ? Date() : antes.faseDesde, estimado: nueva ? estimado : antes.estimado)
            await a.update(ActivityContent(state: e, staleDate: vence))
            avisar(["tipo": "lista"])
            return
        }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { avisar(["tipo": "falla", "motivo": "desactivadas"]); return }
        let atributos = PensandoAtributos(nombre: nombre)
        let contenido = ActivityContent(state: PensandoAtributos.ContentState(estado: "pensando", texto: texto, desde: ahora, detalle: detalle, fase: 1, faseDesde: ahora, estimado: estimado), staleDate: vence)
        do {
            // Con push (token para que el servidor la actualice con la app cerrada, cuando exista la clave de APNs); si el aparato o la firma no lo permiten, sin push.
            let a = try Activity.request(attributes: atributos, content: contenido, pushType: .token)
            seguirToken(a)
            avisar(["tipo": "lista"])
        } catch {
            do { _ = try Activity.request(attributes: atributos, content: contenido, pushType: nil); avisar(["tipo": "lista", "push": false]) }
            catch { avisar(["tipo": "falla", "motivo": "\(error.localizedDescription)"]) }
        }
    }

    @available(iOS 16.2, *)
    private func seguirToken(_ a: Activity<PensandoAtributos>) {
        Task {
            for await t in a.pushTokenUpdates { avisar(["tipo": "token", "token": t.map { String(format: "%02x", $0) }.joined()]) }
        }
    }

    /// "listo": la isla muestra el tilde con "OK" unos 4 segundos (0.3.9, breve) y después la actividad se cierra (queda unos segundos en la pantalla de bloqueo); "fin": se cierra ya.
    /// Una actividad TERMINADA desaparece de la isla al instante (Apple: solo queda en la pantalla de bloqueo), así que para que la tilde se vea en la isla primero se la ACTUALIZA y recién después se la cierra.
    @available(iOS 16.2, *)
    private func cerrar(texto: String, detalle: String?, listo: Bool) async {
        for a in Self.vivas() {
            if listo {
                let antes = a.content.state
                let e = PensandoAtributos.ContentState(estado: "listo", texto: texto, desde: antes.desde, detalle: detalle, fase: antes.fase, faseDesde: antes.faseDesde, estimado: antes.estimado)
                await a.update(ActivityContent(state: e, staleDate: Date().addingTimeInterval(20)))
                let t = await MainActor.run { UIApplication.shared.beginBackgroundTask(withName: "actividad-listo") }
                try? await Task.sleep(nanoseconds: 4_000_000_000)
                // Si en estos segundos volvió a pensar (otro pedido), no se la cierra.
                if a.content.state.estado == "listo" { await a.end(ActivityContent(state: e, staleDate: nil), dismissalPolicy: .after(Date().addingTimeInterval(8))) }
                if t != .invalid { await MainActor.run { UIApplication.shared.endBackgroundTask(t) } }
            } else {
                await a.end(nil, dismissalPolicy: .immediate)
            }
        }
        finDelTrabajoEnFondo()
    }

    // MARK: segundo plano

    /// Al irse la app al fondo con la actividad andando se le pide a iOS un rato más de ejecución (unos segundos, lo que dé) para que la web alcance a decir "listo" y la isla no quede pensando para siempre.
    func alIrseAlFondo() {
        guard #available(iOS 16.2, *), !Self.vivas().isEmpty, tareaFondo == .invalid else { return }
        tareaFondo = UIApplication.shared.beginBackgroundTask(withName: "actividad-pensando") { [weak self] in self?.finDelTrabajoEnFondo() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 25) { [weak self] in self?.finDelTrabajoEnFondo() }
    }
    private func finDelTrabajoEnFondo() {
        guard tareaFondo != .invalid else { return }
        UIApplication.shared.endBackgroundTask(tareaFondo)
        tareaFondo = .invalid
    }

    func avisar(_ detalle: [String: Any]) { controlador?.avisarEvento("sv-iphone-actividad", detalle) }
}

// MARK: notificaciones push (el permiso y el token del aparato)

/// El delegado de la app: se entera del token de APNs (SwiftUI no lo expone de otra forma) y atiende los avisos (T-325 TIAGO-15, 0.3.7).
/// - Con la app al frente, un aviso se muestra igual (banner y sonido): la web ya decidió, con la presencia, que esa persona no estaba mirando ese chat.
/// - Al tocar un aviso se abre el chat: el servidor manda `empresa` y `sesion` junto al `aps`; acá se guardan (la app puede estar cerrada y la página todavía no cargada) y se le pasan a la web.
final class AppDelegado: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    static let tokenNotificacion = Notification.Name("sv.push.token")
    static let abrirNotificacion = Notification.Name("sv.push.abrir")
    /// Lo último que se tocó y la web todavía no confirmó haber abierto (`{accion: "abrirVisto"}`).
    static var pendienteAbrir: [String: String]?

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        // Tiene que quedar puesto antes de que termine de arrancar para no perder el toque que abre la app.
        UNUserNotificationCenter.current().delegate = self
        return true
    }
    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        NotificationCenter.default.post(name: Self.tokenNotificacion, object: nil, userInfo: ["token": deviceToken.map { String(format: "%02x", $0) }.joined()])
    }
    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        NotificationCenter.default.post(name: Self.tokenNotificacion, object: nil, userInfo: ["falla": error.localizedDescription])
    }
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void) {
        let info = response.notification.request.content.userInfo
        if let empresa = info["empresa"] as? String, let sesion = info["sesion"] as? String {
            let destino = ["empresa": empresa, "sesion": sesion]
            DispatchQueue.main.async {
                Self.pendienteAbrir = destino
                NotificationCenter.default.post(name: Self.abrirNotificacion, object: nil, userInfo: destino)
            }
        }
        completionHandler()
    }
}

extension Controlador {
    /// `{accion: "notificaciones"}`: pide el permiso (alerta, globito y sonido) y, si lo dan, registra el aparato en APNs. El token vuelve a la página para que lo guarde el servidor
    /// La web lo registra en tiago-api (T-325 TIAGO-15). No se pide solo: lo dispara la web cuando corresponda (después del primer mensaje que se le manda al Operante, nunca al abrir) y al abrir si ya estaban prendidos (con el permiso dado no pregunta).
    func pedirNotificaciones() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound]) { [weak self] ok, _ in
            DispatchQueue.main.async {
                self?.avisarEvento("sv-iphone-push", ["tipo": "permiso", "ok": ok])
                if ok { UIApplication.shared.registerForRemoteNotifications() }
            }
        }
    }
    func escucharToken() {
        NotificationCenter.default.addObserver(forName: AppDelegado.tokenNotificacion, object: nil, queue: .main) { [weak self] n in
            if let t = n.userInfo?["token"] as? String { self?.avisarEvento("sv-iphone-push", ["tipo": "token", "token": t]) }
            else { self?.avisarEvento("sv-iphone-push", ["tipo": "falla", "motivo": (n.userInfo?["falla"] as? String) ?? ""]) }
        }
        // Un aviso tocado con la app ya abierta: se le dice a la web ahora (si la página no está lista, queda pendiente y se entrega al cargar).
        NotificationCenter.default.addObserver(forName: AppDelegado.abrirNotificacion, object: nil, queue: .main) { [weak self] _ in self?.entregarAvisoTocado() }
    }

    /// Le deja a la web el aviso que se tocó: `window.svIphone.abrir = {empresa, sesion}` (lo lee al arrancar, si la app estaba cerrada) y el evento `sv-iphone-push` {tipo: "abrir", empresa, sesion} (si ya estaba abierta).
    /// Sigue pendiente hasta que la web diga `{accion: "abrirVisto"}`, así una recarga no lo pierde ni lo repite para siempre.
    func entregarAvisoTocado() {
        guard let d = AppDelegado.pendienteAbrir, let datos = try? JSONSerialization.data(withJSONObject: d), let s = String(data: datos, encoding: .utf8) else { return }
        web.evaluateJavaScript("if (window.svIphone) { window.svIphone.abrir = \(s); } window.dispatchEvent(new CustomEvent('sv-iphone-push',{detail:Object.assign({tipo:'abrir'},\(s))}))")
    }
}
