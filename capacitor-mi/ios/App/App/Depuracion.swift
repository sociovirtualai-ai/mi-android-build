import Foundation
import UIKit
import WebKit

#if DEBUG
/// Solo en la compilación de pruebas (Debug, para el simulador): nada de esto entra en el .ipa que se instala.
/// Con `-SVDiagnostico 1` al abrir la app, cuando la web termina de cargar escribe `Documents/diagnostico.json` con lo que la web ve
/// (tamaño, safe-area, alto visible, tema), y con `-SVTeclado 1` además enfoca el compositor para levantar el teclado y vuelve a medir.
extension Controlador {
    func depurar() {
        let d = UserDefaults.standard
        guard d.bool(forKey: "SVDiagnostico") else { return }
        let medir = """
        (function () {
          var sonda = document.createElement('div');
          sonda.style.cssText = 'position:fixed;visibility:hidden;padding:env(safe-area-inset-top) env(safe-area-inset-right) env(safe-area-inset-bottom) env(safe-area-inset-left)';
          document.body.appendChild(sonda);
          var cs = getComputedStyle(sonda);
          var seguro = [cs.paddingTop, cs.paddingRight, cs.paddingBottom, cs.paddingLeft];
          sonda.remove();
          var raiz = document.getElementById('raiz'), r = raiz ? raiz.getBoundingClientRect() : null, v = window.visualViewport;
          var a = document.activeElement;
          return JSON.stringify({
            url: location.href, titulo: document.title, tema: document.documentElement.getAttribute('data-tema'),
            oscuro: matchMedia('(prefers-color-scheme: dark)').matches, ua: navigator.userAgent,
            ventana: [innerWidth, innerHeight], visual: v ? [Math.round(v.width), Math.round(v.height), Math.round(v.offsetTop)] : null,
            altoVisibleVar: document.documentElement.style.getPropertyValue('--alto-visible'),
            raiz: r ? [Math.round(r.top), Math.round(r.height), Math.round(r.bottom)] : null,
            seguro: seguro, scrollY: scrollY, enfocado: a ? a.tagName + (a.type ? ':' + a.type : '') : null,
            serviceWorker: ('serviceWorker' in navigator),
            microfono: !!(navigator.mediaDevices && navigator.mediaDevices.getUserMedia),
            compositor: (function () { var t = document.querySelector('textarea'); if (!t) return null; var b = t.getBoundingClientRect(); return [Math.round(b.top), Math.round(b.bottom)]; })()
          });
        })()
        """
        func escribir(_ nombre: String, _ json: Any?) {
            guard let s = json as? String else { return }
            let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent(nombre)
            try? s.write(to: url, atomically: true, encoding: .utf8)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
            guard let self else { return }
            // Las cookies guardadas (nombre, vencimiento, flags; nunca el valor): prueba que la sesión sobrevive a cerrar y volver a abrir la app.
            self.web.configuration.websiteDataStore.httpCookieStore.getAllCookies { cookies in
                let lista = cookies.map { ["nombre": $0.name, "dominio": $0.domain, "vence": $0.expiresDate.map { ISO8601DateFormatter().string(from: $0) } ?? "sin vencimiento",
                                           "seguro": $0.isSecure, "soloHttp": $0.isHTTPOnly] as [String: Any] }
                if let d = try? JSONSerialization.data(withJSONObject: lista, options: [.sortedKeys]), let t = String(data: d, encoding: .utf8) { escribir("diagnostico-cookies.json", t) }
            }
            self.web.evaluateJavaScript(medir) { r, _ in
                escribir("diagnostico.json", r)
                guard d.bool(forKey: "SVTeclado") else { return }
                self.web.evaluateJavaScript("(function(){var t=document.querySelector('textarea');if(t){t.focus();return 'ok'}return 'sin textarea'})()") { _, _ in
                    DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
                        self.web.evaluateJavaScript(medir) { r2, _ in escribir("diagnostico-teclado.json", r2) }
                    }
                }
            }
        }
    }
}

/// Con `-SVDiagnostico 1`: cuando la cáscara arma la barra nativa, vuelca a `Documents/diagnostico-barra.json` dónde quedó y qué vistas la forman (para medir `ocupa`).
extension RaizControlador {
    func volcarBarra() {
        guard UserDefaults.standard.bool(forKey: "SVDiagnostico") else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self else { return }
            func rect(_ r: CGRect) -> [Double] { [r.minX, r.minY, r.width, r.height].map { Double($0) } }
            func arbol(_ v: UIView, _ nivel: Int) -> [[String: Any]] {
                guard nivel < 9 else { return [] }
                var salida: [[String: Any]] = []
                for h in v.subviews {
                    salida.append(["clase": String(describing: type(of: h)), "nivel": nivel, "marco": rect(h.convert(h.bounds, to: self.view)), "oculta": h.isHidden, "alfa": Double(h.alpha)])
                    salida += arbol(h, nivel + 1)
                }
                return salida
            }
            let d: [String: Any] = [
                "ios": UIDevice.current.systemVersion,
                "pantalla": rect(self.view.bounds),
                "seguro": ["arriba": Double(self.view.safeAreaInsets.top), "abajo": Double(self.view.safeAreaInsets.bottom)],
                "tabBar": rect(self.tabBar.convert(self.tabBar.bounds, to: self.view)),
                "tabBarEsHijaDeLaRaiz": self.tabBar.superview === self.view,
                "oculta": self.tabBar.isHidden, "alfa": Double(self.tabBar.alpha),
                "subvistasDeLaRaiz": self.view.subviews.map { String(describing: type(of: $0)) },
                "pestanas": self.viewControllers?.count ?? 0,
                "arbolDeLaBarra": arbol(self.tabBar, 0),
            ]
            guard let datos = try? JSONSerialization.data(withJSONObject: d, options: [.sortedKeys, .prettyPrinted]) else { return }
            let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("diagnostico-barra.json")
            try? datos.write(to: url)
        }
    }
}
#endif
