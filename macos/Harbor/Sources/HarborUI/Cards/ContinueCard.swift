import HarborKit
import SwiftUI

/// A Continue Watching card: the title's backdrop with its logo, a thin progress line, and where it
/// was left (continue-card.tsx). Rested on, it opens sideways into what it is about.
struct ContinueCard: View {
    let item: ContinueItem
    /// The frame it was left at, or the episode's still; the title's own picture without one.
    var picture: String?
    let width: CGFloat
    let lit: Bool
    var fact: ContinueFacts.Fact?
    /// Who else on this library watched it last.
    var watcher: Profile?
    var open: Open?
    /// Takes it off the row.
    var remove: (() -> Void)?
    var play: (() -> Void)?
    var mayPlay = true
    /// The title's page.
    var more: (() -> Void)?
    @Environment(\.cardLook) private var look
    @State private var bare = false

    struct Open { let previews: CardPreviews; let width: CGFloat }

    /// How wide one opens: as far as its words reach.
    static func opens(_ base: CGFloat) -> CGFloat { let s = CardPreviewRules.side(Double(base)); return s.at + s.width }

    var body: some View {
        let height = width * 9 / 16, outer = open?.width ?? width, art = picture ?? item.title.backdrop
        VStack(alignment: .leading, spacing: 8) {
            face(art, height)
                .frame(width: outer, height: height, alignment: .leading)
                .overlay(alignment: .leading) {
                    if let open {
                        SideWash(art: art, base: width, width: open.width, height: height)
                            .transition(.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.38)), removal: .opacity.animation(.easeOut(duration: 0.224).delay(0.336))))
                    }
                }
                .overlay(alignment: .leading) { if let open { side(open) } }
                .overlay(alignment: .topTrailing) {
                    if let remove, lit {
                        CardCross(label: tr("Remove from Continue Watching"), action: remove).padding(8).transition(.opacity)
                    }
                }
                .animation(Motion.quick, value: lit)
                .background(Theme.elevated)
                .clipShape(.rect(cornerRadius: Theme.cardRadius))
                .lift(lit, width: outer)
            VStack(alignment: .leading, spacing: 2) {
                name
                // Only a wait counts down.
                if item.airs == nil { line(.now) } else { TimelineView(.everyMinute) { line($0.date) } }
            }
            .frame(width: width, alignment: .leading)
            .belowLift(lit, width: outer, height: height)
        }
    }

    @ViewBuilder private var name: some View {
        let text = Text(item.title.name).font(.system(size: 15 * look.titleScale, weight: .medium)).foregroundStyle(Theme.ink).lineLimit(1)
        if let more { Button(action: more) { text.contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityLabel("\(tr("Open details")): \(item.title.name)") } else { text }
    }

    private func line(_ now: Date) -> some View { Text(item.line(episode: fact?.episode, now: now)).font(Typeface.cardCaption).foregroundStyle(Theme.inkSubtle).lineLimit(1) }

    private func face(_ art: String?, _ height: CGFloat) -> some View {
        let opened = open != nil
        // What it says at rest steps back while it is open, and is back over the second half of the way.
        let steps = opened ? Animation.easeOut(duration: 0.16) : .easeInOut(duration: 0.26).delay(0.28)
        return ZStack(alignment: .bottom) {
            CardPicture(art, width: width, height: height).frame(width: width, height: height)
            LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .center, endPoint: .bottom)
            if let logo = fact?.logo ?? item.title.logoArt, !bare {
                LogoImage(url: logo, maxWidth: width * 0.78, maxHeight: height * 0.55, failed: $bare)
                    .opacity(0.8).frame(width: width, height: height).allowsHitTesting(false).accessibilityHidden(true)
            }
            HStack(alignment: .bottom) {
                Capsule().fill(.white.opacity(item.upNext == true || item.airs != nil ? 0 : 0.28))
                    .overlay(alignment: .leading) {
                        GeometryReader { g in Capsule().fill(.white).frame(width: g.size.width * item.progress) }
                    }
                    .frame(height: 3)
                Image(systemName: "play.fill")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(lit ? .black : .white)
                    .frame(width: 28, height: 28)
                    .background(lit ? AnyShapeStyle(.white) : AnyShapeStyle(.black.opacity(0.55)), in: .circle)
            }
            .padding(10)
            .opacity(opened ? 0 : 1).animation(steps, value: opened)
        }
        .overlay(alignment: .bottomLeading) {
            if let watcher {
                Avatar(profile: watcher, size: 28)
                    .background(Circle().fill(Color(css: watcher.color)).padding(-2).shadow(color: .black.opacity(0.5), radius: 4, y: 2))
                    .padding(.leading, 10).padding(.bottom, 20)
                    .help(tr("Watched by {name}", ["name": watcher.name])).accessibilityLabel(tr("Watched by {name}", ["name": watcher.name]))
            }
        }
        .overlay(alignment: .topLeading) {
            HStack(spacing: 6) {
                if let n = fact?.fresh, n > 0 {
                    let says = n == 1 ? tr("1 new episode since you last watched") : tr("{n} new episodes since you last watched", ["n": n])
                    Text(verbatim: "+\(n)").font(.system(size: 11, weight: .bold)).monospacedDigit().foregroundStyle(Theme.canvas)
                        .padding(.horizontal, 8).frame(height: 24).background(Theme.ink.opacity(0.92), in: .capsule)
                        .help(says).accessibilityLabel(says).transition(.opacity)
                }
                if let from = item.from.flatMap(Tracker.init(rawValue:)) { TrackerCorner(tracker: from).padding(-8) }
            }
            .padding(8)
        }
        .frame(width: width, height: height)
    }

    private func side(_ open: Open) -> some View {
        let s = CardPreviewRules.side(Double(width))
        return VStack(alignment: .leading, spacing: 4) {
            Text(item.title.name).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white).lineLimit(2)
            Text(item.line(episode: fact?.episode, now: .now)).font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.72)).lineLimit(1)
            if let story = fact?.story { Text(story).font(.system(size: 12)).foregroundStyle(.white.opacity(0.72)).lineLimit(2) }
            HStack(spacing: 8) {
                if let play {
                    Button { open.previews.stop(); play() } label: { Label(item.progress > 0 && item.upNext != true ? tr("Resume") : tr("Play"), systemImage: "play.fill") }
                        .buttonStyle(PreviewButton(main: true)).disabled(!mayPlay)
                }
                if let more { Button(tr("More info")) { open.previews.stop(); more() }.buttonStyle(PreviewButton(main: false, onArt: true)) }
            }
            .lineLimit(1).fixedSize().padding(.top, 6)
        }
        .multilineTextAlignment(.leading)
        .padding(.trailing, 16)
        .frame(width: s.width, alignment: .leading)
        .offset(x: 0)
        .padding(.leading, s.at)
        .transition(.asymmetric(insertion: .modifier(active: Aside(away: true), identity: Aside(away: false)).animation(.easeOut(duration: 0.34).delay(0.24)),
                                removal: .modifier(active: Aside(away: true), identity: Aside(away: false)).animation(.easeOut(duration: 0.2))))
    }
}

