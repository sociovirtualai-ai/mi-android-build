import SwiftUI
import UIKit
import WebKit
import LocalAuthentication
import UserNotifications
import AuthenticationServices
import Capacitor
import ObjectiveC

final class Controlador: NSObject, ObservableObject {
    /// Si la página de ahora es oscura (según su `<meta name="theme-color">`): decide si la barra de estado va con texto claro (oscura) u oscuro (clara).
    /// La pantalla de entrada de mi. es blanca y la app es negra: con la barra siempre clara el reloj no se vería sobre el blanco.
    @Published var oscuro = Controlador.estiloDelSistema() == .dark

    /// Claro u oscuro del teléfono (Ajustes > Pantalla), sin lo que la app le pide a SwiftUI.
    static func estiloDelSistema() -> UIUserInterfaceStyle {
        let s = UIScreen.main.traitCollection.userInterfaceStyle
        return s == .unspecified ? .light : s
    }
    private var vigia: Timer?
    /// De dónde carga la app. Orden: `-SVOrigen <url>` al abrirla (solo en Debug, para probar otra dirección) y, si no, el `server.url` de `capacitor.config.json`
    /// (el de `capacitor-mi/capacitor.config.js`, el mismo que usa Android; viaja adentro de la app como recurso). Solo https, o http a localhost / una IP (pruebas).
    static let origen: URL = {
        // `-SVOrigen <url>` (queda en UserDefaults) solo se respeta en Debug: un build de tienda no tiene ninguna forma de apuntarse a otra dirección (App Review 2.5.19).
        #if DEBUG
        let anulado = UserDefaults.standard.string(forKey: "SVOrigen")
        #else
        let anulado: String? = nil
        #endif
        let candidatos = [anulado, origenDelArchivo()]
        for c in candidatos.compactMap({ $0 }) {
            guard let u = URL(string: c.trimmingCharacters(in: .whitespacesAndNewlines)), let host = u.host, !host.isEmpty else { continue }
            if u.scheme == "https" || (u.scheme == "http" && (host == "localhost" || host.allSatisfy { $0.isNumber || $0 == "." })) { return u }
        }
        return URL(string: "https://mi.sociovirtual.ai/acceso/canal-prueba")!
    }()

