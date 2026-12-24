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

/// A few words on a corner of a poster.
struct CornerPill: View {
    let text: String
    var body: some View {
        Text(verbatim: text).font(.system(size: 12, weight: .bold)).monospacedDigit().foregroundStyle(.white).lineLimit(1)
            .padding(.horizontal, 8).frame(minWidth: 26).frame(height: 24).background(.black.opacity(0.66), in: .capsule).padding(8)
    }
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
    var corner: String?
    /// Takes it out of the list it is in, while it is the lifted one.
    var bin: CardBin.Does?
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
        // Words at the first corner leave no room beside them on a narrow card: the rest goes under.
        let low: CGFloat = width < 170 && (badge?.count ?? 0) > 4 ? 30 : 0
        VStack(alignment: .leading, spacing: 8) {
            PosterPicture(title: title, width: shut, height: height)
                .frame(width: width, height: height)
                .overlay {
                    if let preview { PreviewPicture(art: title.backdrop, previews: preview.previews, width: width, height: height).transition(.opacity) }
                }
                .background(Theme.elevated)
                .clipShape(.rect(cornerRadius: look.radius))
                .overlay(RoundedRectangle(cornerRadius: look.radius).strokeBorder(.white.opacity(0.06), lineWidth: 0.5))
                .overlay(alignment: .topLeading) {
                    if let badge { CornerPill(text: badge) }
                }
                .overlay(alignment: low > 0 ? .topLeading : .topTrailing) { if let corner { CornerPill(text: corner).padding(.top, low) } }
                .overlay {
                    // A card without words says what stands under others on its picture.
                    if let marks, preview == nil {
                        CardMarks(title: title, desk: marks, rules: look.rules, found: found ?? marks.found(title), numbered: badge != nil && low == 0, low: low,
                                  tick: watched && look.tick && !look.words, scores: look.words ? [] : marks.scores(title, found ?? marks.found(title), rules: look.rules))
                    }
                }
                .overlay(alignment: .topTrailing) { if let bin, lit { CardBin(does: bin).padding(8).transition(.opacity) } }
                .animation(Motion.quick, value: lit)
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
        // An open one says what it is in the hero's words: when, how long, what kind.
        let parts = (preview == nil ? [caption ?? title.releaseInfo, caption == nil ? score?.caption : nil]
            : [title.releaseInfo, title.runtime, title.genres.prefix(2).map { tr($0) }.joined(separator: ", ")]).compactMap { $0 }.filter { !$0.isEmpty }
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

/// A card's identity on a page: which row and which title, for focus and for where a title grows from.
struct CardID: Hashable {
    var row: String
    var item: String
    var key: String { "\(row)#\(item)" }
}
