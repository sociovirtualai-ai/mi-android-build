import SwiftUI
import UIKit
import WebKit

/// La raíz de la app (carril vidrio, T-97, 22-oct-2026; Lorenzo: "que cuando instalamos la aplicación de forma nativa en iPhone aparezca literalmente el Glass").
/// Es una barra de pestañas de verdad (UITabBarController): en iOS 26 la dibuja el sistema con el Liquid Glass real, no una imitación. Las pantallas siguen siendo las de la web:
/// el WKWebView ocupa toda la pantalla DEBAJO de la barra (el contenido pasa por detrás del vidrio, que lo refracta) y las pestañas son vacías, solo sirven para mostrar la barra.
///
/// Cómo habla con la web (toda la comunicación está en barra-nativa.ts de la web; acá solo está la otra mitad):
/// - La web manda `{accion: "barra", v: 1, visible, items: [{id, simbolo, etiqueta, n}], activa, tinte}` cada vez que algo cambia. La cáscara arma las pestañas (solo íconos, SF Symbols; el
///   operante, al centro, es el isotipo de Socio Virtual sin fondo: negro en claro y blanco en oscuro), pone los globitos, elige la activa y muestra u oculta la barra (con el chat del operante o con el teclado, se esconde).
/// - Contesta con el evento `sv-iphone-barra` de la página: `lista` (con cuánto alto de abajo ocupa la barra, para que la web deje ese lugar), `ocupa` (si cambia, por ejemplo al girar),
///   `toque` (qué pestaña tocó la persona: la web navega) o `falla`.
/// - Solo con iOS 26 o más (`window.svIphone.barra = 1`): antes la barra del sistema no tiene vidrio y la web ya trae su imitación.
final class RaizControlador: UITabBarController, UITabBarControllerDelegate {
    private let controlador: Controlador
    private var ids: [String] = []
    private var firma = ""
    private var quiereVisible = false
    private var tecladoVisible = false
    private var ultimoOcupa: CGFloat = -1
    private var avisarLista = false

    init(controlador: Controlador) {
        self.controlador = controlador
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) no se usa") }