    /// El `server.url` de `capacitor.config.json` (lo copia `cap sync` adentro de la app), o nil si no está.
    private static func origenDelArchivo() -> String? {
        guard let ruta = Bundle.main.url(forResource: "capacitor.config", withExtension: "json"), let datos = try? Data(contentsOf: ruta),
              let json = try? JSONSerialization.jsonObject(with: datos) as? [String: Any], let servidor = json["server"] as? [String: Any] else { return nil }
        return servidor["url"] as? String
    }
    /// El fondo de Calibre del tema (--fondo de la web: #0e0f11 en oscuro, blanco en claro): detrás de la web mientras carga, sin franjas de otro color.
    static let fondo = UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 0.055, green: 0.059, blue: 0.067, alpha: 1) : .white }

    /// El controlador de Capacitor que crea el WKWebView y lo carga con `server.url`. La raíz (BarraNativa.swift) lo mete como hijo.
    let puente = SVBridgeViewController()
    /// El WKWebView de Capacitor. Pedirlo carga la vista del puente: antes de eso corre `capacitorDidLoad` y se llama a `configurar`.
    var web: WKWebView { puente.loadViewIfNeeded(); return puente.webView! }
    /// La raíz con la barra de pestañas nativa de iOS 26 (BarraNativa.swift): le llega lo que la web pide de la barra.
    weak var raiz: RaizControlador?
    private var fallo = false
    private var nueva: String?
    private var ultimaBusqueda = Date.distantPast
    private var destinoDescarga: URL?
    fileprivate var faceIDEnCurso = false
    /// La hoja segura de Google (0.3.8) mientras está abierta: una sola a la vez.
    fileprivate var hojaGoogle: ASWebAuthenticationSession?
    /// La Live Activity "<Operante> está pensando" (Actividad.swift).
    private(set) var actividad: Actividad!
    private let ajustes = UserDefaults.standard
    /// El indicador de carga que se ve encima de la web mientras baja y arranca (antes, el primer arranque en frío quedaba en blanco hasta 14 s sin ninguna señal: guía 2.1 de Apple).
    fileprivate let carga = CargaLogo()   // 0.3.9: el isotipo grande latiendo en secuencia, sin texto (antes un indicador de rueda)
    private var turnoPintura = 0
    /// Una ruta de la web a la que abrir apenas cargue (el link universal de los stickers, Stickers.swift).
    var rutaPendiente: String?

    override init() {
        super.init()
        puente.controlador = self
        actividad = Actividad(controlador: self)
        escucharToken()
        // Al cerrarse el teclado WKWebView a veces deja la página corrida: se la vuelve al origen (la web hace lo mismo con --alto-visible).
        NotificationCenter.default.addObserver(forName: UIResponder.keyboardDidHideNotification, object: nil, queue: .main) { [weak self] _ in
            self?.web.scrollView.setContentOffset(.zero, animated: false)
        }
        // Cada vez que la app vuelve al frente (Face ID, centro de control, un cartel del sistema, el segundo plano) WKWebView puede quedarse con el area segura de arriba en cero:
        // el titulo y el logo quedaban debajo de la barra de estado. Se la recalcula al volver. T-412, 10-dic.
        NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            self?.refrescarAreaSegura()
        }
    }

    /// Lo que antes hacía `init` con la web propia, ahora sobre la de Capacitor (se llama desde `SVBridgeViewController.capacitorDidLoad`, antes de que cargue la página):
    /// el puente `window.svIphone` (el mismo JS de la cáscara de hoy), el `messageHandler` `svIphone`, los delegados, la pantalla de carga y los ajustes del scroll.
    func configurar(_ web: WKWebView) {
        // Lo único que la web ve de la app: window.svIphone. No se define window.sv (eso es de la app de escritorio y la web lo toma por una compu).
        // `barra: 1` solo con iOS 26 o más: es la señal de que la cáscara sabe poner la barra de pestañas del sistema con el Liquid Glass (BarraNativa.swift).
        var barra = 0
        if #available(iOS 26.0, *) { barra = 1 }
        // `faceid: 1`: la cáscara sabe pedir Face ID del sistema (LocalAuthentication), con caída al código del iPhone (0.3.2). Dentro de un WKWebView las passkeys (WebAuthn) no andan
        // sin Associated Domains (hace falta cuenta Apple Developer paga, T-326): la web usa este puente para el bloqueo y no ofrece passkeys acá.
        let js = """
        window.svIphone = { version: "\(Version.actual)", build: "\(Version.build)", nuevaVersion: null, barra: \(barra), faceid: 1, biometria: "\(Controlador.biometria())", google: 1, actividad: \(Actividad.disponible ? 1 : 0), push: 1, stickers: 1,
          buscarVersion: function () { window.webkit.messageHandlers.svIphone.postMessage({ accion: "buscarVersion" }); } };
        """
        // El controlador de contenido es el de Capacitor (el que ya lleva su puente `bridge` y su JS): se le suma el nuestro.
        let contenido = (puente.bridge as? CapacitorBridge)?.webViewDelegationHandler.contentController ?? web.configuration.userContentController
        contenido.addUserScript(WKUserScript(source: js, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        contenido.add(self, name: "svIphone")
        carga.translatesAutoresizingMaskIntoConstraints = false
        web.addSubview(carga)
        NSLayoutConstraint.activate([carga.leadingAnchor.constraint(equalTo: web.leadingAnchor), carga.trailingAnchor.constraint(equalTo: web.trailingAnchor),
                                     carga.topAnchor.constraint(equalTo: web.topAnchor), carga.bottomAnchor.constraint(equalTo: web.bottomAnchor)])
        carga.iniciar()
        web.navigationDelegate = self
        web.uiDelegate = self
        web.allowsBackForwardNavigationGestures = false          // la app es de una sola página con su propio "atrás": el gesto del borde lo pelearía
        web.scrollView.contentInsetAdjustmentBehavior = .never   // la web respeta muesca y barra inferior con env(safe-area-inset-*)
        web.scrollView.automaticallyAdjustsScrollIndicatorInsets = false
        web.scrollView.bounces = false                           // la página no se estira ni deja ver el fondo; lo que scrollea es cada lista de la web
        web.scrollView.pinchGestureRecognizer?.isEnabled = false // sin zoom, como pide la web
        web.isOpaque = false
        web.backgroundColor = Self.fondo
        web.scrollView.backgroundColor = Self.fondo
        // La web sigue el claro u oscuro del teléfono (T-97, pulido del 21-oct-2026: antes se forzaba oscuro y la app no seguía al sistema). Se lee de la
        // pantalla y no del árbol de SwiftUI: `.preferredColorScheme` (que pinta la barra de estado según la página) pisaría lo del sistema y se encerraría en un bucle.
        web.overrideUserInterfaceStyle = Self.estiloDelSistema()
        #if DEBUG
        if #available(iOS 16.4, *) { web.isInspectable = true }
        #endif
        ocultarBarraDelTeclado(web)
    }

    /// Saca la barrita gris con las flechas y el tilde que WKWebView pone arriba del teclado (su `inputAccessoryView`): ni Claude ni ChatGPT la tienen. Es el mismo recurso del plugin Keyboard de Capacitor
    /// (`hideFormAccessoryBar`): el `WKContentView` pasa a una subclase creada al vuelo que devuelve nil en `inputAccessoryView`. Es idempotente: se llama al configurar y al terminar cada carga.
    func ocultarBarraDelTeclado(_ web: WKWebView) {
        guard let contenido = web.scrollView.subviews.first(where: { String(describing: type(of: $0)).hasPrefix("WKContent") }) else { return }
        let base: AnyClass = type(of: contenido)
        let nombre = "\(NSStringFromClass(base))_SVSinBarra"
        if NSStringFromClass(base).hasSuffix("_SVSinBarra") { return }   // ya es la subclase
        if let ya = NSClassFromString(nombre) { object_setClass(contenido, ya); return }
        guard let nueva = objc_allocateClassPair(base, nombre, 0) else { return }
        let selector = #selector(getter: UIResponder.inputAccessoryView)
        guard let metodo = class_getInstanceMethod(UIResponder.self, selector) else { return }
        let sinBarra: @convention(block) (AnyObject) -> AnyObject? = { _ in nil }
        class_addMethod(nueva, selector, imp_implementationWithBlock(sinBarra), method_getTypeEncoding(metodo))
        objc_registerClassPair(nueva)
        object_setClass(contenido, nueva)
    }

    func arrancar() {
        // La primera carga (server.url) la hace Capacitor en `viewDidLoad` del puente: acá solo arranca el vigía del tema.
        if vigia == nil {
            vigia = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in self?.leerTema() }
        }
    }

    /// Muestra la pantalla de carga (el logo latiendo) o la saca. Al terminar la carga de la página (`pintar`) no se saca ya: se espera a que la web de verdad pinte (ver `mirarPintura`).
    fileprivate func cargando(_ si: Bool, pintar: Bool = false) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if si { self.turnoPintura += 1; self.carga.mostrar() }
            else if pintar { self.turnoPintura += 1; self.mirarPintura(turno: self.turnoPintura, intento: 0) }
            else { self.turnoPintura += 1; self.carga.ocultar() }
        }
    }

    /// La página termina de cargar (`didFinish`) antes de que la web pinte algo útil: primero ve un arranque de tres puntos (el HTML del servidor), después React monta y muestra "Conectando" mientras trae los datos.
    /// La carga nativa se queda hasta que no estén ni los puntos ni "Conectando" (0.3.9), con un tope de 10 s para no taparla nunca si algo queda así. La web también puede avisar `{accion: "pinto"}` y se saca ya.
    private func mirarPintura(turno: Int, intento: Int) {
        guard turno == turnoPintura else { return }
        let js = "(function(){var r=document.getElementById('raiz');if(!r)return 1;if(r.children.length===0||r.querySelector('.arranque'))return 0;return (document.body&&document.body.innerText.indexOf('Conectando')>=0)?0:1})()"
        web.evaluateJavaScript(js) { [weak self] r, _ in
            guard let self, turno == self.turnoPintura else { return }
            if (r as? Int) == 1 || intento >= 66 { self.carga.ocultar(); return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in self?.mirarPintura(turno: turno, intento: intento + 1) }
        }
    }

    /// Lee el color de la barra que la web mantiene según su tema (meta theme-color) y deja la barra de estado clara u oscura para que se lea.
    private func leerTema() {
        // Mientras la página no dice nada, la web sigue al teléfono; cuando dice (su theme-color), manda ella (0.3.5): la app arranca siempre en claro aunque el teléfono esté en oscuro
        // y el oscuro es solo lo que se elige en Ajustes. Así la barra de pestañas nativa y la web son del mismo tema.
        if web.url == nil { let sistema = Self.estiloDelSistema(); if web.overrideUserInterfaceStyle != sistema { web.overrideUserInterfaceStyle = sistema } }
        web.evaluateJavaScript("(function(){var m=document.querySelectorAll('meta[name=theme-color]');for(var i=0;i<m.length;i++){var q=m[i].media;if(!q||matchMedia(q).matches)return m[i].content}return ''})()") { [weak self] r, _ in
            guard let self, let c = r as? String, let l = Self.luminancia(hex: c) else { return }
            let osc = l < 150
            if osc != self.oscuro { self.oscuro = osc }
            let estilo: UIUserInterfaceStyle = osc ? .dark : .light
            if self.web.overrideUserInterfaceStyle != estilo { self.web.overrideUserInterfaceStyle = estilo }
            if let r = self.raiz, r.overrideUserInterfaceStyle != estilo { r.overrideUserInterfaceStyle = estilo }
        }
    }

    /// Luminancia (0 a 255) de un color "#rrggbb" o "#rgb"; nil si no es uno de esos.
    static func luminancia(hex: String) -> Double? {
        var h = hex.trimmingCharacters(in: .whitespaces)
        guard h.hasPrefix("#") else { return nil }
        h.removeFirst()
        if h.count == 3 { h = h.map { "\($0)\($0)" }.joined() }
        guard h.count == 6, let n = UInt32(h, radix: 16) else { return nil }
        let r = Double((n >> 16) & 255), g = Double((n >> 8) & 255), b = Double(n & 255)
        return 0.299 * r + 0.587 * g + 0.114 * b
    }

    // MARK: ciclo de vida

    func alVolver() {
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()   // lo que avisaban ya se ve: no queda apilado en el centro de avisos
        if fallo { fallo = false; web.load(URLRequest(url: Self.origen)) }
        if Date().timeIntervalSince(ultimaBusqueda) > 3600 { buscarVersion(aMano: false) }
    }

    /// Una cookie de sesión (sin vencimiento) se pierde cuando iOS cierra la app. Al irse al fondo se le pone un vencimiento de 30 días
    /// (la sesión sigue venciendo cuando lo decida el servidor) para que no pida el código de nuevo cada vez.
    func alIrseAlFondo() {
        actividad.alIrseAlFondo()
        let almacen = web.configuration.websiteDataStore.httpCookieStore
        almacen.getAllCookies { cookies in
            for c in cookies where c.expiresDate == nil && c.domain.hasSuffix("sociovirtual.ai") {
                var p = c.properties ?? [:]
                p.removeValue(forKey: .discard)
                p[.expires] = Date().addingTimeInterval(60 * 60 * 24 * 30)
                if let n = HTTPCookie(properties: p) { almacen.setCookie(n) }
            }
        }
    }

    // MARK: versión nueva

    func buscarVersion(aMano: Bool) {
        ultimaBusqueda = Date()
        Task { @MainActor in
            let ultima = await Version.ultimaPublicada()
            if let v = ultima, Version.esMayor(v, que: Version.actual) {
                nueva = v
                publicarVersion()
                if ajustes.string(forKey: "versionAvisada") != v || aMano {
                    ajustes.set(v, forKey: "versionAvisada")
                    alerta("Hay una versión nueva (\(v))", "Actualizá Mi Socio Virtual para tener la última versión de la parte nativa. La web se actualiza sola.")
                }
            } else {
                nueva = nil
                publicarVersion()
                if aMano { alerta(ultima == nil ? "No se pudo buscar" : "Tenés la última versión", ultima == nil ? "Probá de nuevo con conexión." : "Mi Socio Virtual \(Version.actual)") }
            }
        }
    }

    /// Le deja a la web la versión nueva (si hay) y avisa con el evento `sv-iphone-version`, para que Configuración la muestre.
    private func publicarVersion() {
        let permitido = CharacterSet(charactersIn: "0123456789.abcdefghijklmnopqrstuvwxyz-")
        let v = nueva.flatMap { $0.lowercased().unicodeScalars.allSatisfy(permitido.contains) ? "\"\($0)\"" : nil } ?? "null"
        web.evaluateJavaScript("if (window.svIphone) { window.svIphone.nuevaVersion = \(v); window.dispatchEvent(new CustomEvent('sv-iphone-version', { detail: { actual: window.svIphone.version, nueva: \(v) } })); }")
    }

    // MARK: utilidades

    private func esPropio(_ url: URL) -> Bool {
        (url.scheme == "https" || url.scheme == "http") && url.host?.lowercased() == Self.origen.host?.lowercased()
    }

    private func cima() -> UIViewController? {
        let escena = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first { $0.activationState == .foregroundActive }
        var vc = escena?.windows.first { $0.isKeyWindow }?.rootViewController
        while let p = vc?.presentedViewController { vc = p }
        return vc
    }

    private func alerta(_ titulo: String, _ detalle: String? = nil) {
        let a = UIAlertController(title: titulo, message: detalle, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: Self.t("Entendido", "Got it"), style: .default))
        cima()?.present(a, animated: true)
    }

    private func compartir(_ url: URL) {
        let v = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        if let c = cima() {
            v.popoverPresentationController?.sourceView = c.view
            c.present(v, animated: true)
        }
    }

    /// Texto en el idioma del teléfono: español, o inglés si el teléfono no está en español (el revisor de Apple lo ve en inglés).
    static func t(_ es: String, _ en: String) -> String { (Locale.preferredLanguages.first ?? "es").hasPrefix("es") ? es : en }

    private func mostrarSinConexion() { mostrarAviso(Self.t("Sin conexión", "No connection"), Self.t("No se pudo abrir Mi Socio Virtual.", "Mi Socio Virtual could not be opened.")) }

    /// Pantalla propia (clara, con "Reintentar") para cuando la web no se puede mostrar: sin internet o una respuesta de error sin página.
    private func mostrarAviso(_ titulo: String, _ detalle: String) {
        fallo = true
        cargando(false)
        let html = """
        <!doctype html><html lang="\(Self.t("es", "en"))"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
        <style>:root{color-scheme:light}body{margin:0;min-height:100vh;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:12px;font:17px -apple-system,system-ui,sans-serif;background:#fff;color:#14151a;text-align:center;padding:24px}
        a{font:inherit;color:inherit;border:1px solid currentColor;border-radius:10px;padding:10px 18px;text-decoration:none}p{margin:0;opacity:.7}</style></head>
        <body><h1 style="font-size:22px;margin:0">\(titulo)</h1><p>\(detalle)</p><a href="\(Self.origen.absoluteString)">\(Self.t("Reintentar", "Try again"))</a></body></html>
        """
        web.loadHTMLString(html, baseURL: nil)
    }

    private func esCancelacion(_ e: Error) -> Bool {
        let n = e as NSError
        return (n.domain == NSURLErrorDomain && n.code == NSURLErrorCancelled) || (n.domain == "WebKitErrorDomain" && n.code == 102)
    }
}

