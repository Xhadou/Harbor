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
            .shadow(color: .black.opacity(on ? 0.75 : 0.4), radius: on ? 15 : 4, y: on ? 14 : 2)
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
    @Environment(\.cardLook) private var look

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            RemoteImage(title.poster, width: width, height: width * 1.5)
                .frame(width: width, height: width * 1.5)
                .background(Theme.elevated)
                .clipShape(.rect(cornerRadius: Theme.cardRadius))
                .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius).strokeBorder(.white.opacity(0.06), lineWidth: 0.5).blendMode(.plusLighter))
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
                        .foregroundStyle(lit ? Theme.ink : Theme.ink.opacity(0.92))
                        .lineLimit(1)
                    caption
                }
                .frame(width: width, alignment: .leading)
                .belowLift(lit, width: width, height: width * 1.5)
            }
        }
    }

    @ViewBuilder private var caption: some View {
        let parts = [title.releaseInfo, title.imdbRating.flatMap { $0.isEmpty ? nil : "IMDb \($0)" }].compactMap { $0 }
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
    @Environment(\.cardLook) private var look

    var body: some View {
        let height = width * 9 / 16
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .bottom) {
                RemoteImage(item.title.backdrop, width: width, height: height)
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

/// One row: its name, then its cards side by side, sized from the window (row.tsx).
struct ShelfRowView<Item: Identifiable, Card: View>: View {
    let rowId: String
    let title: String
    var addon: String?
    let items: [Item]
    let cell: CGFloat
    let focus: CardID?
    let frames: FrameBook
    let onHover: (CardID?) -> Void
    let onPress: (Item, CardID) -> Void
    @ViewBuilder let card: (Item, Bool) -> Card
    @Environment(\.cardLook) private var look

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title).font(.system(size: 17 * look.rowScale, weight: .semibold)).foregroundStyle(Theme.ink)
                if let label = addonLabel(title: title, addon: addon) {
                    Text(label).font(Typeface.small).foregroundStyle(Theme.inkSubtle)
                }
            }
            .padding(.leading, Theme.pageInset)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: Theme.rowGap) {
                    ForEach(items) { item in
                        let id = CardID(row: rowId, item: "\(item.id)")
                        Button { onPress(item, id) } label: { card(item, focus == id) }
                            .buttonStyle(.plain)
                            .onHover { onHover($0 ? id : nil) }
                            .id(id.key)
                            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frames.set(id.key, $0) }
                    }
                }
                .padding(.horizontal, Theme.pageInset)
                .padding(.vertical, 18)
            }
            .scrollIndicators(.never)
            .scrollClipDisabled()
            .padding(.vertical, -18)
        }
    }
}
