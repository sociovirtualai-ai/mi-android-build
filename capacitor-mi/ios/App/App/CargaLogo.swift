import UIKit
import SwiftUI

/// La pantalla de carga nativa (0.3.9, T-325 TIAGO-20; Tiago, 25-nov 11:35: "que esté el logo de Socio Virtual más grande, latiendo"): el isotipo grande, sin ningún texto, con el latido en secuencia
/// (cada trazo late un poco después del de arriba, 1,6 s la vuelta) desde que se abre la app hasta que la web pinta. Siempre en claro (fondo blanco, logo negro), como arranca la app.
/// Se dibuja con Core Animation (una animación por trazo, que corre fuera del hilo principal): sigue latiendo aunque la web esté ocupada cargando. Con "reducir movimiento" queda quieto.
final class CargaLogo: UIView {
    private let ancho: CGFloat = 132
    private let contenedor = CALayer()
    private var trazos: [CAShapeLayer] = []
    private var oculta = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .white
        overrideUserInterfaceStyle = .light
        isAccessibilityElement = true
        accessibilityLabel = "Socio Virtual"
        armar()
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) no se usa") }

    /// El isotipo en tres capas (una por trazo), con la geometría del kit aprobado; cada una gira y escala desde su propio pivote.
    private func armar() {
        let alto = ancho * 124 / 120
        let k = ancho / 120
        let base = CGAffineTransform(translationX: 10 * k, y: 16 * k).scaledBy(x: k, y: k)   // viewBox -10 -16 120 124
        contenedor.bounds = CGRect(x: 0, y: 0, width: ancho, height: alto)
        for clave in ["A", "B", "C"] {
            let capa = CAShapeLayer()
            let pivote = SVIso.pivots[clave] ?? CGPoint(x: 50, y: 50)
            let ax = (pivote.x + 10) / 120
            let ay = (pivote.y + 16) / 124
            capa.bounds = CGRect(x: 0, y: 0, width: ancho, height: alto)
            capa.anchorPoint = CGPoint(x: ax, y: ay)
            capa.position = CGPoint(x: ax * ancho, y: ay * alto)
            capa.path = SVIso.path(clave).applying(base).cgPath
            capa.fillColor = UIColor.black.cgColor
            contenedor.addSublayer(capa)
            trazos.append(capa)
        }
        layer.addSublayer(contenedor)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        contenedor.position = CGPoint(x: bounds.midX, y: bounds.midY)
        CATransaction.commit()
    }

    /// El latido en secuencia: el trazo de arriba late primero y los de abajo lo siguen con un retraso de ~0,24 s cada uno (como la animación de la web, `latido` del kit).
    func iniciar() {
        if UIAccessibility.isReduceMotionEnabled { detener(); return }
        let vuelta = 1.6
        let ahora = CACurrentMediaTime()
        for (i, capa) in trazos.enumerated() {
            if capa.animation(forKey: "latido-opacidad") != nil { continue }
            let retraso = vuelta * 0.95 / (2 * Double.pi) * Double(i)
            let opacidad = CABasicAnimation(keyPath: "opacity")
            opacidad.fromValue = 0.5
            opacidad.toValue = 1.0
            let escala = CABasicAnimation(keyPath: "transform.scale")
            escala.fromValue = 1.0
            escala.toValue = 1.07
            for a in [opacidad, escala] {
                a.duration = vuelta / 2
                a.autoreverses = true
                a.repeatCount = Float.infinity
                a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                a.beginTime = ahora + retraso
                a.fillMode = .backwards
                a.isRemovedOnCompletion = false
            }
            capa.add(opacidad, forKey: "latido-opacidad")
            capa.add(escala, forKey: "latido-escala")
        }
    }

    func detener() {
        for capa in trazos { capa.removeAllAnimations() }
    }

    /// Se ve de nuevo (una carga nueva de la página).
    func mostrar() {
        oculta = false
        layer.removeAllAnimations()
        alpha = 1
        isHidden = false
        iniciar()
    }

    /// Se va suave (la web ya pintó).
    func ocultar() {
        if oculta { return }
        oculta = true
        UIView.animate(withDuration: 0.22, animations: { self.alpha = 0 }, completion: { _ in
            if self.oculta { self.isHidden = true; self.detener() }
        })
    }
}