// MARK: navegación

extension Controlador: WKNavigationDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor accion: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = accion.request.url else { decisionHandler(.cancel); return }
        if accion.shouldPerformDownload { decisionHandler(.download); return }
        let esquema = url.scheme?.lowercased() ?? ""
        if ["about", "blob", "data"].contains(esquema) || esPropio(url) { decisionHandler(.allow); return }
        // Un iframe de otro origen puede cargar; la página principal de otro origen se abre afuera (como en la app de escritorio).
        if accion.targetFrame?.isMainFrame == false && esquema == "https" { decisionHandler(.allow); return }
        if ["https", "http", "mailto", "tel", "sms"].contains(esquema) { UIApplication.shared.open(url) }
        decisionHandler(.cancel)
    }

    func webView(_ webView: WKWebView, decidePolicyFor respuesta: WKNavigationResponse, decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        let http = respuesta.response as? HTTPURLResponse
        // Una respuesta de error sin página (por ejemplo un 401 vacío, sin Content-Type) no es un archivo para bajar: se avisa con pantalla propia.
        if respuesta.isForMainFrame, let h = http, h.statusCode >= 400, !respuesta.canShowMIMEType {
            decisionHandler(.cancel)
            mostrarAviso(h.statusCode == 401 || h.statusCode == 403 ? Self.t("No se pudo entrar", "Could not sign in") : Self.t("No se pudo abrir", "Could not open"), Self.t("El servidor respondió \(h.statusCode) sin página. Probá de nuevo o avisá al equipo.", "The server answered \(h.statusCode) with no page. Try again or let the team know."))
            return
        }
        let disposicion = http?.value(forHTTPHeaderField: "Content-Disposition")?.lowercased() ?? ""
        decisionHandler(disposicion.hasPrefix("attachment") || !respuesta.canShowMIMEType ? .download : .allow)
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) { download.delegate = self }
    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) { download.delegate = self }

    /// El delegado propio de Capacitor: al navegar se le avisa (reinicia el estado de su puente y el `isOpaque` de la primera carga); lo demás de la navegación es de la cáscara.
    private var capacitor: WebViewDelegationHandler? { (puente.bridge as? CapacitorBridge)?.webViewDelegationHandler }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        capacitor?.webView(webView, didStartProvisionalNavigation: navigation)
        // Una pantalla propia de aviso (about:blank) no lleva indicador; cualquier carga de la web, sí.
        if webView.url?.scheme != "about" { cargando(true) }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        capacitor?.webView(webView, didFinish: navigation)
        cargando(false, pintar: webView.url?.scheme != "about")
        if webView.url?.scheme != "about" { fallo = false }
        ocultarBarraDelTeclado(webView)
        publicarVersion()
        entregarRutaPendiente()   // la app se abrió con el link de los stickers: la página ya cargó, que abra esa pantalla
        if AppDelegado.pendienteAbrir != nil { entregarAvisoTocado() }   // la app se abrió tocando un aviso: la página ya cargó, que abra ese chat
        #if DEBUG
        depurar()
        #endif
    }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        capacitor?.webView(webView, didFailProvisionalNavigation: navigation, withError: error)
        cargando(false)
        if !esCancelacion(error) { mostrarSinConexion() }
    }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        capacitor?.webView(webView, didFail: navigation, withError: error)
        cargando(false)
        if !esCancelacion(error) { mostrarSinConexion() }
    }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { cargando(true); web.load(URLRequest(url: Self.origen)) }
}

