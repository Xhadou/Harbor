import HarborKit
import SwiftUI

/// The lift a pointed-at or focused card gets (index.css .mac-lift): it grows by 18 points of width
/// and casts a deeper shadow. No shine, no sweep, no border.
struct Lift: ViewModifier {
    let on: Bool
    let width: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .scaleEffect(on && !reduceMotion ? 1 + 18 / max(width, 1) : 1, anchor: .center)
            // Only the lifted one casts a shadow: on the page's near-black one at rest can't be seen, and
            // blurring one for every picture held the window server up while scrolling.
            .shadow(color: .black.opacity(on ? 0.75 : 0), radius: on ? 15 : 4, y: on ? 14 : 2)
            .animation(on ? Motion.liftIn : Motion.liftOut, value: on)
            .zIndex(on ? 1 : 0)
    }
}

extension View {
    func lift(_ on: Bool, width: CGFloat) -> some View { modifier(Lift(on: on, width: width)) }
    /// Moves the words under a lifted picture down by as much as the picture grew, so the
    /// picture never covers them.
    func belowLift(_ on: Bool, width: CGFloat, height: CGFloat) -> some View { modifier(BelowLift(on: on, width: width, height: height)) }
}

struct BelowLift: ViewModifier {
    let on: Bool
    let width: CGFloat
    let height: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .offset(y: on && !reduceMotion ? height * 18 / max(width, 1) / 2 : 0)
            .animation(on ? Motion.liftIn : Motion.liftOut, value: on)
    }
}

/// Where each card sits in the window, so a title can grow out of the one pressed. Written as the
/// cards move and read only on a press, so keeping it up to date redraws nothing.
@MainActor
final class FrameBook {
    private var frames: [String: CGRect] = [:]
    func set(_ key: String, _ rect: CGRect) { frames[key] = rect }
    subscript(_ key: String) -> CGRect? { frames[key] }
}

/// A poster with its title and caption under it (pick-card.tsx).
struct PosterCard: View {
    let title: TitleRef
    let width: CGFloat
    let lit: Bool
    var watched = false
    /// Said under the name in place of the year and rating.
    var caption: String?
    /// Its place in a list, on the picture.
    var badge: String?
    /// Open into its wide picture and trailer.
    var preview: Opened?
    @Environment(\.cardLook) private var look
    @Environment(\.cardDesk) private var desk
    @State private var found: CardDesk.Found?

    /// Its badges; none on what isn't a title, or for a child.
    private var marks: CardDesk? { desk.flatMap { !$0.silent && (title.type == "movie" || title.type == "series") ? $0 : nil } }

    struct Opened {
        let previews: CardPreviews
        let width: CGFloat
        init(_ previews: CardPreviews, width: CGFloat) { self.previews = previews; self.width = width }
    }

    var body: some View {
        let height = width * 1.5, shut = width, width = preview?.width ?? width
        let marks = marks, score = marks?.score(title, found ?? marks?.found(title), rules: look.rules)
        VStack(alignment: .leading, spacing: 8) {
            PosterPicture(title: title, width: shut, height: height)
                .frame(width: width, height: height)
                .overlay {
                    if let preview { PreviewPicture(title: title, previews: preview.previews, width: width, height: height).transition(.opacity) }
                }
                .background(Theme.elevated)
                .clipShape(.rect(cornerRadius: look.radius))
                .overlay(RoundedRectangle(cornerRadius: look.radius).strokeBorder(.white.opacity(0.06), lineWidth: 0.5))
                .overlay(alignment: .topLeading) {
                    if let badge {
                        Text(verbatim: badge).font(.system(size: 12, weight: .bold)).monospacedDigit().foregroundStyle(.white)
                            .padding(.horizontal, 8).frame(minWidth: 26).frame(height: 24).background(.black.opacity(0.66), in: .capsule).padding(8)
                    }
                }
                .overlay {
                    // A card without words says what stands under others on its picture.
                    if let marks, preview == nil {
                        CardMarks(title: title, desk: marks, rules: look.rules, found: found ?? marks.found(title), numbered: badge != nil,
                                  tick: watched && look.tick && !look.words, score: look.words ? nil : score)
                    }
                }
                .lift(lit, width: width)
            if look.words {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title.name)
                            .font(.system(size: 15 * look.titleScale, weight: .medium))
                            .foregroundStyle(Theme.ink).opacity(lit ? 1 : 0.92)
                            .lineLimit(1)
                        words(score)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if let preview { PreviewButtons(title: title, previews: preview.previews).padding(.top, 2).transition(.opacity) }
                }
                .frame(width: width, height: look.wordsHeight, alignment: .topLeading)
                .belowLift(lit, width: width, height: height)
            }
        }
        .overlay(alignment: .bottomLeading) {
            if let preview, !look.words { PreviewButtons(title: title, previews: preview.previews).padding(12).transition(.opacity) }
        }
        .learns(title, from: marks) { found = $0 }
    }

    @ViewBuilder private func words(_ score: CardScore?) -> some View {
        let genres = preview == nil ? nil : title.genres.prefix(2).map { tr($0) }.joined(separator: ", ")
        let parts = [caption ?? title.releaseInfo, caption == nil ? score?.caption : nil, genres].compactMap { $0 }.filter { !$0.isEmpty }
        let watched = watched && look.tick
        if watched || !parts.isEmpty {
            Group {
                // On a narrow card the year goes before the word does.
                if watched { ViewThatFits(in: .horizontal) { seen(parts); seen(Array(parts.prefix(1))); seen([]) } } else { Text(parts.joined(separator: " · ")) }
            }
            .font(Typeface.cardCaption)
            .foregroundStyle(Theme.inkSubtle)
            .lineLimit(1)
        }
    }

    private func seen(_ parts: [String]) -> some View {
        HStack(spacing: 4) {
            Image(systemName: "checkmark").font(.system(size: 10, weight: .bold))
            Text(tr("Watched"))
            if !parts.isEmpty { Text("·"); Text(parts.joined(separator: " · ")) }
        }
    }
}