    override func viewDidLoad() {
        super.viewDidLoad()
        delegate = self
        view.backgroundColor = Controlador.fondo
        // El WKWebView a pantalla completa, por debajo de la barra: el contenido pasa por detrás del vidrio.
        // Con Capacitor el WKWebView es la vista del `CAPBridgeViewController` (SVBridgeViewController): se lo suma como hijo de la raíz y su vista se pone debajo de la barra.
        addChild(controlador.puente)
        let web = controlador.web
        controlador.puente.didMove(toParent: self)
        web.frame = view.bounds
        web.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        ponerWebDebajoDeLaBarra()
        tabBar.isHidden = true
        tabBar.alpha = 0
        controlador.raiz = self
        let c = NotificationCenter.default
        c.addObserver(self, selector: #selector(tecladoSube), name: UIResponder.keyboardWillShowNotification, object: nil)
        c.addObserver(self, selector: #selector(tecladoBaja), name: UIResponder.keyboardWillHideNotification, object: nil)
        controlador.arrancar()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        ponerWebDebajoDeLaBarra()   // el sistema puede reordenar sus vistas
        medirYAvisar()
        aplicarLogo()               // el sistema también puede rehacer la imagen del ítem y perder la animación
    }
    private var web: WKWebView { controlador.web }

    /// En iOS 26 la barra no es hija directa de la vista de la raíz: el sistema la mete en un envoltorio (`_UITabBarContainerWrapperView`). La web va debajo de ESE envoltorio:
    /// si va encima, la barra existe (la ve la accesibilidad) pero la web la tapa y los toques no le llegan.
    private func ponerWebDebajoDeLaBarra() {
        var arriba: UIView = tabBar
        while let padre = arriba.superview, padre !== view { arriba = padre }
        guard arriba.superview === view else { view.addSubview(web); return }
        if web.superview !== view { view.insertSubview(web, belowSubview: arriba); return }
        if let i = view.subviews.firstIndex(of: web), let t = view.subviews.firstIndex(of: arriba), i > t { view.insertSubview(web, belowSubview: arriba) }
    }

    private var conRotulos = false
    /// El ícono elegido va con el símbolo relleno (`lleno`), con o sin rótulos (0.3.4: la barra de solo íconos, Tiago 24-nov 15:40).
    private var conRelleno = false

    @objc private func tecladoSube() { tecladoVisible = true; actualizarVisibilidad() }
    @objc private func tecladoBaja() { tecladoVisible = false; actualizarVisibilidad() }

    // MARK: lo que pide la web

    func recibir(_ cuerpo: [String: Any]) {
        guard #available(iOS 26.0, *) else { avisarWeb(["tipo": "falla"]); return }
        quiereVisible = (cuerpo["visible"] as? Bool) ?? false
        let sistema = (cuerpo["tinte"] as? String) == "sistema"
        // El lugar elegido va en el acento que manda la web (azul sobrio) y los demás en gris, como la barra de WhatsApp; sin acento, como antes.
        let acento = (cuerpo["acento"] as? String).flatMap { UIColor(hexa: $0) }
        conRotulos = (cuerpo["rotulos"] as? Bool) ?? false
        conRelleno = (cuerpo["relleno"] as? Bool) ?? conRotulos   // una web vieja que pedía rótulos los traía con relleno
        tabBar.tintColor = sistema ? nil : (acento ?? .label)
        tabBar.unselectedItemTintColor = sistema ? nil : .secondaryLabel
        if let items = cuerpo["items"] as? [[String: Any]], !items.isEmpty {
            if !armar(items) { avisarWeb(["tipo": "falla"]); return }
        }
        if let activa = cuerpo["activa"] as? String, let i = ids.firstIndex(of: activa), selectedIndex != i { selectedIndex = i }
        let nuevoLogo = estadoDelLogo(cuerpo)
        if nuevoLogo != logo { logo = nuevoLogo; inicioLogo = Date(); if nuevoLogo == .reposo { pararReloj(restaurar: true) } else if reloj != nil { pararReloj(restaurar: false) } }
        aplicarLogo()
        if quiereVisible && !ids.isEmpty { avisarLista = true }
        actualizarVisibilidad()
    }

    /// Arma las pestañas si cambiaron (o solo actualiza los globitos). Devuelve false si no pudo.
    private func armar(_ items: [[String: Any]]) -> Bool {
        let nuevos = items.compactMap { it -> (id: String, simbolo: String, etiqueta: String, n: Int, lleno: String?)? in
            guard let id = it["id"] as? String, !id.isEmpty else { return nil }
            return (id, (it["simbolo"] as? String) ?? "circle", (it["etiqueta"] as? String) ?? id, (it["n"] as? Int) ?? 0, it["lleno"] as? String)
        }
        guard nuevos.count == items.count, nuevos.count >= 2, nuevos.count <= 5 else { return false }
        let nuevaFirma = nuevos.map { "\($0.id)|\($0.simbolo)|\($0.etiqueta)|\($0.lleno ?? "")|\(conRotulos)|\(conRelleno)" }.joined(separator: ";")
        if nuevaFirma != firma {
            let seleccion = selectedIndex
            let vcs = nuevos.map { it -> UIViewController in
                let vc = UIViewController()
                vc.view.backgroundColor = .clear
                vc.view.isUserInteractionEnabled = false
                // Solo íconos si la web no pide rótulos (decisión de Lorenzo para Mi Socio Virtual de los clientes); con `rotulos: true` (la app de Tiago) lleva su nombre abajo y, el elegido, el símbolo con relleno.
                let imagen: UIImage?
                // "disco" es el nombre que la web ya manda para el operante; la imagen es el isotipo sin disco (0.3.2)
                if it.simbolo == "disco" { imagen = UIImage(named: "OperanteIsotipo")?.withRenderingMode(.alwaysOriginal) }
                else { imagen = UIImage(systemName: it.simbolo) ?? UIImage(systemName: "circle") }
                imagen?.accessibilityLabel = it.etiqueta   // VoiceOver (y las pruebas) leen el nombre de la imagen: si no, dicen "inbox" o nada
                let lleno: UIImage? = conRelleno ? it.lleno.flatMap { UIImage(systemName: $0) } : nil
                let item = UITabBarItem(title: conRotulos ? it.etiqueta : nil, image: imagen, selectedImage: lleno)
                item.accessibilityLabel = it.etiqueta
                // Sin título los íconos van centrados en la barra (sin hueco abajo para el texto).
                if !conRotulos { item.imageInsets = .zero; item.titlePositionAdjustment = .zero }
                vc.tabBarItem = item
                return vc
            }
            ids = nuevos.map { $0.id }
            firma = nuevaFirma
            setViewControllers(vcs, animated: false)
            imagenReposo = nil; pararReloj(restaurar: false)   // las pestañas nuevas traen su imagen de reposo
            if seleccion < vcs.count { selectedIndex = seleccion }
        }
        for (i, it) in nuevos.enumerated() {
            guard let item = viewControllers?[i].tabBarItem else { continue }
            // El Operante no lleva el globito numérico del sistema: "te escribieron" es el puntito azul que se dibuja aparte, arriba a la derecha, en el propio logo (CuadrosIsotipo).
            let texto: String? = (it.id != "operante" && it.n > 0) ? (it.n > 99 ? "99+" : String(it.n)) : nil
            if item.badgeValue != texto { item.badgeValue = texto }
        }
        return true
    }

    /// La barra se ve si la web la pide, hay pestañas y no está el teclado (como en cualquier app de iPhone, el teclado la tapa).
    private func actualizarVisibilidad() {
        let ver = quiereVisible && !ids.isEmpty && !tecladoVisible
        if ver {
            if tabBar.isHidden { tabBar.alpha = 0; tabBar.isHidden = false }
            UIView.animate(withDuration: 0.22) { self.tabBar.alpha = 1 }
            view.setNeedsLayout()
            view.layoutIfNeeded()
            medirYAvisar()
        } else {
            UIView.animate(withDuration: 0.18, animations: { self.tabBar.alpha = 0 }) { _ in
                if !(self.quiereVisible && !self.ids.isEmpty && !self.tecladoVisible) { self.tabBar.isHidden = true }
            }
        }
    }

    // MARK: el logo (la mascota es el isotipo)

    /// Los tres estados de la barra (Tiago, 25-nov 09:57): reposo (quieto), latido (abrir la app y "está trabajando": la MISMA animación, en secuencia) y mensaje ("te escribieron": saluda UNA vez y queda el logo fijo con el puntito azul aparte, arriba a la derecha).
    /// El sistema dibuja la barra de iOS 26 por su cuenta y animar sus vistas por dentro no se ve (probado en el simulador en la 0.3.4), así que se le va cambiando la imagen del ítem por cuadros dibujados (CuadrosIsotipo.swift, la geometría del kit aprobado). Con "reducir movimiento" no hay animación: el latido no late y el saludo se salta al logo fijo con el puntito.
    private enum Logo { case reposo, latido, mensaje }
    private var logo: Logo = .reposo
    private var inicioLogo = Date()
    private static let fotogramasPorSegundo = 15.0
    private var reloj: Timer?
    private var imagenReposo: UIImage?
    private var anchoImagen: CGFloat = 0
    private var colorImagen: UIColor { traitCollection.userInterfaceStyle == .dark ? .white : .black }
    private var fondoImagen: UIColor { traitCollection.userInterfaceStyle == .dark ? UIColor(white: 0.11, alpha: 1) : .white }

    private func itemDelLogo() -> UITabBarItem? {
        guard let i = ids.firstIndex(of: "operante"), let items = viewControllers, i < items.count else { return nil }
        return items[i].tabBarItem
    }

    /// El estado que pide la web: pensando = latido; con respuestas sin ver (y no pensando) = mensaje; si no, reposo.
    private func estadoDelLogo(_ cuerpo: [String: Any]) -> Logo {
        let items = (cuerpo["items"] as? [[String: Any]]) ?? []
        let op = items.first(where: { ($0["id"] as? String) == "operante" })
        if (op?["latiendo"] as? Bool) == true { return .latido }
        // "te escribieron": el campo nuevo `punto: true` (0.3.9) o, de una web anterior, un `n` mayor que cero; el número no se muestra nunca en el logo, es un puntito azul aparte.
        if (op?["punto"] as? Bool) == true || ((op?["n"] as? Int) ?? 0) > 0 { return .mensaje }
        return .reposo
    }

    /// Si el teléfono pasa de claro a oscuro con el logo ya quieto (te escribieron), se redibuja el cuadro final con el color que corresponde.
    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if logo == .mensaje, traitCollection.userInterfaceStyle != previousTraitCollection?.userInterfaceStyle { aplicarLogo() }
    }

    private func aplicarLogo() {
        guard let item = itemDelLogo(), !tabBar.isHidden else { pararReloj(restaurar: false); return }
        // el isotipo ocupa 100 de los 120 del lienzo: con el ancho x 1,2 mide lo mismo que la imagen quieta de reposo
        if imagenReposo == nil { imagenReposo = item.image; anchoImagen = max(24, (item.image?.size.width ?? 28)) * 1.2 }
        switch logo {
        case .reposo:
            pararReloj(restaurar: true)
        case .latido:
            if UIAccessibility.isReduceMotionEnabled { pararReloj(restaurar: true); return }
            arrancarReloj()
        case .mensaje:
            if UIAccessibility.isReduceMotionEnabled { pararReloj(restaurar: false); ponerCuadro(estado: "mensaje", t: CuadrosIsotipo.duracionSaludo + 1, item: item); return }
            arrancarReloj()
        }
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "SVDiagnostico") {
            let d: [String: Any] = ["logo": "\(logo)", "reloj": reloj != nil, "tabBarOculta": tabBar.isHidden]
            if let datos = try? JSONSerialization.data(withJSONObject: d, options: [.sortedKeys]) { try? datos.write(to: FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("diagnostico-logo.json")) }
        }
        #endif
    }