/// Words that come from a little nearer the picture they belong to.
private struct Aside: ViewModifier {
    let away: Bool
    @Environment(\.layoutDirection) private var direction
    func body(content: Content) -> some View { content.opacity(away ? 0 : 1).offset(x: away ? (direction == .leftToRight ? -8 : 8) : 0) }
}

/// A blurred, darkened copy of a card's picture over all of the opened card, let through only past
/// the picture's far edge, so that has no hard end.
private struct SideWash: View {
    let art: String?
    let base: CGFloat
    let width: CGFloat
    let height: CGFloat
    @Environment(\.layoutDirection) private var direction

    var body: some View {
        let from = direction == .leftToRight ? UnitPoint(x: 0, y: 0.5) : UnitPoint(x: 1, y: 0.5), to = UnitPoint(x: 1 - from.x, y: 0.5)
        ZStack {
            Color(hex: 0x0c0c0e)
            // A blur thins out at its edge: the copy reaches past the card.
            CardPicture(art, width: width + 168, height: height + 168).frame(width: width + 168, height: height + 168)
                .saturation(1.5).brightness(0).colorMultiply(Color(white: 0.46)).blur(radius: 28)
        }
        .frame(width: width, height: height)
        .clipped()
        .mask(LinearGradient(stops: [.init(color: .clear, location: base * 0.58 / width), .init(color: .black, location: base * 0.96 / width)], startPoint: from, endPoint: to))
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// Play and the title's page at the far end of the lines under a wide card, on the page's own colour
/// so a long name dissolves under them.
struct UnderButtons: View {
    var play: (String, () -> Void)?
    let more: (String, () -> Void)
    @Environment(\.layoutDirection) private var direction

    var body: some View {
        // A narrow card in a language with long words: the second one is a sign.
        ViewThatFits(in: .horizontal) { row(signed: false); if play != nil { row(signed: true) } }
        .padding(.leading, 32).frame(height: 38)
        .background {
            let from = direction == .leftToRight ? UnitPoint(x: 0, y: 0.5) : UnitPoint(x: 1, y: 0.5)
            HStack(spacing: 0) { LinearGradient(colors: [Theme.canvas.opacity(0), Theme.canvas], startPoint: from, endPoint: UnitPoint(x: 1 - from.x, y: 0.5)).frame(width: 24); Theme.canvas }
        }
        .transition(.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.34).delay(0.24)), removal: .opacity.animation(.easeOut(duration: 0.2))))
    }

    private func row(signed: Bool) -> some View {
        HStack(spacing: 8) {
            if let play { Button(action: play.1) { Label(play.0, systemImage: "play.fill") }.buttonStyle(PreviewButton(main: true)) }
            Button(action: more.1) { if signed { Image(systemName: "info.circle").accessibilityLabel(more.0) } else { Text(more.0) } }.buttonStyle(PreviewButton(main: false)).help(signed ? more.0 : "")
        }
        .lineLimit(1).fixedSize()
    }
}

extension ContinueItem {
    /// "S2 E4 · The Long Night", "S1 E2 · 12m left", "in 2d 4h".
    func line(episode name: String?, now: Date) -> String {
        let place = season.flatMap { s in episode.map { tr("S{s} E{e}", ["s": s, "e": $0]) } }
        return [place, countdown(now: now) ?? (upNext == true ? tr("Up Next") : name ?? left)].compactMap { $0 }.joined(separator: " · ")
    }

    /// A tracker says how far, not how long.
    private var left: String? {
        guard durationMs > 0, from == nil else { return nil }
        let minutes = max(0, Int((Double(durationMs - offsetMs) / 60_000).rounded())), h = minutes / 60, m = minutes % 60
        if h == 0 { return tr("{m}m left", ["m": m]) }
        return m == 0 ? tr("{h}h left", ["h": h]) : tr("{h}h {m}m left", ["h": h, "m": m])
    }
}
