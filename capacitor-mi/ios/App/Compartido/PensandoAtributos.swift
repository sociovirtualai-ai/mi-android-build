import Foundation
import ActivityKit

/// Lo que comparten la app y la extensión de la Live Activity "<Operante> está trabajando" (T-325 TIAGO-7, 24-nov-2026; rediseño estilo Uber, T-348, 27-nov-2026). Va compilado en los dos.
/// El `nombre` es fijo mientras dura la actividad; el estado cambia por fases: "pensando" (trabajando; cada fase trae qué hace y cuánto se estima que tarda) y "listo" (contestó).
@available(iOS 16.2, *)
struct PensandoAtributos: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        var estado: String      // "pensando" | "listo"
        var texto: String       // la línea de siempre: "Amigo está pensando" / "Amigo contestó" (si la web no manda nada más)
        var desde: Date         // cuándo empezó a trabajar
        /// Nuevo (opcional): qué está haciendo, en palabras simples ("Revisando el stock"). Sin él se ve `texto`.
        var detalle: String?
        /// Nuevo (opcional): número de fase (1, 2, 3...). Cuando cambia, el logo hace su saludo (transición de Apple, hasta 2 s).
        var fase: Int
        /// Nuevo (opcional): cuándo empezó esta fase, y cuántos segundos se estiman. La barra y el anillo los usa el sistema solo (`ProgressView(timerInterval:)`), sin que la app actualice nada.
        var faseDesde: Date
        var estimado: Double

        init(estado: String, texto: String, desde: Date, detalle: String? = nil, fase: Int = 1, faseDesde: Date? = nil, estimado: Double = 30) {
            self.estado = estado; self.texto = texto; self.desde = desde; self.detalle = detalle
            self.fase = fase; self.faseDesde = faseDesde ?? desde; self.estimado = estimado
        }
        /// Un estado que llega sin los campos nuevos (una actividad vieja, o una push del servidor que todavía no los manda) se lee igual.
        init(from d: Decoder) throws {
            let c = try d.container(keyedBy: Claves.self)
            estado = try c.decode(String.self, forKey: .estado)
            texto = try c.decode(String.self, forKey: .texto)
            desde = try c.decode(Date.self, forKey: .desde)
            detalle = try c.decodeIfPresent(String.self, forKey: .detalle)
            fase = try c.decodeIfPresent(Int.self, forKey: .fase) ?? 1
            faseDesde = try c.decodeIfPresent(Date.self, forKey: .faseDesde) ?? desde
            estimado = try c.decodeIfPresent(Double.self, forKey: .estimado) ?? 30
        }
        enum Claves: String, CodingKey { case estado, texto, desde, detalle, fase, faseDesde, estimado }
    }
    var nombre: String          // el nombre del Operante ("Amigo"); "Operante" si no tiene uno asignado
}
