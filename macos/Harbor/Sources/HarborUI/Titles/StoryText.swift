import HarborKit
import SwiftUI

/// What it is about, cut after four lines where it is longer (synopsis.tsx).
struct StoryText: View {
    let words: String
    let nav: CardNav
    /// Whether there is a button for the keys to come to.
    let long: (Bool) -> Void
    @State private var open = false
    /// All of it is laid out while its end glides away.
    @State private var whole = false
    @State private var heights = Heights()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Heights: Equatable { var short: CGFloat = 0, full: CGFloat = 0 }
    static let id = CardID(row: "story", item: "more")

    var body: some View {
        let long = heights.full > heights.short + 1
        VStack(alignment: .leading, spacing: 12) {
            text.lineLimit(whole ? nil : 4).textSelection(.enabled)
                .frame(height: long ? (open ? heights.full : heights.short) : nil, alignment: .top)
                .clipped()
                .background(alignment: .top) {
                    ZStack(alignment: .top) {
                        text.lineLimit(4).fixedSize(horizontal: false, vertical: true).onGeometryChange(for: CGFloat.self) { $0.size.height.rounded(.up) } action: { heights.short = $0 }
                        text.fixedSize(horizontal: false, vertical: true).onGeometryChange(for: CGFloat.self) { $0.size.height.rounded(.up) } action: { heights.full = $0 }
                    }
                    .hidden()
                }
            if long {
                LineLink(id: Self.id, nav: nav, action: toggle) {
                    HStack(spacing: 5) {
                        Text(open ? tr("Show less") : tr("Show more")).contentTransition(.opacity)
                        Image(systemName: "chevron.down").font(.system(size: 9.5, weight: .bold)).rotationEffect(.degrees(open ? 180 : 0))
                    }
                    .font(.system(size: 13, weight: .medium))
                }
                .transition(.opacity)
            }
        }
        .onChange(of: words) { open = false; whole = false }
        .onChange(of: long, initial: true) { _, on in self.long(on) }
    }

    private var text: some View {
        Text(words).font(.system(size: 15)).foregroundStyle(Theme.ink.opacity(0.86)).lineSpacing(3).frame(maxWidth: 720, alignment: .leading)
    }

    private func toggle() {
        let on = !open
        if on { whole = true }
        withAnimation(Motion.pick(Motion.open, reduce: reduceMotion)) { open = on } completion: { if !open { whole = false } }
    }
}
