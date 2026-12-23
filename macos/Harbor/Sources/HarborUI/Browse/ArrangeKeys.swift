import SwiftUI

// The buttons that arrange a page, reached with the arrow keys as its cards are.

extension EnvironmentValues {
    /// Whether the arrow keys stand on this button.
    @Entry var keyLit = false
}

private struct Reached: ViewModifier {
    let nav: CardNav
    let id: CardID
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled

    func body(content: Content) -> some View {
        let _ = nav.pressing(id, enabled ? action : {})
        content.environment(\.keyLit, nav.lit(id).on).onHover { nav.hover(id, $0) }.id(id.key)
    }
}

extension View {
    /// `action` is what Return does here.
    func reached(_ nav: CardNav, _ id: CardID, _ action: @escaping () -> Void) -> some View { modifier(Reached(nav: nav, id: id, action: action)) }
}

/// What can be done with one row while its page is arranged, beside its name.
struct ArrangeTools: View {
    enum Tool: String { case up, down, numbers, lead, rename, hide, delete }
    struct Item {
        let tool: Tool
        let symbol: String
        let label: String
        var off = false
        let action: () -> Void
    }

    let nav: CardNav
    let row: String
    let items: [Item]

    static func line(_ row: String, _ tools: [Tool] = [.up, .down, .rename, .hide]) -> CardNav.Line { .init(row: "\(row)#tools", items: tools.map(\.rawValue)) }

    var body: some View {
        HStack(spacing: 2) {
            ForEach(items, id: \.tool) { i in
                let id = CardID(row: "\(row)#tools", item: i.tool.rawValue)
                SettingIcon(symbol: i.symbol, label: i.label, action: i.action)
                    .reached(nav, id) {
                        // The row goes, and its buttons with it: on to the next row's.
                        if i.tool == .hide || i.tool == .delete, !(nav.move(dx: 0, dy: 1) && nav.move(dx: 0, dy: 1)) { nav.set(nil) }
                        i.action()
                        // The page goes along with a row that moves, once it stands in its new place.
                        if i.tool == .up || i.tool == .down { Task { nav.reveal(id) } }
                    }
                    .disabled(i.off)
            }
        }
        .fixedSize()
    }
}
