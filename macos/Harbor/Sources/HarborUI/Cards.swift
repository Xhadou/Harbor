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
    @Environment(\.cardLook) private var look

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            PosterPicture(title: title, width: width, height: width * 1.5)
                .frame(width: width, height: width * 1.5)
                .background(Theme.elevated)
                .clipShape(.rect(cornerRadius: Theme.cardRadius))
                .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius).strokeBorder(.white.opacity(0.06), lineWidth: 0.5))
                .overlay(alignment: .topLeading) {
                    if let badge {
                        Text(verbatim: badge).font(.system(size: 12, weight: .bold)).monospacedDigit().foregroundStyle(.white)
                            .padding(.horizontal, 8).frame(minWidth: 26).frame(height: 24).background(.black.opacity(0.66), in: .capsule).padding(8)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    // A card without words says it with the tick alone.
                    if watched, look.tick, !look.words {
                        Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                            .frame(width: 24, height: 24).background(.black.opacity(0.6), in: .circle).padding(8)
                    }
                }
                .lift(lit, width: width)
            if look.words {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title.name)
                        .font(.system(size: 15 * look.titleScale, weight: .medium))
                        .foregroundStyle(Theme.ink).opacity(lit ? 1 : 0.92)
                        .lineLimit(1)
                    words
                }
                .frame(width: width, height: look.wordsHeight, alignment: .topLeading)
                .belowLift(lit, width: width, height: width * 1.5)
            }
        }
    }

    @ViewBuilder private var words: some View {
        // Only an IMDb title's score is IMDb's.
        let score = title.imdbRating.flatMap { $0.isEmpty || $0 == "0.0" ? nil : title.id.hasPrefix("tt") ? "IMDb \($0)" : "★ \($0)" }
        let parts = (caption.map { [$0] } ?? [title.releaseInfo, score].compactMap { $0 }).filter { !$0.isEmpty }
        let watched = watched && look.tick
        if watched || !parts.isEmpty {
            HStack(spacing: 4) {
                if watched {
                    Image(systemName: "checkmark").font(.system(size: 10, weight: .bold))
                    Text(tr("Watched"))
                    if !parts.isEmpty { Text("·") }
                }
                Text(parts.joined(separator: " · "))
            }
            .font(Typeface.cardCaption)
            .foregroundStyle(Theme.inkSubtle)
            .lineLimit(1)
        }
    }
}

/// A Continue Watching card: the title's backdrop, a thin progress line, and where it was left (continue-card.tsx).
struct ContinueCard: View {
    let item: ContinueItem
    let width: CGFloat
    let lit: Bool
    /// Takes it off the row.
    var remove: (() -> Void)?
    @Environment(\.cardLook) private var look

    var body: some View {
        let height = width * 9 / 16
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .bottom) {
                CardPicture(item.title.backdrop, width: width, height: height)
                    .frame(width: width, height: height)
                    .background(Theme.elevated)
                LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .center, endPoint: .bottom)
                HStack(alignment: .bottom) {
                    Capsule().fill(.white.opacity(0.28))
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
                    Button(action: remove) {
                        Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                            .frame(width: 26, height: 26).background(.black.opacity(0.6), in: .circle).contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help(tr("Remove from Continue Watching")).accessibilityLabel(tr("Remove from Continue Watching"))
                    .padding(8)
                    .transition(.opacity)
                }
            }
            .animation(Motion.quick, value: lit)
            .frame(width: width, height: height)
            .clipShape(.rect(cornerRadius: Theme.cardRadius))
            .lift(lit, width: width)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title.name).font(.system(size: 15 * look.titleScale, weight: .medium)).foregroundStyle(Theme.ink).lineLimit(1)
                Text(caption).font(Typeface.cardCaption).foregroundStyle(Theme.inkSubtle).lineLimit(1)
            }
            .frame(width: width, alignment: .leading)
            .belowLift(lit, width: width, height: height)
        }
    }

    /// "S1 E2 · 12m left".
    private var caption: String {
        let leftMs = max(0, item.durationMs - item.offsetMs)
        let minutes = Int((Double(leftMs) / 60_000).rounded(.up))
        // The next episode, not begun yet.
        if item.durationMs == 0, let s = item.season, let e = item.episode { return tr("S{s} E{e}", ["s": s, "e": e]) }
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
