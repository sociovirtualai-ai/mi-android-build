// SVIsotipo.swift · el isotipo con vida (iOS 16+), compartido por la app y la extensión de la Live Activity (carpeta Compartido). Primera compilación: 0.3.9 (T-325 TIAGO-20).
// Misma idea que sv-isotipo.js: la geometria es la del svg oficial (los 3 trazos, arcos convertidos a curvas) y cada estado
// es una funcion pura del tiempo. Estados: reposo (el logo quieto), latido (cargador y "pensando" en la barra), mensaje (te escribieron: hola una vez y logo fijo con puntito) y hola (mascota de bienvenida).
import SwiftUI

struct SVSlabPose { var u = 0.0, v = 0.0, r = 0.0, s = 1.0, o = 1.0 }   // u: a lo largo del trazo, v: perpendicular, r: grados
struct SVPose { var g = SVSlabPose(); var A = SVSlabPose(); var B = SVSlabPose(); var C = SVSlabPose(); var badge = 0.0 }

enum SVIso {
    static let ux = 0.84805, uy = -0.52992, vx = 0.52992, vy = 0.84805
    static let pivots: [String: CGPoint] = ["A": CGPoint(x: 45, y: 33), "B": CGPoint(x: 50, y: 50), "C": CGPoint(x: 55, y: 67)]
    static func spring(_ t: Double, w: Double = 16, z: Double = 0.5) -> Double {
        if t <= 0 { return 0 }
        let wd = w * (1 - z * z).squareRoot()
        return 1 - exp(-z * w * t) * (cos(wd * t) + (z * w / wd) * sin(wd * t))
    }
    static func ease(_ x: Double) -> Double { let c = min(1, max(0, x)); return c * c * (3 - 2 * c) }

    static func path(_ k: String) -> Path {
        switch k {
        case "A":
            var p = Path()
            p.move(to: CGPoint(x: 22.025, y: 31.822))
            p.addLine(to: CGPoint(x: 44.07, y: 18.047))
            p.addCurve(to: CGPoint(x: 51.604, y: 17.255), control1: CGPoint(x: 46.326, y: 16.637), control2: CGPoint(x: 49.105, y: 16.345))
            p.addLine(to: CGPoint(x: 68.25, y: 23.314))
            p.addLine(to: CGPoint(x: 27.608, y: 48.71))
            p.addLine(to: CGPoint(x: 23.648, y: 47.269))
            p.addCurve(to: CGPoint(x: 18.010, y: 40.053), control1: CGPoint(x: 20.543, y: 46.139), control2: CGPoint(x: 18.355, y: 43.338))
            p.addCurve(to: CGPoint(x: 22.025, y: 31.822), control1: CGPoint(x: 17.664, y: 36.767), control2: CGPoint(x: 19.223, y: 33.572))
            p.closeSubpath()
            return p
        case "B":
            var p = Path()
            p.move(to: CGPoint(x: 5.992, y: 67.311))
            p.addLine(to: CGPoint(x: 73.402, y: 25.189))
            p.addLine(to: CGPoint(x: 94.008, y: 32.689))
            p.addLine(to: CGPoint(x: 26.598, y: 74.811))
            p.closeSubpath()
            return p
        case "C":
            var p = Path()
            p.move(to: CGPoint(x: 31.75, y: 76.686))
            p.addLine(to: CGPoint(x: 72.392, y: 51.29))
            p.addLine(to: CGPoint(x: 76.352, y: 52.731))
            p.addCurve(to: CGPoint(x: 81.990, y: 59.947), control1: CGPoint(x: 79.457, y: 53.861), control2: CGPoint(x: 81.645, y: 56.662))
            p.addCurve(to: CGPoint(x: 77.975, y: 68.178), control1: CGPoint(x: 82.336, y: 63.233), control2: CGPoint(x: 80.777, y: 66.428))
            p.addLine(to: CGPoint(x: 55.93, y: 81.953))
            p.addCurve(to: CGPoint(x: 48.396, y: 82.745), control1: CGPoint(x: 53.674, y: 83.363), control2: CGPoint(x: 50.895, y: 83.655))
            p.closeSubpath()
            return p
        default: return Path()
        }
    }