/// A Continue Watching card: the title's backdrop, a thin progress line, and where it was left (continue-card.tsx).
struct ContinueCard: View {
    let item: ContinueItem
    /// The frame it was left at, or the episode's still; the title's own picture without one.
    var picture: String?
    let width: CGFloat
    let lit: Bool
    /// Takes it off the row.
    var remove: (() -> Void)?
    @Environment(\.cardLook) private var look

    var body: some View {
        let height = width * 9 / 16
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .bottom) {
                CardPicture(picture ?? item.title.backdrop, width: width, height: height)
                    .frame(width: width, height: height)
                    .background(Theme.elevated)
                LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .center, endPoint: .bottom)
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
            }
            .overlay(alignment: .topTrailing) {
                if let remove, lit {
                    CardCross(label: tr("Remove from Continue Watching"), action: remove)
                    .padding(8)
                    .transition(.opacity)
                }
            }
            .overlay(alignment: .topLeading) { if let from = item.from.flatMap(Tracker.init(rawValue:)) { TrackerCorner(tracker: from) } }
            .animation(Motion.quick, value: lit)
            .frame(width: width, height: height)
            .clipShape(.rect(cornerRadius: Theme.cardRadius))
            .lift(lit, width: width)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title.name).font(.system(size: 15 * look.titleScale, weight: .medium)).foregroundStyle(Theme.ink).lineLimit(1)
                TimelineView(.everyMinute) { t in
                    Text(caption(t.date)).font(Typeface.cardCaption).foregroundStyle(Theme.inkSubtle).lineLimit(1)
                }
            }
            .frame(width: width, alignment: .leading)
            .belowLift(lit, width: width, height: height)
        }
    }

    /// "S1 E2 · 12m left".
    private func caption(_ now: Date) -> String {
        let leftMs = max(0, item.durationMs - item.offsetMs)
        let minutes = Int((Double(leftMs) / 60_000).rounded(.up))
        // The next episode, not begun yet.
        let episode = item.season.flatMap { s in item.episode.map { tr("S{s} E{e}", ["s": s, "e": $0]) } }
        if let count = item.countdown(now: now) { return [episode, count].compactMap { $0 }.joined(separator: " · ") }
        if item.upNext == true, let episode { return "\(episode) · \(tr("Up Next"))" }
        if item.durationMs == 0, let episode { return episode }
        let left = minutes >= 60
            ? tr("{h}h {m}m left", ["h": minutes / 60, "m": minutes % 60])
            : tr("{m}m left", ["m": minutes])
        if let s = item.season, let e = item.episode { return tr("S{s} E{e}", ["s": s, "e": e]) + " · \(left)" }
        return left
    }
}

/// A card's identity on a page: which row and which title, for focus and for where a title grows from.
struct CardID: Hashable {
    var row: String
    var item: String
    var key: String { "\(row)#\(item)" }
}