// MARK: ventanas, permisos y diálogos de la página

extension Controlador: WKUIDelegate {
    /// target=_blank y window.open: lo propio se abre en la misma pantalla, lo de afuera en el navegador.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for accion: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        guard let url = accion.request.url else { return nil }
        if esPropio(url) { webView.load(accion.request) }
        else if ["https", "http", "mailto", "tel"].contains(url.scheme?.lowercased() ?? "") { UIApplication.shared.open(url) }
        return nil
    }

    /// Micrófono solo para la página propia. La cámara por la API de captura no se da (adjuntar una foto va por el selector de archivos).
    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin, initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType, decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        let propio = origin.protocol == "https" && origin.host.lowercased() == Self.origen.host?.lowercased()
        decisionHandler(propio && type == .microphone ? .grant : .deny)
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        let a = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler() })
        guard let c = cima() else { completionHandler(); return }
        c.present(a, animated: true)
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        let a = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: Self.t("Cancelar", "Cancel"), style: .cancel) { _ in completionHandler(false) })
        a.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler(true) })
        guard let c = cima() else { completionHandler(false); return }
        c.present(a, animated: true)
    }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (String?) -> Void) {
        let a = UIAlertController(title: nil, message: prompt, preferredStyle: .alert)
        a.addTextField { $0.text = defaultText }
        a.addAction(UIAlertAction(title: Self.t("Cancelar", "Cancel"), style: .cancel) { _ in completionHandler(nil) })
        a.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler(a.textFields?.first?.text) })
        guard let c = cima() else { completionHandler(nil); return }
        c.present(a, animated: true)
    }
}

