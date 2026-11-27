import UIKit
import WebKit
import Capacitor

/// El `CAPBridgeViewController` propio de Mi Socio Virtual (D-1858, T-348): Capacitor crea el WKWebView y lo carga con `server.url` (la web remota `https://mi.sociovirtual.ai/tiago/`),
/// y la cáscara de siempre (Controlador.swift, BarraNativa.swift, Actividad.swift) le pone encima el mismo puente `window.svIphone` que tiene la app de iPhone de hoy.
/// La web no se toca: ve el mismo `window.svIphone`, el mismo `messageHandler` `svIphone` y el mismo user agent (`SocioVirtualClientesiPhone/<versión>`, de `ios.appendUserAgent`).
final class SVBridgeViewController: CAPBridgeViewController {
    weak var controlador: Controlador?

    /// Solo en Debug (simulador): `-SVOrigen <url>` apunta la app a otra dirección, igual que en la cáscara de hoy. Un build de tienda no tiene ninguna forma de hacerlo.
    override func instanceDescriptor() -> InstanceDescriptor {
        let descriptor = super.instanceDescriptor()
        #if DEBUG
        if UserDefaults.standard.string(forKey: "SVOrigen") != nil { descriptor.serverURL = Controlador.origen.absoluteString }
        #endif
        return descriptor
    }

    /// El user agent igual que en la cáscara de hoy: `SocioVirtualClientesiPhone/<versión>` y nada más. Capacitor, por defecto, lo AGREGA al nombre de aplicación que trae el WKWebView
    /// ("Mobile/15E148 SocioVirtualClientesiPhone/0.4.0", visto en el simulador); iphone-mi lo REEMPLAZA. Acá también se reemplaza, con el `ios.appendUserAgent` de capacitor.config.js.
    override func webViewConfiguration(for instanceConfiguration: InstanceConfiguration) -> WKWebViewConfiguration {
        let cfg = super.webViewConfiguration(for: instanceConfiguration)
        if let ua = instanceConfiguration.appendedUserAgentString { cfg.applicationNameForUserAgent = ua }
        return cfg
    }

    /// Capacitor ya tiene el WKWebView y su puente, y todavía no cargó la página: acá se le pone todo lo de la cáscara.
    override func capacitorDidLoad() {
        controlador?.configurar(webView!)
    }
}