    private func arrancarReloj() {
        if reloj == nil {
            reloj = Timer.scheduledTimer(withTimeInterval: 1.0 / Self.fotogramasPorSegundo, repeats: true) { [weak self] _ in self?.avanzarLogo() }
        }
    }

    /// Para el reloj; con `restaurar`, vuelve a la imagen quieta de siempre en el ítem del Operante.
    private func pararReloj(restaurar: Bool) {
        reloj?.invalidate(); reloj = nil
        if restaurar, let r = imagenReposo, let item = itemDelLogo() { item.image = r }
        if restaurar { imagenReposo = nil }
    }

    private func ponerCuadro(estado: String, t: Double, item: UITabBarItem) {
        let punto = estado == "mensaje" ? CuadrosIsotipo.punto(en: t) : 0
        let img = CuadrosIsotipo.cuadro(estado: estado, t: t, punto: punto, ancho: anchoImagen, color: colorImagen, fondo: fondoImagen, escala: traitCollection.displayScale)
        img.accessibilityLabel = item.accessibilityLabel
        item.image = img
    }

    private func avanzarLogo() {
        guard let item = itemDelLogo() else { aplicarLogo(); return }
        let t = Date().timeIntervalSince(inicioLogo)
        switch logo {
        case .latido: ponerCuadro(estado: "latido", t: t.truncatingRemainder(dividingBy: 1.6), item: item)
        case .mensaje:
            ponerCuadro(estado: "mensaje", t: min(t, CuadrosIsotipo.duracionSaludo + 1), item: item)
            if t >= CuadrosIsotipo.duracionSaludo + 1 { pararReloj(restaurar: false) }   // el logo queda fijo con el puntito (se queda puesta la última imagen)
        case .reposo: pararReloj(restaurar: true)
        }
    }

