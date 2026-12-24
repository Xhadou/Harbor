import HarborKit
import SwiftUI

/// An anime's seasons as posters, with the picture, the days and the story of the one that is chosen (season-explorer.tsx).
struct SeasonExplorer: View {
    let model: AppModel
    let title: TitleModel
    let desk: EpisodesModel
    let nav: CardNav
    let seasons: [EpisodesModel.GroupItem]
    let width: CGFloat
    let proxy: ScrollViewProxy
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.layoutDirection) private var direction

    @State private var settled = false

    static let row = "seasons"
    private var card: CGFloat { CGFloat(150).fitted.rounded() }

    var body: some View {
        let now = desk.group(title), at = seasons.first { $0.group == now } ?? seasons.first, beside = width >= 1180
        VStack(alignment: .leading, spacing: CardSizes.headGap) {
            RowHeading(title: tr("Seasons"))
            if beside {
                HStack(alignment: .top, spacing: 0) {
                    rail(now).frame(width: (width * 0.46).rounded())
                        // What goes on behind the panel fades out before it.
                        .mask { HStack(spacing: 0) { Rectangle(); LinearGradient(colors: [.black, .clear], startPoint: direction.start, endPoint: direction.end).frame(width: 40) }.padding(.vertical, -30) }
                    if let at { panel(at).padding(.trailing, Theme.pageInset) }
                }
            } else {
                rail(now)
                if let at { panel(at).padding(.horizontal, Theme.pageInset) }
            }
        }
        .task(id: "\(desk.ready) \(desk.shelfKind.rawValue)") { await desk.openShelf(title) }
        .task(id: "\(desk.ready) \(desk.shelfKind.rawValue) \(at?.number ?? -1)") { if let n = at?.number { await desk.tell(n, title) } }
    }

    private func rail(_ now: EpisodesModel.Group) -> some View {
        Strip(row: Self.row, items: seasons, nav: nav, cell: card, height: card * 1.5 + 10 + CardSizes.words + 20, spacing: 16) { s, _ in desk.pick(s.group, title) } card: { s, _, lit in
            let on = s.group == now
            VStack(alignment: .leading, spacing: 10) {
                SeasonPoster(url: s.number.flatMap { desk.look($0, title).poster }, width: card, dim: !on && !lit)
                    .lift(lit, width: card)
                VStack(alignment: .leading, spacing: 3) {
                    Text(s.name).font(Typeface.cardTitle).foregroundStyle(Theme.ink).opacity(on || lit ? 1 : 0.7)
                    if let p = s.pill { Text(p).font(Typeface.small).foregroundStyle(Theme.inkMuted) }
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 6) {
                            Text(episodeCount(s.count)).font(Typeface.small).foregroundStyle(Theme.inkSubtle)
                            if let t = s.tag { EpisodeTag(t) }
                        }
                        if let t = s.tag { EpisodeTag(t) }
                    }
                }
                .lineLimit(1)
                .belowLift(lit, width: card, height: card * 1.5)
            }
            .frame(width: card, alignment: .leading)
            .animation(Motion.quick, value: on)
            .accessibilityElement(children: .combine).accessibilityAddTraits(on ? .isSelected : [])
        }
        .task(id: "\(seasons.count) \(now)") {
            guard let i = seasons.firstIndex(where: { $0.group == now }) else { return }
            // Once its cards are there; the first two are in view anyway.
            if !settled { guard i > 1 else { return settled = true }; try? await Task.sleep(for: .milliseconds(260)); settled = true }
            withAnimation(Motion.pick(Motion.open, reduce: reduceMotion)) { proxy.scrollTo(CardID(row: Self.row, item: seasons[i].id).key) }
        }
    }

    private func panel(_ s: EpisodesModel.GroupItem) -> some View {
        let n = s.number ?? 0, look = desk.look(n, title), tall = CGFloat(300).fitted, small = width < 820
        let by: CGFloat = 18 * desk.way * (direction == .rightToLeft ? -1 : 1)
        return ZStack {
            HStack(alignment: .top, spacing: 22) {
                if !small { SeasonPoster(url: look.poster, width: CGFloat(150).fitted.rounded()) }
                VStack(alignment: .leading, spacing: 12) {
                    FlowLine(spacing: 10) {
                        Text(s.name).font(.system(size: 22, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(2)
                        if let p = s.pill { EpisodeTag(p) }
                        if let t = s.tag { EpisodeTag(t) }
                    }
                    FlowLine(spacing: 16) {
                        Label(episodeCount(s.count), systemImage: "film")
                        if let d = EpisodeText.months(s.from, s.to, runs: s.from != nil && desk.runs(s)) { Label(d, systemImage: "calendar") }
                    }
                    .labelStyle(.titleAndIcon).font(Typeface.body).foregroundStyle(Theme.inkMuted)
                    SeasonWords(words: desk.story(n), waits: desk.telling == n)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(CGFloat(24).fitted)
            .frame(maxWidth: .infinity, minHeight: tall, alignment: .topLeading)
            .background { SeasonBackdrop(url: look.backdrop ?? title.ref.backdrop, height: tall) }
            .id(n)
            .transition(reduceMotion ? .opacity : .asymmetric(insertion: .offset(x: by).combined(with: .opacity), removal: .offset(x: -by).combined(with: .opacity)))
        }
        .background(Theme.fillWell)
        .clipShape(.rect(cornerRadius: Theme.panelRadius))
    }
}

private struct SeasonPoster: View {
    let url: String?
    let width: CGFloat
    var dim = false

    var body: some View {
        CardPicture(url, width: width, height: width * 1.5)
            .frame(width: width, height: width * 1.5)
            .overlay { Theme.canvas.opacity(dim ? 0.5 : 0) }
            .background { ZStack { Theme.raised; Image(systemName: "film").font(.system(size: 22)).foregroundStyle(Theme.inkSubtle) } }
            .clipShape(.rect(cornerRadius: Theme.cardRadius))
    }
}

/// On the far side of the words, gone before it reaches them.
private struct SeasonBackdrop: View {
    let url: String?
    let height: CGFloat
    @Environment(\.layoutDirection) private var direction

    var body: some View {
        GeometryReader { g in
            RemoteImage(url, width: g.size.width * 0.75, height: g.size.height)
                .frame(width: g.size.width * 0.75, height: g.size.height).clipped()
                .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black.opacity(0.35), location: 0.5), .init(color: .black, location: 1)], startPoint: direction.start, endPoint: direction.end))
                .opacity(0.5)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .accessibilityHidden(true)
    }
}

