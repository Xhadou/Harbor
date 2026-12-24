import HarborKit
import SwiftUI

/// A page or a row with nothing in it, and the one way on from there.
struct Nothing: View {
    let symbol: String
    let title: String
    var text: String?
    var action: String?
    var go: () -> Void = {}

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: symbol)
        } description: { if let text { Text(text) } } actions: {
            if let action { Button(action, action: go).buttonStyle(.glass).controlSize(.large) }
        }
    }
}

/// The shape of a row of posters while it is on its way.
struct ShelfWaiting: View {
    let title: String?
    let card: CGSize
    @State private var dim = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let title { ShelfHead(title: title) } else { RoundedRectangle(cornerRadius: 6).fill(Theme.surface).frame(width: 150, height: 18).padding(.horizontal, Theme.inset) }
            HStack(spacing: Theme.gap) { ForEach(0..<5, id: \.self) { _ in RoundedRectangle(cornerRadius: Theme.poster).fill(Theme.surface).frame(width: card.width, height: card.height) } }
                .padding(.leading, Theme.inset).frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
        }
        .frame(width: 0, alignment: .leading).frame(maxWidth: .infinity, alignment: .leading)
        .opacity(dim ? 0.5 : 1).animation(.easeInOut(duration: 0.9).repeatForever(), value: dim).onAppear { dim = true }
        .accessibilityHidden(true)
    }
}

/// A short word on what just happened, over the page.
struct SaysLayer: ViewModifier {
    let app: AppModel
    var above: CGFloat = 12
    func body(content: Content) -> some View {
        content.overlay(alignment: .bottom) {
            if let s = app.saying {
                Label(s.text, systemImage: s.symbol).font(.subheadline.weight(.medium)).foregroundStyle(Theme.ink).multilineTextAlignment(.leading)
                    .padding(.horizontal, 18).padding(.vertical, 12).glassEffect(.regular, in: .capsule).padding(.horizontal, Theme.inset).padding(.bottom, above)
                    .transition(.opacity.combined(with: .offset(y: 12))).id(s.id).accessibilityHidden(true)
            }
        }
    }
}
extension View { func says(_ app: AppModel, above: CGFloat = 12) -> some View { modifier(SaysLayer(app: app, above: above)) } }
