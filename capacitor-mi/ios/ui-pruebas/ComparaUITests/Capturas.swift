import XCTest

/// Saca capturas de la app de iPhone con scroll, para mirar la franja de arriba (debajo de la Dynamic Island) al pasar el contenido por detrás (T-348).
/// Variables (con el prefijo TEST_RUNNER_ en xcodebuild): SV_SALIDA (carpeta), SV_TAG (hoy o cap), SV_URL (la web). Abre la app por bundle id con `-SVOrigen` (solo Debug).
final class Capturas: XCTestCase {
    func testCapturas() throws {
        let env = ProcessInfo.processInfo.environment
        let salida = env["SV_SALIDA"] ?? "/tmp/sv-franja"
        let tag = env["SV_TAG"] ?? "x"
        let url = env["SV_URL"] ?? "https://mi.sociovirtual.ai/tiago/?demo"
        try? FileManager.default.createDirectory(atPath: salida, withIntermediateDirectories: true)
        var notas: [String] = []

        let app = XCUIApplication(bundleIdentifier: "ai.sociovirtual.mi.iphone")
        app.launchArguments = ["-SVOrigen", url + "#/inicio"]
        app.launch()
        sleep(26)

        func foto(_ nombre: String) {
            let datos = XCUIScreen.main.screenshot().pngRepresentation
            try? datos.write(to: URL(fileURLWithPath: "\(salida)/\(nombre)-\(tag).png"))
        }
        /// Arrastra el dedo 300 puntos: hacia arriba (contenido sube, pasa por debajo de la franja de arriba) o hacia abajo.
        func scroll300(haciaArriba: Bool = true) {
            let v = app.windows.firstMatch
            let alto = max(v.frame.height, 1)
            let y0 = haciaArriba ? 0.75 : 0.35
            let y1 = haciaArriba ? 0.75 - 300.0 / Double(alto) : 0.35 + 300.0 / Double(alto)
            let a = v.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: y0))
            let b = v.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: y1))
            a.press(forDuration: 0.05, thenDragTo: b, withVelocity: .slow, thenHoldForDuration: 0.6)
            sleep(2)
        }
        func tocar(_ nombre: String) -> Bool {
            for q in [app.tabBars.buttons[nombre], app.buttons[nombre], app.staticTexts[nombre]] where q.waitForExistence(timeout: 4) { q.tap(); sleep(4); return true }
            notas.append("no encontre '\(nombre)'")
            return false
        }

        // la tarjeta de bienvenida del modo demo tapa el Inicio: se salta
        let saltar = app.buttons["Saltar"]
        if saltar.waitForExistence(timeout: 6) { saltar.tap(); sleep(3) } else { notas.append("sin tarjeta 'Saltar'") }
        foto("a-inicio-reposo")
        scroll300(); foto("b-inicio-scroll300")
        if tocar("Chats") {
            foto("c-conversaciones-reposo")
            scroll300(); foto("d-conversaciones-scroll300")
        }
        if tocar("Operante") {
            foto("e-chat-operante-reposo")
            scroll300(haciaArriba: false); foto("f-chat-operante-scroll300")
        }
        try? notas.joined(separator: "\n").write(toFile: "\(salida)/notas-\(tag).txt", atomically: true, encoding: .utf8)
    }
}
