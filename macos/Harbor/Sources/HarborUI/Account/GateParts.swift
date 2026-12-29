import HarborKit
import SwiftUI

// Small parts of the panels that ask for something: the account menu's look (panel-kit.ts, fields.tsx).

struct GateRule: View {
    var body: some View { Rectangle().fill(PanelLook.edgeSoft).frame(height: 1).padding(.horizontal, 8).padding(.vertical, 6).accessibilityHidden(true) }
}

struct GateLabel: View {
    let text: String
    @Environment(\.layoutDirection) private var direction
    var body: some View {
        Text(text).font(.system(size: 10.5, weight: .bold)).textCase(.uppercase).tracking(direction == .rightToLeft ? 0 : 1.7).foregroundStyle(Theme.inkSubtle)
    }
}

/// The soft ground a field stands on; brighter while it is typed in.
struct GateWell: ViewModifier {
    let lit: Bool
    var inset: CGFloat = 12

    func body(content: Content) -> some View {
        content.padding(.horizontal, inset).frame(height: 36).frame(maxWidth: .infinity)
            .background(Theme.ink.opacity(lit ? 0.08 : 0.05), in: .rect(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(lit ? Theme.ink.opacity(0.32) : PanelLook.edgeSoft, lineWidth: 1))
            .animation(.easeOut(duration: 0.15), value: lit)
    }
}

/// A quiet button: no ground until the pointer is over it.
struct GateQuietStyle: ButtonStyle {
    var wide = false
    /// The small one in the panel's corner.
    var corner = false
    @State private var over = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 13.5, weight: .medium)).foregroundStyle(over ? Theme.ink : corner ? Theme.inkSubtle : Theme.inkMuted)
            .padding(.horizontal, corner ? 0 : 10).frame(maxWidth: wide ? .infinity : nil, minHeight: corner ? 28 : 32)
            .background(Theme.raised.opacity(over ? configuration.isPressed ? 0.7 : 1 : 0), in: .rect(cornerRadius: 8))
            .contentShape(Rectangle()).onHover { over = $0 }.animation(.easeOut(duration: 0.15), value: over)
    }
}

struct GateLinkStyle: ButtonStyle {
    var small = false
    @State private var over = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: small ? 11.5 : 12, weight: .medium)).foregroundStyle(over ? Theme.ink : Theme.inkSubtle)
            .padding(.horizontal, 4).frame(minHeight: small ? 16 : 28).contentShape(Rectangle()).onHover { over = $0 }.animation(.easeOut(duration: 0.15), value: over)
    }
}
