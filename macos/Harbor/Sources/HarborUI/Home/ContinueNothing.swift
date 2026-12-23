import AppKit
import HarborKit
import SwiftUI

/// Continue Watching with nothing in it: what fills it (cw-section.tsx).
struct ContinueNothing: View {
    let model: AppModel
    let nav: CardNav
    static let signIn = "sign-in"

    var body: some View {
        VStack(alignment: .leading, spacing: CardSizes.headGap) {
            RowHeading(title: tr("Continue Watching"))
            Group {
                if model.activeKey != nil { Text(tr("Nothing in progress yet. Press Play on something.")) } else {
                    let go = { model.openSettings(page: "account", tab: "stremio") }
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) { words(go) }
                        VStack(spacing: 6) { words(go) }
                    }
                }
            }
            .font(.system(size: 15.5)).foregroundStyle(Theme.inkMuted).multilineTextAlignment(.center)
            .padding(.horizontal, 24).padding(.vertical, 52)
            .frame(maxWidth: .infinity)
            .background(Theme.surface, in: .rect(cornerRadius: Theme.panelRadius))
            .padding(.horizontal, Theme.pageInset)
        }
    }

    @ViewBuilder private func words(_ go: @escaping () -> Void) -> some View {
        Text(tr("Sign in to"))
        Button(action: go) { Wordmark() }.buttonStyle(.plain).help(tr("Sign in to Stremio")).accessibilityLabel(tr("Sign in to Stremio"))
            .reached(nav, CardID(row: ContinueRow.row, item: Self.signIn), go)
        Text(tr("to bring in your library."))
    }

    /// Stremio's name as it writes it, in the page's ink.
    private struct Wordmark: View {
        private static let image = Bundle.main.resourceURL.flatMap { NSImage(contentsOf: $0.appending(path: "sources/stremio-wordmark.png")) }
        @State private var over = false
        @Environment(\.keyLit) private var keyed

        var body: some View {
            Group {
                if let image = Self.image { Image(nsImage: image).resizable().scaledToFit().frame(height: 28).grayscale(1).colorInvert() } else { Text(verbatim: "Stremio").fontWeight(.semibold).foregroundStyle(Theme.ink) }
            }
            .opacity(over ? 0.8 : 1)
            .background { Capsule().fill(Theme.ink.opacity(keyed ? 0.12 : 0)).padding(.horizontal, -10).padding(.vertical, -5) }
            .contentShape(Rectangle()).onHover { over = $0 }.animation(Motion.quick, value: over).animation(Motion.quick, value: keyed)
        }
    }
}
