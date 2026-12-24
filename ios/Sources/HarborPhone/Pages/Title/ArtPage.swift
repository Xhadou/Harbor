import SwiftUI

/// A page whose picture reaches the top edge: the bar is clear, and says the name only once the page's own has gone under it.
struct ArtPage: ViewModifier {
    let name: String
    /// How far down the page its name stands.
    let until: CGFloat
    @State private var past = false

    func body(content: Content) -> some View {
        content
            .ignoresSafeArea(edges: .top).background(Theme.canvas).scrollIndicators(.hidden)
            .scrollEdgeEffectStyle(.soft, for: .top).scrollEdgeEffectHidden(!past, for: .top)
            .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y > until } action: { _, now in withAnimation(Motion.quick) { past = now } }
            .navigationTitle(name).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .principal) { Text(name).font(.headline).lineLimit(1).opacity(past ? 1 : 0).accessibilityHidden(!past) } }
    }
}
extension View { func artPage(_ name: String, until: CGFloat) -> some View { modifier(ArtPage(name: name, until: until)) } }
