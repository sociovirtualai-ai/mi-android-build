import SwiftUI

/// App de iPhone de Socio Virtual para clientes: una cáscara que carga la web de la app de clientes (mi.).
/// Todo lo de trabajo vive en la web y se actualiza solo; esta app solo agrega lo nativo (sesión guardada, micrófono, archivos y teclado bien medido).
@main
struct SocioVirtualApp: App {
    @UIApplicationDelegateAdaptor(AppDelegado.self) private var delegado
    @StateObject private var controlador = Controlador()
    @Environment(\.scenePhase) private var fase

    /// El fondo de Calibre del tema (--fondo de la web): detrás de la web y de la barra de estado, para que no asome ninguna franja.
    static let fondo = Color(uiColor: Controlador.fondo)

    var body: some Scene {
        WindowGroup {
            WebVista(controlador: controlador)
                // La web usa env(safe-area-inset-*) (viewport-fit=cover): le toca a ella respetar la muesca y la barra de abajo.
                // El teclado SÍ se respeta (no se ignora la región .keyboard): el alto de la web baja con el teclado y la raíz de la web
                // (--alto-visible, medido con visualViewport) deja el compositor justo arriba de las teclas.
                .ignoresSafeArea(.container)
                .background(Self.fondo.ignoresSafeArea())
                .preferredColorScheme(controlador.oscuro ? .dark : .light)   // la barra de estado sigue el theme-color de la página; la web sigue al teléfono (WebVista.swift)
                .onOpenURL { controlador.abrirEnlace($0) }   // link universal de los stickers (https://mi.sociovirtual.ai/stickers)
        }
        .onChange(of: fase) { nueva in
            switch nueva {
            case .active: controlador.alVolver()
            case .background: controlador.alIrseAlFondo()
            default: break
            }
        }
    }
}