// MARK: lo que le pide la página a la app

extension Controlador: WKScriptMessageHandler {
    func userContentController(_ controlador: WKUserContentController, didReceive mensaje: WKScriptMessage) {
        guard mensaje.frameInfo.isMainFrame, mensaje.frameInfo.securityOrigin.host.lowercased() == Self.origen.host?.lowercased(),
              let cuerpo = mensaje.body as? [String: Any] else { return }
        switch cuerpo["accion"] as? String {
        case "buscarVersion": buscarVersion(aMano: true)
        case "barra": raiz?.recibir(cuerpo)
        case "pinto": cargando(false)
        case "actividad": actividad.recibir(cuerpo)
        case "notificaciones": pedirNotificaciones()
        case "abrirVisto": AppDelegado.pendienteAbrir = nil
        case "faceid": pedirFaceID(motivo: cuerpo["motivo"] as? String, id: cuerpo["id"] as? String)
        case "google": abrirGoogle(cuerpo["url"] as? String)
        case "stickers": agregarStickers(pack: cuerpo["pack"] as? String, id: cuerpo["id"] as? String)
        default: break
        }
    }
}

// MARK: Face ID (el puente `faceid`)

extension Controlador {
    /// Qué biometría tiene ESTE iPhone, para que la entrada diga "Face ID" o "huella" y no adivine por el modelo (0.3.6): `faceID`, `touchID`, `opticID` o `none`.
    /// `biometryType` se completa al llamar a `canEvaluatePolicy`, también si todavía no hay nada registrado; `none` es un aparato sin biometría.
    static func biometria() -> String {
        let contexto = LAContext()
        var error: NSError?
        _ = contexto.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error)
        switch contexto.biometryType {
        case .faceID: return "faceID"
        case .touchID: return "touchID"
        default:
            if #available(iOS 17.0, *), contexto.biometryType == .opticID { return "opticID" }
            return "none"
        }
    }

    /// La web manda `{accion: "faceid", motivo, id}`; se pide Face ID (o el código del iPhone si no hay Face ID o falla, `.deviceOwnerAuthentication`) y se contesta con el evento `sv-iphone-faceid`:
    /// `{ resultado: "ok" | "cancelado" | "no-disponible", id }`. "no-disponible" es un iPhone sin código ni Face ID configurado: la web no puede bloquear con eso y deja entrar.
    func pedirFaceID(motivo: String?, id: String?) {
        guard !faceIDEnCurso else { return }
        faceIDEnCurso = true
        let contexto = LAContext()
        var error: NSError?
        guard contexto.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            faceIDEnCurso = false
            avisarFaceID("no-disponible", id: id)
            return
        }
        let razon = (motivo?.isEmpty == false ? motivo : nil).map { String($0.prefix(120)) } ?? "Entrar a Mi Socio Virtual"
        contexto.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: razon) { [weak self] ok, error in
            DispatchQueue.main.async {
                guard let self else { return }
                self.faceIDEnCurso = false
                // La hoja de Face ID deja la app inactiva un momento y WKWebView se queda con el area segura de ese momento (arriba en cero):
                // al cerrarse, sobre todo si fallo o se cancelo, el encabezado quedaba pegado a la barra de estado hasta cambiar de pantalla. T-412, 10-dic.
                self.refrescarAreaSegura()
                if ok { self.avisarFaceID("ok", id: id); return }
                switch (error as? LAError)?.code {
                case .userCancel?, .systemCancel?, .appCancel?, .userFallback?, .authenticationFailed?: self.avisarFaceID("cancelado", id: id)
                default: self.avisarFaceID("no-disponible", id: id)
                }
            }
        }
    }

    /// Obliga a WKWebView a volver a calcular el area segura (env(safe-area-inset-*) de la web) con la de ahora: un cambio de tamano de medio punto y vuelta,
    /// en el hilo principal, ahora y una vez mas cuando la app ya volvio a estar activa (la hoja de Face ID tarda en irse del todo).
    func refrescarAreaSegura() {
        let aplicar = { [weak self] in
            guard let self else { return }
            let w = self.web
            let f = w.frame
            UIView.performWithoutAnimation {
                w.frame = CGRect(x: f.origin.x, y: f.origin.y, width: f.width, height: f.height - 0.5)
                w.layoutIfNeeded()
                w.frame = f
                w.setNeedsLayout()
                w.layoutIfNeeded()
            }
        }
        aplicar()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { aplicar() }
    }

    private func avisarFaceID(_ resultado: String, id: String?) {
        var d: [String: Any] = ["resultado": resultado]
        if let id { d["id"] = id }
        guard let datos = try? JSONSerialization.data(withJSONObject: d), let s = String(data: datos, encoding: .utf8) else { return }
        web.evaluateJavaScript("window.dispatchEvent(new CustomEvent('sv-iphone-faceid',{detail:\(s)}))")
    }
}