    static func pose(_ estado: String, _ t: Double) -> SVPose {
        var p = SVPose(); let tau = 2 * Double.pi
        switch estado {
        case "latido":        // cada trazo late en secuencia, de arriba a abajo (1,6 s)
            let w = tau / 1.6
            for (i, k) in ["A", "B", "C"].enumerated() {
                let ph = 0.5 + 0.5 * sin(w * t - Double(i) * 0.95 - Double.pi / 2)
                var s = SVSlabPose(); s.s = 1 + 0.07 * ph; s.o = 0.5 + 0.5 * ph
                if k == "A" { p.A = s } else if k == "B" { p.B = s } else { p.C = s }
            }
        case "hola":          // el logo saluda: el trazo de arriba se levanta como una mano y hace 3 vaivenes con resorte (3,2 s)
            let th = t.truncatingRemainder(dividingBy: 3.2)
            let squash = th < 0.24 ? sin(Double.pi * th / 0.24) : 0
            let tw = max(0, th - 0.24)
            let raise = spring(th - 0.24, w: 15, z: 0.5) * (1 - ease((th - 2.55) / 0.5))
            let wave = sin(tau * 2.0 * tw) * exp(-0.55 * tw)
            p.g.s = 1 - 0.05 * squash
            p.A.r = -(10 + 9 * wave) * raise + 3 * squash; p.A.v = -3.4 * raise; p.A.u = 1.4 * raise
            p.B.v = -1.0 * raise * (0.6 + 0.4 * wave)
        case "mensaje":       // te escribieron: hola UNA vez (3,2 s) y despues el logo fijo con el puntito azul arriba a la derecha; el puntito aparece suave al terminar el saludo
            p = pose("hola", min(t, 3.19))
            if t > 3.19 { p = SVPose() }
            p.badge = spring(t - 2.9, w: 13, z: 0.85)
        default: break        // reposo: el logo quieto
        }
        return p
    }

    static func transform(_ k: String, _ s: SVSlabPose, hombro: Bool = false) -> CGAffineTransform {
        let pv = (hombro && k == "A") ? CGPoint(x: 27, y: 42) : pivots[k]!   // en mensaje y hola el de arriba gira desde el hombro
        return CGAffineTransform.identity
            .translatedBy(x: ux * s.u + vx * s.v, y: uy * s.u + vy * s.v)
            .translatedBy(x: pv.x, y: pv.y).rotated(by: s.r * .pi / 180).scaledBy(x: s.s, y: s.s).translatedBy(x: -pv.x, y: -pv.y)
    }
}

/// Uso: SVIsotipoView(estado: "latido").frame(width: 64, height: 64)
/// respetarCalma: con la preferencia del sistema activa queda quieto y solo cambia la opacidad.
struct SVIsotipoView: View {
    var estado: String = "reposo"
    var color: Color = .primary
    var respetarCalma = false
    /// En la barra inferior el logo solo usa reposo, latido o mensaje (Tiago, 24-nov 20:48 y 21:08): con enBarra = true cualquier otro estado cae a reposo.
    var enBarra = false
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var t0 = Date()

    var body: some View {
        TimelineView(.animation) { tl in
            let t = tl.date.timeIntervalSince(t0)
            let calmo = respetarCalma && reduce
            let est = (enBarra && !(["reposo", "latido", "mensaje"].contains(estado))) ? "reposo" : estado
            let p = calmo ? SVPose() : SVIso.pose(est, t)
            Canvas { ctx, size in
                let k = size.width / 120
                let base = CGAffineTransform(translationX: 10 * k, y: 16 * k).scaledBy(x: k, y: k)   // viewBox -10 -16 120 124
                for key in ["C", "B", "A"] {
                    let s = key == "A" ? p.A : key == "B" ? p.B : p.C
                    var layer = ctx
                    layer.opacity = s.o * p.g.o * (calmo && est != "reposo" ? 0.68 + 0.32 * sin(2 * Double.pi * t / 1.6) : 1)
                    let sl = SVIso.transform(key, s, hombro: est == "mensaje" || est == "hola")
                    let grp = CGAffineTransform.identity.translatedBy(x: 50, y: 80).scaledBy(x: p.g.s, y: p.g.s).translatedBy(x: -50, y: -80)
                    layer.fill(SVIso.path(key).applying(sl).applying(grp).applying(base), with: .color(color))
                }
                if p.badge > 0.001 {   // globito arriba a la derecha, fijo respecto del logo
                    let grp = CGAffineTransform.identity.translatedBy(x: 50, y: 80).scaledBy(x: p.g.s, y: p.g.s).translatedBy(x: -50, y: -80)
                    let m = grp.concatenating(base)
                    let c = CGPoint(x: 88.4, y: 13.4).applying(m), r = p.badge * k * p.g.s   // centro (88,4, 13,4); radio 9,4 y aro 12,5
                    ctx.fill(Path(ellipseIn: CGRect(x: c.x - 12.5 * r, y: c.y - 12.5 * r, width: 25 * r, height: 25 * r)), with: .color(Color(.systemBackground)))
                    ctx.fill(Path(ellipseIn: CGRect(x: c.x - 9.4 * r, y: c.y - 9.4 * r, width: 18.8 * r, height: 18.8 * r)), with: .color(.blue))
                }
            }
        }
        .aspectRatio(120.0 / 124.0, contentMode: .fit)
        .onChange(of: estado) { _ in t0 = Date() }
        .accessibilityLabel("Socio Virtual")
    }
}