    // MARK: lo que contesta la cáscara

    /// Cuánto del alto de abajo ocupa la barra (desde el borde de la pantalla hasta el borde de arriba del vidrio), en los puntos de la web.
    private func ocupa() -> CGFloat {
        let f = tabBar.convert(tabBar.bounds, to: view)
        return max(0, (view.bounds.height - f.minY).rounded())
    }

    private func medirYAvisar() {
        guard !tabBar.isHidden, !ids.isEmpty else { return }
        let o = ocupa()
        guard o > 0 else { return }
        if avisarLista || abs(o - ultimoOcupa) > 0.5 {
            let tipo = avisarLista ? "lista" : "ocupa"
            avisarLista = false
            ultimoOcupa = o
            avisarWeb(["tipo": tipo, "ocupa": Int(o)])
            #if DEBUG
            volcarBarra()
            #endif
        }
    }

    func avisarWeb(_ detalle: [String: Any]) {
        guard let d = try? JSONSerialization.data(withJSONObject: detalle), let s = String(data: d, encoding: .utf8) else { return }
        web.evaluateJavaScript("window.dispatchEvent(new CustomEvent('sv-iphone-barra',{detail:\(s)}))")
    }

    // MARK: toques

    func tabBarController(_ tabBarController: UITabBarController, shouldSelect viewController: UIViewController) -> Bool {
        if let i = viewControllers?.firstIndex(of: viewController), i < ids.count { avisarWeb(["tipo": "toque", "id": ids[i]]) }
        return true
    }
}

/// El controlador de la raíz metido en SwiftUI. Todo el comportamiento de la web está en `Controlador` y el de la barra en `RaizControlador`.
struct WebVista: UIViewControllerRepresentable {
    let controlador: Controlador
    func makeUIViewController(context: Context) -> RaizControlador { RaizControlador(controlador: controlador) }
    func updateUIViewController(_ vc: RaizControlador, context: Context) {}
}

private extension UIColor {
    /// "#2f62cf" -> color; nil si no es un hexadecimal de 6 dígitos.
    convenience init?(hexa: String) {
        var t = hexa.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("#") { t.removeFirst() }
        guard t.count == 6, let v = UInt32(t, radix: 16) else { return nil }
        self.init(red: CGFloat((v >> 16) & 0xff) / 255, green: CGFloat((v >> 8) & 0xff) / 255, blue: CGFloat(v & 0xff) / 255, alpha: 1)
    }
}