// MARK: Google en la hoja segura del sistema (0.3.8, T-325 TIAGO-16)

/// Google no deja iniciar sesión dentro de un WKWebView (`disallowed_useragent`) y mandarlo a Safari o Chrome rompe la vuelta (otro frasco de cookies). La hoja segura del sistema
/// (ASWebAuthenticationSession) comparte las sesiones de Safari, se ve dentro de la app y se cierra sola cuando la vuelta redirige a `misociovirtual://google`.
/// La web pide el flujo al servidor (que guarda el resultado), manda acá `{accion: "google", url}` y escucha `sv-iphone-google` con `{ fin: "completo" | "cancelado" | "error" }`:
/// "completo" es que la vuelta llegó a la app (con `c`, el secreto de un solo uso que la web presenta al servidor para entrar; sin `c`, la web pregunta qué pasó); "cancelado", que la persona cerró la hoja antes de terminar.
extension Controlador: ASWebAuthenticationPresentationContextProviding {
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        let escena = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first { $0.activationState == .foregroundActive }
        return escena?.windows.first { $0.isKeyWindow } ?? ASPresentationAnchor()
    }

    func abrirGoogle(_ texto: String?) {
        // Solo la pantalla de Google: la web propia no puede abrir cualquier dirección en la hoja.
        guard hojaGoogle == nil, let texto, let url = URL(string: texto), url.scheme == "https", url.host?.lowercased() == "accounts.google.com" else {
            avisarEvento("sv-iphone-google", ["fin": "error"])
            return
        }
        let sesion = ASWebAuthenticationSession(url: url, callbackURLScheme: "misociovirtual") { [weak self] vuelta, _ in
            DispatchQueue.main.async {
                self?.hojaGoogle = nil
                var detalle: [String: Any] = ["fin": vuelta != nil ? "completo" : "cancelado"]
                // El servidor termina la vuelta con misociovirtual://google?estado=confirmar&c=<secreto de un solo uso>: ese secreto solo llega al aparato donde se hizo Google.
                if let vuelta, let c = URLComponents(url: vuelta, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "c" })?.value, c.count <= 64 { detalle["c"] = c }
                self?.avisarEvento("sv-iphone-google", detalle)
            }
        }
        sesion.presentationContextProvider = self
        sesion.prefersEphemeralWebBrowserSession = false   // comparte las cuentas de Google ya abiertas en Safari
        hojaGoogle = sesion
        if !sesion.start() {
            hojaGoogle = nil
            avisarEvento("sv-iphone-google", ["fin": "error"])
        }
    }
}

