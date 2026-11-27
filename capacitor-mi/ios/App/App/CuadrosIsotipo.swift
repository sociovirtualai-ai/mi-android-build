// CuadrosIsotipo.swift · los cuadros del isotipo para el ícono del Operante de la barra nativa (T-325 TIAGO-18, 25-nov-2026). SIN COMPILAR: en el box no hay Xcode; falta probarlo en el simulador y en el iPhone.
// Tiago (25-nov 09:57): "abrir app" y "está trabajando" son la MISMA animación (el latido en secuencia de los tres trazos) y "te escribieron" saluda UNA vez y queda el logo fijo, con el puntito azul APARTE, arriba a la derecha.
// La barra de iOS 26 la dibuja el sistema y no deja animar sus vistas por dentro, así que (como ya hacía el latido de la 0.3.4) se le cambia la imagen del ítem por cuadros ya dibujados.
// La geometría y las funciones del tiempo son las del kit aprobado (SVIsotipo.swift, copia de mascotas/kit): acá solo se dibuja cada cuadro con UIKit.
import UIKit
import SwiftUI

enum CuadrosIsotipo {
    /// Cuánto dura el saludo de "te escribieron" (s); pasado eso el logo queda fijo con el puntito.
    static let duracionSaludo = 3.6
    /// Cuándo empieza a aparecer el puntito (s): al terminar el saludo.
    static let puntoDesde = 2.9
    /// El azul del puntito (el mismo de la app: #2f62cf).
    static let azul = UIColor(red: 0x2f / 255, green: 0x62 / 255, blue: 0xcf / 255, alpha: 1)

    /// El tamaño del lienzo: el isotipo ocupa 100 de 120 de ancho y el cuadro lleva aire arriba y abajo para los saltos (viewBox -10 -16 120 124).
    static func tamano(_ ancho: CGFloat) -> CGSize { CGSize(width: ancho, height: ancho * 124 / 120) }

    /// Un cuadro del isotipo. `estado`: "latido" (en secuencia, en bucle de 1,6 s) o "mensaje" (te escribieron). `punto`: 0 a 1, el puntito azul de arriba a la derecha.
    static func cuadro(estado: String, t: Double, punto: Double, ancho: CGFloat, color: UIColor, fondo: UIColor, escala: CGFloat) -> UIImage {
        let formato = UIGraphicsImageRendererFormat()
        formato.scale = escala; formato.opaque = false
        let tam = tamano(ancho)
        let k = Double(ancho) / 120
        let img = UIGraphicsImageRenderer(size: tam, format: formato).image { r in
            let p = SVIso.pose(estado, t)
            let base = CGAffineTransform(translationX: 10 * k, y: 16 * k).scaledBy(x: k, y: k)
            let grupo = CGAffineTransform.identity.translatedBy(x: 50, y: 80).scaledBy(x: p.g.s, y: p.g.s).translatedBy(x: -50, y: -80)
            for clave in ["C", "B", "A"] {
                let placa = clave == "A" ? p.A : (clave == "B" ? p.B : p.C)
                let tr = SVIso.transform(clave, placa, hombro: estado == "mensaje" || estado == "hola")
                let camino = SVIso.path(clave).applying(tr).applying(grupo).applying(base).cgPath
                r.cgContext.setFillColor(color.withAlphaComponent(CGFloat(max(0, min(1, placa.o * p.g.o)))).cgColor)
                r.cgContext.addPath(camino)
                r.cgContext.fillPath()
            }
            if punto > 0.001 {
                // El puntito va APARTE del logo, en la esquina de arriba a la derecha del cuadro (no sobre un trazo ni centrado).
                let radio = tam.width * 0.095 * CGFloat(punto)
                let c = CGPoint(x: tam.width - tam.width * 0.105, y: tam.width * 0.105)
                let aro = radio * 1.3
                r.cgContext.setFillColor(fondo.cgColor)   // el aro del puntito, del color del fondo de la barra
                r.cgContext.fillEllipse(in: CGRect(x: c.x - aro, y: c.y - aro, width: aro * 2, height: aro * 2))
                r.cgContext.setFillColor(azul.cgColor)
                r.cgContext.fillEllipse(in: CGRect(x: c.x - radio, y: c.y - radio, width: radio * 2, height: radio * 2))
            }
        }
        return img.withRenderingMode(.alwaysOriginal)
    }

    /// Cuánto vale el puntito en el instante `t` del saludo (0 antes de `puntoDesde`; con resorte; después 1).
    static func punto(en t: Double) -> Double { min(1, max(0, SVIso.spring(t - puntoDesde, w: 13, z: 0.85))) }
}
