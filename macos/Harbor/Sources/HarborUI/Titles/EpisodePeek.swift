import HarborKit
import SwiftUI

/// The card of the strip or the grid that the pointer rests on, opened larger over its place (episode-grid-card.tsx).
@MainActor
@Observable
final class EpisodePeek {
    struct Open: Equatable { var item: EpisodeItem; var rect: CGRect }
    private(set) var open: Open?
    @ObservationIgnored private var waiting: Task<Void, Never>?

    /// `place` answers where the card is, or nil where it isn't pointed at after all.
    func enter(_ item: EpisodeItem, place: @escaping () -> CGRect?) {
        waiting?.cancel()
        guard open?.item.id != item.id else { return }
        waiting = Task { [weak self] in
            guard (try? await Task.sleep(for: .milliseconds(self?.open == nil ? 220 : 120))) != nil, let self, let rect = place(), rect.width > 0 else { return }
            withAnimation(Motion.pick(Self.opening, reduce: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)) { open = Open(item: item, rect: rect) }
        }
    }

    /// Whether the pointer is on the larger one: the card under it hears that the pointer left, in no sure order.
    @ObservationIgnored private var over = false
    func over(_ on: Bool) {
        over = on
        if on { waiting?.cancel() } else { leave() }
    }

    func leave() {
        if over, open != nil { return }
        waiting?.cancel()
        guard open != nil else { return }
        waiting = Task { [weak self] in if (try? await Task.sleep(for: .milliseconds(120))) != nil { self?.close() } }
    }

    func close() {
        waiting?.cancel()
        over = false
        if open != nil { withAnimation(Motion.pick(Self.shutting, reduce: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)) { open = nil } }
    }

    private static let opening = Animation.timingCurve(0.3, 0, 0.1, 1, duration: 0.34)
    private static let shutting = Animation.timingCurve(0.3, 0, 0.1, 1, duration: 0.26)
}

/// Holds the open card over the episodes, inside the window.
struct EpisodePeekLayer: View {
    let model: AppModel
    let title: TitleModel
    let peek: EpisodePeek
    /// The page's height, from the top of the window.
    let page: CGFloat
    let deeds: (EpisodeItem) -> EpisodeDeeds
    @Environment(\.layoutDirection) private var direction
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var tall: CGFloat = 420

    var body: some View {
        GeometryReader { g in
            if let open = peek.open {
                let at = g.frame(in: .global), wide = max(open.rect.width + 24, 300)
                let x = min(max(open.rect.midX - wide / 2 - at.minX, 8), at.width - wide - 8)
                let y = min(open.rect.minY - 12, max(page - tall - 12, 60)) - at.minY
                PeekCard(model: model, title: title, item: open.item, width: wide, deeds: deeds(open.item), close: peek.close)
                    .environment(\.layoutDirection, direction)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tall = $0 }
                    .onHover { peek.over($0) }
                    .offset(x: x, y: y)
                    .frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
                    .id(open.item.id)
                    .transition(reduceMotion ? .opacity : .scale(scale: open.rect.width / wide, anchor: UnitPoint(x: (open.rect.midX - at.minX) / max(g.size.width, 1), y: (open.rect.minY - at.minY + open.rect.width * 0.28) / max(g.size.height, 1))).combined(with: .opacity))
                    // What it stood over has moved on.
                    .onChange(of: at.origin) { peek.close() }
            }
        }
        .environment(\.layoutDirection, .leftToRight)
    }
}

private struct PeekCard: View {
    let model: AppModel
    let title: TitleModel
    let item: EpisodeItem
    let width: CGFloat
    let deeds: EpisodeDeeds
    let close: () -> Void
    @State private var story: CGFloat = 0

    var body: some View {
        let v = item.video, seen = title.watched.contains(v.key), clock = model.browse?.browsing.clock ?? BrowseClock(), ahead = EpisodeDates.isUpcoming(v.released, clock)
        VStack(alignment: .leading, spacing: 0) {
            Button { go(deeds.play) } label: {
                EpisodeStill(model: model, title: title, item: item, size: CGSize(width: width, height: (width * 9 / 16).rounded()), lit: true, hides: false, minutes: true, dims: seen, corners: 0).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            VStack(alignment: .leading, spacing: 6) {
                Text(title.ref.name).font(.system(size: 10.5, weight: .semibold)).textCase(.uppercase).tracking(1.1).foregroundStyle(Theme.inkSubtle).lineLimit(1)
                HStack(spacing: 7) {
                    Text(v.label).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(2)
                    if item.filler { EpisodeTag(tr("Filler")) }
                    Spacer(minLength: 0)
                    if let r = deeds.reviews { EpisodeAside(symbol: "text.bubble", label: tr("Episode reviews"), size: 30) { go(r) }.padding(.vertical, -6) }
                }
                HStack(spacing: 6) {
                    Text(verbatim: "S\(v.season) · E\(v.episode)").foregroundStyle(Theme.inkMuted).fontWeight(.semibold)
                    if let d = EpisodeText.date(v.released) { Text(verbatim: "·"); Image(systemName: "calendar").font(.system(size: 10.5)); Text(d) }
                    if ahead { Text(verbatim: "·"); EpisodeCountdown(date: v.released, clock: clock).foregroundStyle(Theme.ink.opacity(0.86)) }
                }
                .font(Typeface.small).foregroundStyle(Theme.inkSubtle).lineLimit(1)
                if let words = EpisodeText.seen(item, title) { Text(words).font(Typeface.small).foregroundStyle(Theme.inkMuted) }
                if model.flag("showEpisodeDescription"), let o = v.overview, !o.isEmpty {
                    ScrollView(.vertical) {
                        Text(o).font(.system(size: 13)).foregroundStyle(Theme.inkMuted).lineSpacing(2).frame(maxWidth: .infinity, alignment: .leading)
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { story = $0 }
                    }
                    .frame(height: min(story, 112)).scrollBounceBehavior(.basedOnSize).padding(.top, 2)
                }
                HStack(spacing: 8) {
                    Button { go(deeds.play) } label: {
                        Label(ahead ? tr("Upcoming") : seen ? tr("Watch again") : title.part(item) != nil ? tr("Resume") : tr("Play"), systemImage: ahead ? "calendar.badge.clock" : seen ? "arrow.counterclockwise" : "play.fill").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(PreviewButton(main: !ahead))
                    .help(ahead ? tr("Not officially released yet. Click to search anyway in case of an early release.") : "")
                    DownloadButton(model: model, title: title.ref, videoId: v.id, video: v, size: 32)
                    if let d = deeds.details { EpisodeAside(symbol: "info.circle", label: tr("Episode details"), size: 32) { go(d) } }
                }
                .padding(.top, 6)
            }
            .padding(14)
        }
        .frame(width: width)
        .background(Theme.elevated)
        .clipShape(.rect(cornerRadius: Theme.panelRadius))
        .shadow(color: .black.opacity(0.7), radius: 26, y: 16)
    }

    private func go(_ act: () -> Void) { close(); act() }
}
