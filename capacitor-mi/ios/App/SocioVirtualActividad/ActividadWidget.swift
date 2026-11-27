import SwiftUI
import WidgetKit
import ActivityKit

/// La extensión de la Live Activity de Mi Socio Virtual: la pantalla de bloqueo, la isla compacta, la minimal y la expandida (T-325 TIAGO-7; rediseño estilo Uber, T-348, 27-nov-2026).
/// Tiago, 27-nov: "tiene que estar también el logo de Socio Virtual moviéndose y algo más; en Uber es repersonalizado, algo de ese estilo".
/// Lo que Apple deja mover (ver Actividad.swift y "Animating data updates in widgets and Live Activities"): NO hay animación continua libre; hay (1) transiciones y animaciones de hasta 2 s cuando el estado cambia,
/// y (2) vistas que el SISTEMA anima solo con el tiempo: `ProgressView(timerInterval:)` (anillo y barra que avanzan sin que la app mande nada) y `Text(timerInterval:)`.
/// Acá: el logo vive dentro de un anillo que se llena solo durante la fase, la barra de abajo también, y cuando cambia la fase el logo "saluda" (sale y entra con resorte). Sin contador de tiempo visible (Tiago, 25-nov).
/// No hace ninguna llamada: la app la inicia, la actualiza y la cierra; acá solo se dibuja lo que trae el estado.
@main
struct ActividadBundle: WidgetBundle {
    var body: some Widget { PensandoActividad() }
}

/// Colores de Socio Virtual para la actividad: fondo azul marino de la marca y un azul claro que se lee sobre él (el #033CCC de la marca no contrasta sobre el marino).
private enum Marca {
    static let marino = Color(red: 0.059, green: 0.192, blue: 0.349)   // #0F3159
    static let azul = Color(red: 0.36, green: 0.53, blue: 1.0)         // anillo y barra
    static let verde = Color(red: 0.30, green: 0.85, blue: 0.55)
}

private typealias Estado = PensandoAtributos.ContentState

private extension Estado {
    var listo: Bool { estado == "listo" }
    /// El rango que recorre la barra de esta fase (el sistema la llena solo; si se pasa del estimado queda llena).
    var rango: ClosedRange<Date> { faseDesde...faseDesde.addingTimeInterval(max(estimado, 5)) }
    /// Qué se ve grande: lo que está haciendo, o "Listo, te contestó".
    var titulo: String { listo ? (detalle ?? "Listo, te contestó") : (detalle ?? texto) }
}

/// El isotipo de Socio Virtual, siempre en su versión blanca (el fondo de la actividad es oscuro). Cuando cambia la fase se vuelve a crear (`.id`) y el sistema lo hace salir y entrar con resorte: es el saludo.
private struct Logo: View {
    var fase: Int
    var tam: CGFloat
    var body: some View {
        Image("OperanteIsotipo").resizable().scaledToFit().frame(width: tam, height: tam)
            .environment(\.colorScheme, .dark)
            .id(fase)
            .transition(.asymmetric(insertion: .scale(scale: 0.3).combined(with: .opacity), removal: .scale(scale: 1.6).combined(with: .opacity)))
            .accessibilityHidden(true)
    }
}

/// El logo adentro de un anillo que se llena solo durante la fase (o, al terminar, el tilde verde). `tam` es el diámetro total.
private struct Anillo: View {
    var e: Estado
    var tam: CGFloat
    var body: some View {
        ZStack {
            if e.listo {
                Image(systemName: "checkmark.circle.fill").resizable().scaledToFit().frame(width: tam, height: tam)
                    .foregroundStyle(Marca.verde)
                    .transition(.scale(scale: 0.4).combined(with: .opacity))
            } else {
                ProgressView(timerInterval: e.rango, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
                    .progressViewStyle(.circular).tint(Marca.azul).frame(width: tam, height: tam)
                Logo(fase: e.fase, tam: tam * 0.52)
            }
        }
        .frame(width: tam, height: tam)
        .animation(.spring(response: 0.5, dampingFraction: 0.6), value: e.fase)
        .animation(.spring(response: 0.5, dampingFraction: 0.7), value: e.listo)
    }
}

/// La barra de la fase: la llena el sistema con el tiempo estimado. Al terminar se cambia por la línea de "tocá para verla".
private struct Barra: View {
    var e: Estado
    var body: some View {
        if e.listo {
            Text("Tocá para ver la respuesta").font(.caption).foregroundStyle(.white.opacity(0.75))
        } else {
            ProgressView(timerInterval: e.rango, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
                .progressViewStyle(.linear).tint(Marca.azul)
        }
    }
}

@available(iOS 16.2, *)
struct PensandoActividad: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: PensandoAtributos.self) { ctx in
            // Pantalla de bloqueo y aviso arriba: logo con anillo, "OPERANTE · SOCIO VIRTUAL", lo que hace, y la barra
            let e = ctx.state
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 14) {
                    Anillo(e: e, tam: 48)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("\(ctx.attributes.nombre.uppercased()) · SOCIO VIRTUAL").font(.caption2.weight(.semibold)).tracking(0.8).foregroundStyle(.white.opacity(0.65))
                        Text(e.titulo).font(.title3.weight(.semibold)).foregroundStyle(.white).lineLimit(2).minimumScaleFactor(0.85)
                            .contentTransition(.opacity)
                    }
                    Spacer(minLength: 0)
                }
                Barra(e: e)
                if ctx.isStale && !e.listo { Text("Abrí la app para ver cómo va").font(.caption2).foregroundStyle(.white.opacity(0.6)) }
            }
            .animation(.easeInOut(duration: 0.4), value: e.fase)
            .padding(16)
            .activityBackgroundTint(Marca.marino)
            .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { ctx in
            let e = ctx.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { Anillo(e: e, tam: 44).padding(.leading, 2) }
                DynamicIslandExpandedRegion(.center) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(ctx.attributes.nombre) · Socio Virtual").font(.caption2.weight(.semibold)).foregroundStyle(.white.opacity(0.65))
                        Text(e.titulo).font(.headline).lineLimit(2).minimumScaleFactor(0.85)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
                DynamicIslandExpandedRegion(.bottom) { Barra(e: e).padding(.top, 2) }
            } compactLeading: {
                Logo(fase: e.fase, tam: 20).animation(.spring(response: 0.5, dampingFraction: 0.6), value: e.fase)
            } compactTrailing: {
                // Anillo que se llena solo; al terminar, el tilde verde.
                if e.listo { Image(systemName: "checkmark.circle.fill").foregroundStyle(Marca.verde) }
                else {
                    ProgressView(timerInterval: e.rango, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
                        .progressViewStyle(.circular).tint(Marca.azul).frame(width: 20, height: 20)
                }
            } minimal: {
                if e.listo { Image(systemName: "checkmark.circle.fill").foregroundStyle(Marca.verde) } else { Anillo(e: e, tam: 22) }
            }
            .keylineTint(Marca.azul)
        }
    }
}
