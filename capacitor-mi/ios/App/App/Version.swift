import Foundation

/// Aviso de versión nueva. Lee el source de SideStore (el mismo JSON que SideStore usa para actualizar, publicado en nuestro dominio):
/// la entrada con nuestro `bundleIdentifier` (`versions[0].version`), o `apps[0].version` en el formato viejo. No hace falta ningún endpoint aparte.
enum Version {
    static var actual: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0" }
    static var build: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0" }
    /// true si la app se instaló desde TestFlight o la App Store (hay recibo de la tienda en el paquete). Ahí las versiones las maneja Apple: no se busca ni se avisa nada de SideStore.
    static var esDeTienda: Bool {
        guard let r = Bundle.main.appStoreReceiptURL else { return false }
        return FileManager.default.fileExists(atPath: r.path)
    }
    static var fuente: URL? {
        guard !esDeTienda, let s = Bundle.main.object(forInfoDictionaryKey: "SVFuenteURL") as? String, !s.isEmpty else { return nil }
        return URL(string: s)
    }

    /// true si `a` es mayor que `b` (compara 0.2.10 contra 0.2.9 número a número).
    static func esMayor(_ a: String, que b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }, y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let p = i < x.count ? x[i] : 0, q = i < y.count ? y[i] : 0
            if p != q { return p > q }
        }
        return false
    }

    /// La última versión publicada, o nil si no se pudo leer (sin red, source caído): nunca molesta a la persona.
    static func ultimaPublicada() async -> String? {
        guard let url = fuente else { return nil }
        var pedido = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        pedido.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let (datos, respuesta) = try? await URLSession.shared.data(for: pedido),
              (respuesta as? HTTPURLResponse)?.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: datos) as? [String: Any],
              let apps = json["apps"] as? [[String: Any]] else { return nil }
        // La fuente trae las dos apps (equipo y clientes): se busca la propia por bundle id; si no está, la primera.
        let propio = Bundle.main.bundleIdentifier
        guard let app = apps.first(where: { $0["bundleIdentifier"] as? String == propio }) ?? apps.first else { return nil }
        if let v = (app["versions"] as? [[String: Any]])?.first?["version"] as? String { return v }
        return app["version"] as? String
    }
}
