import HarborKit
import Observation
import SwiftUI

/// Where the pointer is along a row whose posters grow near it.
@MainActor
@Observable
final class DockPointer {
    fileprivate(set) var x: CGFloat?
}

/// The two effects a row's cards can have on their neighbours, both off unless asked for: posters
/// near the pointer grow, and the rest of the page dims while one card is lifted.
struct CardEffects: Equatable {
    var dims = false
    var dock = false
    var dockSeconds = 0.76
}

extension View {
    /// On each card of a row.
    func effects(_ id: CardID, _ nav: CardNav, _ look: CardLook, dock: DockPointer) -> some View { modifier(NeighbourEffects(id: id, nav: nav, effects: look.effects, dock: dock)) }

    /// On the row itself.
    @ViewBuilder func docks(_ pointer: DockPointer, on: Bool) -> some View {
        if on {
            onContinuousHover(coordinateSpace: .named(DockPointer.space)) { phase in
                switch phase { case .active(let p): pointer.x = p.x; case .ended: pointer.x = nil }
            }
            .coordinateSpace(.named(DockPointer.space))
        } else { self }
    }
}

extension DockPointer { nonisolated static let space = "dock" }

private struct NeighbourEffects: ViewModifier {
    let id: CardID
    let nav: CardNav
    let effects: CardEffects
    let dock: DockPointer
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if effects.dims { inner(content).modifier(DimsBehind(id: id, nav: nav)) } else { inner(content) }
    }

    @ViewBuilder private func inner(_ content: Content) -> some View {
        if effects.dock, !reduceMotion { content.modifier(Docks(dock: dock, seconds: effects.dockSeconds)) } else { content }
    }
}

private struct DimsBehind: ViewModifier {
    let id: CardID
    let nav: CardNav

    func body(content: Content) -> some View {
        let behind = nav.someLit.on && !nav.lit(id).on
        content.opacity(behind ? 0.45 : 1).blur(radius: behind ? 1.5 : 0).animation(behind ? Motion.liftIn : Motion.liftOut, value: behind)
    }
}

private struct Docks: ViewModifier {
    let dock: DockPointer
    let seconds: Double
    @State private var middle: CGFloat = 0

    func body(content: Content) -> some View {
        let p = dock.x.map { PosterDock.place(Double($0 - middle)) } ?? PosterDock.Place()
        content
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named(DockPointer.space)).midX } action: { middle = $0 }
            .scaleEffect(p.scale, anchor: .bottom)
            .offset(x: p.x, y: p.y)
            .zIndex(p.scale - 1)
            .animation(.timingCurve(0.22, 0.61, 0.36, 1, duration: seconds), value: p)
    }
}

/// A title as a wide picture with its logo on it (tv-card.tsx).
struct WideTitleCard: View {
    let title: TitleRef
    let width: CGFloat
    let lit: Bool
    var watched = false
    var caption: String?
    var badge: String?
    var corner: String?
    @Environment(\.cardLook) private var look
    @Environment(\.cardDesk) private var desk
    @State private var found: CardDesk.Found?

    var body: some View {
        let height = (width * 9 / 16).rounded(), rules = look.wideRules
        let marks = desk.flatMap { $0.silent ? nil : $0 }, got = found ?? marks?.found(title)
        let score = marks?.score(title, got, rules: rules)
        VStack(alignment: .leading, spacing: 8) {
            CardPicture(title.backdrop, width: width, height: height)
                .frame(width: width, height: height)
                .background(Theme.elevated)
                .overlay { if look.logo != nil { LinearGradient(colors: [.clear, .black.opacity(0.6)], startPoint: .center, endPoint: .bottom) } }
                .overlay(alignment: place) { if look.logo != nil { logo.padding(14) } }
                .clipShape(.rect(cornerRadius: look.radius))
                .overlay(RoundedRectangle(cornerRadius: look.radius).strokeBorder(.white.opacity(0.06), lineWidth: 0.5))
                .overlay {
                    if let marks {
                        CardMarks(title: title, desk: marks, rules: rules, found: got, numbered: badge != nil, tick: watched && rules.watched && !look.words, scores: look.words ? [] : marks.scores(title, got, rules: rules))
                    }
                }
                .overlay(alignment: .topLeading) { if let badge { CardChip(text: badge).padding(8) } }
                .overlay(alignment: .topTrailing) { if let corner { CardChip(text: corner).padding(8) } }
                .lift(lit, width: width)
            if look.words {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title.name).font(.system(size: 15 * look.titleScale, weight: .medium)).foregroundStyle(Theme.ink).opacity(lit ? 1 : 0.92)
                    let parts = [watched && rules.watched ? tr("Watched") : nil, caption ?? title.releaseInfo, caption == nil ? score?.caption : nil].compactMap { $0 }.filter { !$0.isEmpty }
                    if !parts.isEmpty { Text(parts.joined(separator: " · ")).font(Typeface.cardCaption).foregroundStyle(Theme.inkSubtle) }
                }
                .lineLimit(1)
                .frame(width: width, height: look.wordsHeight, alignment: .topLeading)
                .belowLift(lit, width: width, height: height)
            }
        }
        .learns(title, from: marks) { found = $0 }
    }

    private var place: Alignment { switch look.logo { case .center: .center; case .bottomEnd: .bottomTrailing; default: .bottomLeading } }

    private var logo: some View {
        LogoArt(title: title, width: width * 0.46, height: width * 0.16, alignment: place)
    }
}

/// The title's logo, or its name where it has none.
private struct LogoArt: View {
    let title: TitleRef
    let width: CGFloat
    let height: CGFloat
    let alignment: Alignment
    @State private var image: CGImage?
    @State private var missing = false

    var body: some View {
        ZStack(alignment: alignment) {
            if let image {
                Image(decorative: image, scale: 2).resizable().aspectRatio(contentMode: .fit).frame(maxWidth: width, maxHeight: height, alignment: alignment)
                    .shadow(color: .black.opacity(0.5), radius: 6, y: 1).transition(.opacity)
            } else if missing {
                Text(title.name).font(.system(size: 17, weight: .bold)).foregroundStyle(.white).lineLimit(2).minimumScaleFactor(0.8).shadow(color: .black.opacity(0.6), radius: 5)
            }
        }
        .frame(width: missing ? width * 1.75 : width, height: missing ? nil : height, alignment: alignment)
        .task(id: title.logoArt) {
            guard let url = title.logoArt else { missing = true; return }
            let found = await ImageCache.shared.image(url, pixels: ImageCache.bucket(width * 2))
            guard !Task.isCancelled else { return }
            withAnimation(Motion.quick) { image = found; missing = found == nil }
        }
    }
}