// MARK: descargas (el archivo baja y se ofrece guardarlo o compartirlo)

extension Controlador: WKDownloadDelegate {
    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String, completionHandler: @escaping (URL?) -> Void) {
        let nombre = (suggestedFilename as NSString).lastPathComponent.replacingOccurrences(of: "/", with: "_")
        let carpeta = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: carpeta, withIntermediateDirectories: true)
        let destino = carpeta.appendingPathComponent(nombre.isEmpty ? "archivo" : nombre)
        destinoDescarga = destino
        completionHandler(destino)
    }
    func downloadDidFinish(_ download: WKDownload) {
        if let u = destinoDescarga { compartir(u) }
    }
    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        alerta(Self.t("No se pudo bajar el archivo", "The file could not be downloaded"))
    }
}

extension Controlador {
    /// Un evento de la cáscara a la página: `window.dispatchEvent(new CustomEvent(nombre, {detail}))`.
    func avisarEvento(_ nombre: String, _ detalle: [String: Any]) {
        guard let d = try? JSONSerialization.data(withJSONObject: detalle), let s = String(data: d, encoding: .utf8) else { return }
        let js = "window.dispatchEvent(new CustomEvent('\(nombre)',{detail:\(s)}))"
        // WKWebView se usa SOLO desde el hilo principal. La Live Activity (Actividad.swift) avisa desde un Task, que en esta app (Capacitor, 0.4.4)
        // corre en otro hilo. Hipotesis de T-412 (10-dic, sin el log del iPhone): eso es lo que cierra la app al mandar en Trabajo o Control, que prenden "esta pensando".
        if Thread.isMainThread { web.evaluateJavaScript(js) } else { DispatchQueue.main.async { [weak self] in self?.web.evaluateJavaScript(js) } }
    }
}
