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
            Label { Text(title) } icon: { NavigationMark(symbol: symbol, size: 42) }
        } description: { if let text { Text(text) } } actions: {
            if let action { Button(action, action: go).buttonStyle(.glass).controlSize(.large) }
        }
    }
}

/// Why a page has nothing on it, and the way on from there.
struct Failed: View {
    let why: BrowseFailure
    let retry: () -> Void

    var body: some View {
        switch why {
        case .noKey: Nothing(symbol: "key", title: tr("This page needs a TMDB key"), text: tr("It is free. Add one in Settings."), action: tr("Open Settings")) { Way.shared.settings = .init(page: "advanced") }
        case .refused(401): Nothing(symbol: "key.slash", title: tr("TMDB didn't accept the key"), text: tr("Check it in Settings."), action: tr("Open Settings")) { Way.shared.settings = .init(page: "advanced") }
        case _ where !Reach.shared.on: Nothing(symbol: "wifi.slash", title: tr("You're offline"), text: tr("Check your connection and try again."), action: tr("Try again"), go: retry)
        default: Nothing(symbol: "wifi.exclamationmark", title: tr("Couldn't load this page"), text: tr("Check your connection and try again."), action: tr("Try again"), go: retry)
        }
    }
}

/// Pulled down, a page is asked for anew.
struct Pulls: ViewModifier {
    /// Its big picture goes up to the screen's edge, and the system's spinner with it, behind the camera: the page shows its own.
    let art: Bool
    let work: () async -> Void
    @State private var asking = false
    @State private var room: CGFloat = 0
    @State private var down = false

    func body(content: Content) -> some View {
        content
            .environment(\.pullRoom, art ? room : 0).environment(\.pulledDown, down || asking)
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentInsets.top } action: { _, now in room = now }
            .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top < -1 } action: { _, now in down = now }
            .refreshes { asking = true; await work(); asking = false }
            .overlay(alignment: .top) {
                if art, asking { ProgressView().tint(.white).padding(9).glassEffect(.regular, in: .circle).padding(.top, 2).transition(.opacity.combined(with: .scale(scale: 0.6))) }
            }
            .animation(Motion.quick, value: asking)
    }
}
extension EnvironmentValues {
    /// What a page holds free at its top while it is asked for anew. Everything on it lies that much lower than any
    /// measure says, a scroll view's own and the screen's alike.
    @Entry var pullRoom: CGFloat = 0
    /// The page is held below its top, or asked for anew.
    @Entry var pulledDown = false
}
extension View {
    func pulls(art: Bool, _ work: @escaping () async -> Void) -> some View { modifier(Pulls(art: art, work: work)) }
}

/// A page whose picture reaches the top edge. The system's soft edge there is for what scrolls under the bar: over a
/// picture at rest it is a blur across its upper part, so it comes with the first of what follows the picture.
struct BareTop: ViewModifier {
    /// Whether there is such a picture.
    let art: Bool
    /// How far down the page it is over.
    let until: CGFloat
    @State private var past = false

    func body(content: Content) -> some View {
        content.scrollEdgeEffectStyle(art ? .soft : .automatic, for: .top).scrollEdgeEffectHidden(art && !past, for: .top)
            .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y > until } action: { _, now in withAnimation(Motion.quick) { past = now } }
    }
}
extension View { func bareTop(_ art: Bool = true, until: CGFloat) -> some View { modifier(BareTop(art: art, until: until)) } }

/// Part of a page or a list didn't come: said on one line, with the way on.
struct Missing: View {
    let words: String
    let retry: () -> Void
    var body: some View {
        HStack(spacing: 12) {
            Text(words).font(.subheadline).foregroundStyle(Theme.inkMuted)
            Spacer(minLength: 0)
            Button(tr("Try again"), action: retry).buttonStyle(.glass).controlSize(.large)
        }
        .padding(.horizontal, Theme.inset)
    }
}

/// The shape of a row of posters while it is on its way.
struct ShelfWaiting: View {
    let title: String?
    /// A poster's, unless said.
    var card: CGSize?
    @Environment(\.pageWidth) private var page
    @State private var dim = false

    var body: some View {
        let w = CardSize.poster(page), card = card ?? CGSize(width: w, height: w * 1.5)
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

/// A page of rows before anything of it is known.
struct WaitingPage: View {
    var body: some View {
        ScrollView { VStack(alignment: .leading, spacing: Theme.rows) { ForEach(0..<4, id: \.self) { _ in ShelfWaiting(title: nil) } }.padding(.top, 8) }
            .scrollDisabled(true).background(Theme.canvas)
    }
}

/// A short word on what just happened, over the page.
struct SaysLayer: ViewModifier {
    let app: AppModel
    var above: CGFloat = 12
    func body(content: Content) -> some View {
        content.overlay(alignment: .bottom) {
            if let u = app.desk.undo {
                HStack(spacing: 14) {
                    Label(u.words, systemImage: u.symbol).font(.subheadline.weight(.medium)).foregroundStyle(Theme.ink).lineLimit(2)
                    Button(u.action) { app.desk.takeBack() }.font(.subheadline.bold()).foregroundStyle(Theme.ink).frame(minHeight: 44).contentShape(.rect).buttonStyle(.plain)
                }
                .padding(.leading, 18).padding(.trailing, 20).glassEffect(.regular.interactive(), in: .capsule).padding(.horizontal, Theme.inset).padding(.bottom, above)
                .transition(.opacity.combined(with: .offset(y: 12))).id(u.id)
            } else if let s = app.saying {
                Label(s.text, systemImage: s.symbol).font(.subheadline.weight(.medium)).foregroundStyle(Theme.ink).multilineTextAlignment(.leading)
                    .padding(.horizontal, 18).padding(.vertical, 12).glassEffect(.regular, in: .capsule).padding(.horizontal, Theme.inset).padding(.bottom, above)
                    .transition(.opacity.combined(with: .offset(y: 12))).id(s.id).accessibilityHidden(true)
            }
        }
    }
}
extension View { func says(_ app: AppModel, above: CGFloat = 12) -> some View { modifier(SaysLayer(app: app, above: above)) } }
