import XCTest

/// Capturas de la Live Activity (T-348, 27-nov-2026): la isla compacta y expandida en dos fases y en "listo", y la pantalla de bloqueo.
/// La app corre con `-SVActividadDemo 1` (solo Debug): ella misma manda fase 1 "Revisando el stock", fase 2 "Armando la cotización" y "listo" a los ~4,5 s, ~11,5 s y ~19,5 s de arrancar.
/// Variables (prefijo TEST_RUNNER_ en xcodebuild): SV_SALIDA (carpeta).
final class ActividadUITests: XCTestCase {
    let salida = ProcessInfo.processInfo.environment["SV_SALIDA"] ?? "/tmp/sv-actividad"
    var t0 = Date()

    func foto(_ nombre: String) {
        try? FileManager.default.createDirectory(atPath: salida, withIntermediateDirectories: true)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(salida)/\(nombre).png"))
    }
    /// Espera hasta `s` segundos después de haber abierto la app.
    func hasta(_ s: Double) { let falta = s - Date().timeIntervalSince(t0); if falta > 0 { Thread.sleep(forTimeInterval: falta) } }
    func abrir() -> XCUIApplication {
        let app = XCUIApplication(bundleIdentifier: "ai.sociovirtual.mi.iphone")
        app.launchArguments = ["-SVActividadDemo", "1"]
        app.launch(); t0 = Date()
        return app
    }
    let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    func tocarIsla(largo: Bool) {
        let isla = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.03))
        if largo { isla.press(forDuration: 1.3) } else { isla.tap() }
    }
    func soltar() { springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55)).tap() }

    /// La isla: compacta y expandida, con la app en segundo plano.
    func testIsla() {
        _ = abrir()
        hasta(6); XCUIDevice.shared.press(.home)
        hasta(8); foto("isla-1a-compacta-fase1")
        hasta(9.3); foto("isla-1b-compacta-fase1-1s-despues")
        hasta(9.6); tocarIsla(largo: true)
        hasta(10.8); foto("isla-2-expandida-fase1"); soltar()
        hasta(14); foto("isla-3a-compacta-fase2")
        hasta(15.2); foto("isla-3b-compacta-fase2-1s-despues")
        hasta(15.5); tocarIsla(largo: true)
        hasta(16.8); foto("isla-4-expandida-fase2"); soltar()
        hasta(20.6); foto("isla-5-compacta-listo")
        hasta(20.9); tocarIsla(largo: true)
        hasta(22.0); foto("isla-6-expandida-listo")
    }

    /// La pantalla de bloqueo, en las dos fases y en "listo".
    func testBloqueo() {
        _ = abrir()
        hasta(6); XCUIDevice.shared.perform(NSSelectorFromString("pressLockButton"))
        hasta(7.2); foto("bloqueo-0-recien-bloqueado")
        XCUIDevice.shared.press(.home)
        hasta(9); foto("bloqueo-1a-fase1")
        hasta(10.2); foto("bloqueo-1b-fase1-1s-despues")
        hasta(14); foto("bloqueo-2-fase2")
        hasta(21); foto("bloqueo-3-listo")
    }
}
