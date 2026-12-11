import UIKit

/// Stickers de Socio Virtual para WhatsApp en iPhone, por la via oficial (github.com/WhatsApp/stickers, iOS): el pack viaja por el portapapeles del sistema con el tipo
/// `net.whatsapp.third-party.sticker-pack` (un JSON con la bandeja y cada sticker en base64) y se abre `whatsapp://stickerPack`, donde WhatsApp muestra "Agregar".
/// El catalogo y los archivos son la carpeta `stickers/` de capacitor-mi (la misma que va adentro del .apk de Android): llega al .app como carpeta de recursos (project.yml).
/// La web pide `{accion: "stickers", id, pack}` y se le contesta con el evento `sv-iphone-stickers` y `{id, resultado}`: "ok" (se abrio WhatsApp en el pack: la persona toca Agregar; desde aca no se puede saber
/// si lo agrego), "sin-whatsapp" (no esta instalado) o "error" (el pack no existe o WhatsApp no se pudo abrir).
enum Stickers {
    /// El tipo de portapapeles que WhatsApp lee (Interoperability.swift del repo oficial).
    static let tipoPortapapeles = "net.whatsapp.third-party.sticker-pack"
    /// Cuanto vive el pack en el portapapeles: lo justo para que WhatsApp lo levante.
    static let vencimiento: TimeInterval = 60
    static let urlWhatsApp = URL(string: "whatsapp://stickerPack")!
    static let playStore = "https://play.google.com/store/apps/details?id=ai.sociovirtual.mi"
    static let appStore = "https://apps.apple.com/ar/app/mi-socio-virtual/id6838723464"

    struct Catalogo: Decodable {
        let publisher: String
        let sticker_packs: [Paquete]
    }
    struct Paquete: Decodable {
        let identifier: String
        let name: String
        let tray_image_file: String
        let stickers: [Sticker]
    }
    struct Sticker: Decodable {
        let image_file: String
        let emojis: [String]
        let accessibility_text: String?
    }

    /// La carpeta `stickers/` del .app, o nil si no viajo adentro.
    static var carpeta: URL? { Bundle.main.url(forResource: "stickers", withExtension: nil) }

    static func catalogo() -> Catalogo? {
        guard let base = carpeta, let datos = try? Data(contentsOf: base.appendingPathComponent("stickers.json")) else { return nil }
        return try? JSONDecoder().decode(Catalogo.self, from: datos)
    }

    /// El JSON que WhatsApp espera para ese pack, o nil si el pack no existe o falta un archivo. Lee del disco: llamarlo fuera del hilo principal.
    static func datosDelPaquete(_ id: String) -> Data? {
        guard let base = carpeta, let cat = catalogo(), let p = cat.sticker_packs.first(where: { $0.identifier == id }) else { return nil }
        let dir = base.appendingPathComponent(p.identifier, isDirectory: true)
        guard let bandeja = try? Data(contentsOf: dir.appendingPathComponent(p.tray_image_file)) else { return nil }
        var lista: [[String: Any]] = []
        for s in p.stickers {
            guard let imagen = try? Data(contentsOf: dir.appendingPathComponent(s.image_file)) else { return nil }
            lista.append(["image_data": imagen.base64EncodedString(), "emojis": s.emojis, "accessibility_text": s.accessibility_text ?? ""])
        }
        let json: [String: Any] = [
            "identifier": p.identifier, "name": p.name, "publisher": cat.publisher,
            "tray_image": bandeja.base64EncodedString(),
            "ios_app_store_link": appStore, "android_play_store_link": playStore,
            "stickers": lista,
        ]
        return try? JSONSerialization.data(withJSONObject: json)
    }
}

extension Controlador {
    /// La web pidio agregar un pack: se arma el JSON fuera del hilo principal (puede pesar unos MB en el pack animado), se deja en el portapapeles y se abre WhatsApp en el pack.
    func agregarStickers(pack: String?, id: String?) {
        guard let id, !id.isEmpty, id.count <= 64 else { return }
        let responder: (String) -> Void = { [weak self] resultado in self?.avisarEvento("sv-iphone-stickers", ["id": id, "resultado": resultado]) }
        // canOpenURL necesita "whatsapp" en LSApplicationQueriesSchemes (Info.plist).
        guard UIApplication.shared.canOpenURL(Stickers.urlWhatsApp) else { responder("sin-whatsapp"); return }
        guard let pack, !pack.isEmpty else { responder("error"); return }
        DispatchQueue.global(qos: .userInitiated).async {
            let datos = Stickers.datosDelPaquete(pack)
            DispatchQueue.main.async {
                guard let datos else { responder("error"); return }
                UIPasteboard.general.setItems([[Stickers.tipoPortapapeles: datos]], options: [.localOnly: true, .expirationDate: Date(timeIntervalSinceNow: Stickers.vencimiento)])
                UIApplication.shared.open(Stickers.urlWhatsApp) { abrio in responder(abrio ? "ok" : "error") }
            }
        }
    }

    /// El link https://mi.sociovirtual.ai/stickers (link universal) abre la app en la pantalla de stickers: la ruta de la web es #/inicio/stickers.
    /// Si la web todavia no cargo (la app se abrio con el link), queda pendiente y se entrega al terminar la carga (`entregarRutaPendiente`, desde didFinish).
    func abrirEnlace(_ url: URL) {
        guard url.scheme == "https", url.host?.lowercased() == Self.origen.host?.lowercased(), url.path == "/stickers" || url.path.hasPrefix("/stickers/") else { return }
        rutaPendiente = "/inicio/stickers"
        entregarRutaPendiente()
    }

    func entregarRutaPendiente() {
        guard let ruta = rutaPendiente, let actual = web.url, actual.host?.lowercased() == Self.origen.host?.lowercased() else { return }
        rutaPendiente = nil
        web.evaluateJavaScript("location.hash = '#\(ruta)'")
    }
}