private struct SeasonWords: View {
    let words: String?
    let waits: Bool
    @State private var open = false
    @State private var heights = [CGFloat](repeating: 0, count: 2)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let words {
                let long = heights[1] > heights[0] + 1
                VStack(alignment: .leading, spacing: 10) {
                    text(words).lineLimit(open ? nil : 6)
                        .background(alignment: .top) {
                            ZStack(alignment: .top) {
                                text(words).lineLimit(6).fixedSize(horizontal: false, vertical: true).onGeometryChange(for: CGFloat.self) { $0.size.height } action: { heights[0] = $0 }
                                text(words).fixedSize(horizontal: false, vertical: true).onGeometryChange(for: CGFloat.self) { $0.size.height } action: { heights[1] = $0 }
                            }
                            .hidden()
                        }
                    if long {
                        Button(open ? tr("Show less") : tr("Show more")) { withAnimation(Motion.pick(Motion.open, reduce: reduceMotion)) { open.toggle() } }
                            .buttonStyle(.plain).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink)
                    }
                }
                .transition(.opacity)
            } else if waits {
                VStack(alignment: .leading, spacing: 9) {
                    ForEach([1, 0.94, 0.7], id: \.self) { w in
                        Capsule().fill(Theme.fill).frame(maxWidth: .infinity).frame(height: 9).scaleEffect(x: w, anchor: .leading)
                    }
                }
                .frame(maxWidth: 460).padding(.top, 4).transition(.opacity)
            } else {
                Text(tr("No season synopsis available.")).font(Typeface.body).foregroundStyle(Theme.inkSubtle).transition(.opacity)
            }
        }
    }

    private func text(_ s: String) -> some View {
        Text(s).font(.system(size: 14)).foregroundStyle(Theme.ink.opacity(0.86)).lineSpacing(3).frame(maxWidth: 620, alignment: .leading)
    }
}

/// A gradient's own ends don't turn with the page.
private extension LayoutDirection {
    var start: UnitPoint { self == .rightToLeft ? .trailing : .leading }
    var end: UnitPoint { self == .rightToLeft ? .leading : .trailing }
}
