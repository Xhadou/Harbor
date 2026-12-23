import SwiftUI

/// Tiles in a settings page. For the keys it is one row: left and right go along the tiles, Return takes one.
struct ChoiceGrid<Item, Tile: View>: View {
    let id: String
    let items: [Item]
    var minimum: CGFloat = 92
    var maximum: CGFloat = 120
    var spacing: CGFloat = 14
    let pick: (Item) -> Void
    /// The tile, and whether the keys are on it.
    @ViewBuilder let tile: (Item, Bool) -> Tile

    @Environment(\.settingsKeys) private var keys
    @State private var at = 0
    @State private var frame: CGRect = .zero

    var body: some View {
        let lit = keys?.lit == id
        LazyVGrid(columns: [GridItem(.adaptive(minimum: minimum, maximum: maximum), spacing: spacing)], alignment: .leading, spacing: spacing) {
            ForEach(items.indices, id: \.self) { i in
                Button { pick(items[i]) } label: { tile(items[i], lit && at == i).contentShape(.rect(cornerRadius: 14)) }.buttonStyle(.plain)
            }
        }
        .animation(.easeOut(duration: 0.15), value: lit ? at : -1)
        .id(id)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("settings")) } action: { frame = $0; tell() }
        .onAppear { tell() }
        .onDisappear { keys?.drop(id) }
    }

    private func tell() {
        keys?.place(id, .init(frame: frame, press: { if items.indices.contains(at) { pick(items[at]) } }, step: { at = min(max(at + $0, 0), items.count - 1) }))
    }
}
