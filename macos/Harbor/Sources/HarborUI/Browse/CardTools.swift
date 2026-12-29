import HarborKit
import SwiftUI

/// One of the small buttons on a card's picture.
struct CardTool: Identifiable {
    var symbol: String
    var label: String
    var go: () -> Void
    var id: String { label }

    init(_ symbol: String, _ label: String, go: @escaping () -> Void) { self.symbol = symbol; self.label = label; self.go = go }
}

/// What can be done with a card without a right click, on its picture while it is lifted
/// (card-icon-button.tsx). `more` is the card's whole menu.
struct CardTools<More: View>: View {
    let nav: CardNav
    let id: CardID
    var axis = Axis.vertical
    let tools: [CardTool]
    @ViewBuilder let more: () -> More
    /// The menu stays with the card although the pointer has left for it.
    @State private var open = false

    var body: some View {
        if nav.lit(id).on || open {
            let line = axis == .vertical ? AnyLayout(VStackLayout(spacing: 6)) : AnyLayout(HStackLayout(spacing: 6))
            line {
                ForEach(tools) { t in
                    Button(action: t.go) { face(t.symbol) }.buttonStyle(.plain).help(t.label).accessibilityLabel(t.label)
                }
                if More.self != EmptyView.self {
                    PanelMenu(told: { open = $0 }, content: more) { face("ellipsis") }.buttonStyle(.plain).help(tr("More")).accessibilityLabel(tr("More"))
                }
            }
            // On a button the pointer has left the card, which stays lifted for it.
            .onHover { nav.hover(id, $0) }
            .padding(6)
            .transition(.opacity.animation(Motion.quick))
        }
    }

    private func face(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white).contentTransition(.symbolEffect(.replace))
            .frame(width: 32, height: 32).background(.black.opacity(0.55), in: .circle).contentShape(Circle())
    }
}

extension CardTools where More == EmptyView {
    init(nav: CardNav, id: CardID, axis: Axis = .vertical, tools: [CardTool]) { self.init(nav: nav, id: id, axis: axis, tools: tools) { EmptyView() } }
}

/// A word on a card's picture: how good the file is, how many there are, whose it is.
struct CardTag: View {
    var symbol: String?
    var provider: AnyView?
    var text: String

    var body: some View {
        HStack(spacing: 5) {
            if let provider { provider }
            if let symbol { Image(systemName: symbol).font(.system(size: 9.5, weight: .bold)) }
            Text(verbatim: text).font(.system(size: 11.5, weight: .bold)).monospacedDigit().lineLimit(1)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 8).frame(minWidth: 26).frame(height: 24).background(.black.opacity(0.66), in: .capsule).padding(8)
        .accessibilityElement(children: .combine)
    }
}

/// What lies on a card's picture grows with it.
struct WithLift: ViewModifier {
    let on: Bool
    let width: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.scaleEffect(on && !reduceMotion ? 1 + 18 / max(width, 1) : 1).animation(on ? Motion.liftIn : Motion.liftOut, value: on)
    }
}

/// Over a card whose press plays something.
struct CardPlay: View {
    let lit: Bool
    var body: some View {
        Image(systemName: "play.fill").font(.system(size: 17)).foregroundStyle(.black).offset(x: 1)
            .frame(width: 46, height: 46).background(.white, in: .circle).shadow(color: .black.opacity(0.4), radius: 8, y: 3)
            .scaleEffect(lit ? 1 : 0.8).opacity(lit ? 1 : 0)
            .animation(Motion.quick, value: lit)
            .allowsHitTesting(false).accessibilityHidden(true)
    }
}
