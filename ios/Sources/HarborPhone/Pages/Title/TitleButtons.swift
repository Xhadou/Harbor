import HarborKit
import SwiftUI

/// Under Play: Watchlist, Sources, Trailer and Download, each a picture over its word.
struct TitleButtons: View {
    let desk: TitleDesk
    @Binding var sheet: TitleSheet?
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var type

    /// Before the page has its title.
    static var room: some View { Color.clear.frame(height: 56) }

    private var kid: Bool { app.active?.kid == true }

    var body: some View {
        let shape = type.isAccessibilitySize ? AnyLayout(TwoAcross()) : AnyLayout(HStackLayout(alignment: .top, spacing: 0))
        shape {
            if !kid { watchlist }
            Button { desk.play(app, list: true) } label: { ActLabel(symbol: "list.bullet", words: tr("Sources")) }.disabled(desk.title.meta == nil && !desk.title.ref.isMovie)
            if desk.trailers?.isEmpty != true, !kid {
                Button { Task { if let id = await desk.pressTrailer(app).first { sheet = .trailer(id) } } } label: { ActLabel(symbol: "film", words: tr("Trailer"), busy: desk.seeksTrailer) }
                    .transition(.opacity)
            }
            if app.canDownload { DownloadButton(desk: desk) }
        }
        .buttonStyle(.sinks).padding(.horizontal, 12).frame(maxWidth: 560).frame(maxWidth: .infinity)
    }

    private var watchlist: some View {
        let t = desk.title.ref, saved = app.browse?.isSaved(t) == true
        return Button { app.save(t, !saved) } label: { ActLabel(symbol: saved ? "checkmark" : "plus", words: tr("Watchlist")) }
            .accessibilityLabel(saved ? tr("Remove from watchlist") : tr("Add to watchlist")).accessibilityAddTraits(saved ? .isSelected : [])
            .sensoryFeedback(.impact(weight: .light), trigger: saved)
    }
}

/// Two beside each other, as many lines as it takes, for text too large for four.
private struct TwoAcross: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = proposal.width ?? 320
        return CGSize(width: w, height: heights(w, subviews).reduce(0) { $0 + $1 + 14 })
    }

    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = b.minY
        for (line, h) in heights(b.width, subviews).enumerated() {
            for (i, v) in subviews.enumerated() where i / 2 == line {
                v.place(at: CGPoint(x: b.minX + b.width / 2 * CGFloat(i % 2), y: y), proposal: ProposedViewSize(width: b.width / 2, height: h))
            }
            y += h + 14
        }
    }

    private func heights(_ w: CGFloat, _ s: Subviews) -> [CGFloat] {
        stride(from: 0, to: s.count, by: 2).map { i in s[i..<min(i + 2, s.count)].map { $0.sizeThatFits(ProposedViewSize(width: w / 2, height: nil)).height }.max() ?? 0 }
    }
}

struct ActLabel: View {
    let symbol: String
    let words: String
    /// At work on what it was pressed for.
    var busy = false

    var body: some View {
        VStack(spacing: 7) {
            Image(systemName: symbol).font(.title3.weight(.medium)).frame(height: 26).contentTransition(.symbolEffect(.replace))
                .opacity(busy ? 0 : 1).overlay { if busy { ProgressView().transition(.opacity) } }
            Text(words).font(.caption).foregroundStyle(Theme.inkMuted).lineLimit(1).minimumScaleFactor(0.75).contentTransition(.opacity)
        }
        .foregroundStyle(Theme.ink).frame(maxWidth: .infinity, minHeight: 56).contentShape(.rect)
    }
}

/// A film's file, or a show's: the episode Play means, or its season.
struct DownloadButton: View {
    let desk: TitleDesk
    @Environment(AppModel.self) private var app

    /// What is out of a season and neither here nor on its way.
    static func left(of season: [Video], title: String, in items: [DownloadItem], now: Int = nowMs()) -> [Video] {
        let out = Set(season.last.map { EpisodeRules.upTo($0, in: season, now: now) } ?? [])
        return SeasonPack.pending(season.filter { out.contains(SeasonEpisode(season: $0.season, episode: $0.episode)) }, title: title, in: items)
    }

    var body: some View {
        let t = desk.title, video = t.opening?.episode
        if t.ref.isMovie {
            let press = DownloadPress(model: app, title: t.ref, videoId: t.meta?.id ?? t.ref.id)
            if let d = press.item { Menu { DownloadDeeds(item: d, press: press) } label: { DownloadLabel(item: d) } } else {
                Button { press.press() } label: { DownloadLabel(item: nil) }
            }
        } else {
            let press = video.map { DownloadPress(model: app, title: t.ref, videoId: $0.id, video: $0) }, season = desk.episodes.items(t).map(\.video)
            Menu {
                if let press, let video {
                    if let d = press.item { DownloadDeeds(item: d, press: press) } else { Button("\(EpisodeWords.number(video)) · \(video.label)", systemImage: "arrow.down") { press.press() } }
                }
                if !season.isEmpty {
                    let left = Self.left(of: season, title: t.ref.id, in: app.extras.downloads.items)
                    if left.isEmpty {
                        let comes = season.contains { app.extras.downloads.item(title: t.ref.id, video: $0.id)?.active == true }
                        Text(comes ? tr("Downloading") : tr("Season saved offline"))
                    } else {
                        Button(tr("Download this season"), systemImage: "square.stack.3d.down.right") { app.downloadSeason(t.ref, left) }
                    }
                }
            } label: { DownloadLabel(item: press?.item) }
            .disabled(video == nil && season.isEmpty)
        }
    }
}

struct DownloadLabel: View {
    let item: DownloadItem?

    var body: some View {
        switch item?.status {
        case .downloading: ActLabel(symbol: "arrow.down.circle.dotted", words: "\(Int((item?.ratio ?? 0) * 100))%").accessibilityLabel(tr("Downloading {pct}%", ["pct": Int((item?.ratio ?? 0) * 100)]))
        case .paused: ActLabel(symbol: "pause.circle", words: tr("Paused"))
        case .done: ActLabel(symbol: "checkmark.circle.fill", words: tr("Downloaded"))
        case .error, .interrupted: ActLabel(symbol: "arrow.clockwise", words: tr("Retry"))
        default: ActLabel(symbol: "arrow.down", words: tr("Download"))
        }
    }
}

/// What can be done with a file that is on its way or here.
struct DownloadDeeds: View {
    let item: DownloadItem
    let press: DownloadPress
    /// As `EpisodeDeedsMenu`'s.
    var leave: () -> Void = {}
    @Environment(AppModel.self) private var app

    var body: some View {
        let center = app.extras.downloads, can = center.can(item)
        if can.play { Button(tr("Play"), systemImage: "play") { leave(); center.play(item) } }
        if can.pause { Button(tr("Pause"), systemImage: "pause") { center.pause(item.id) } }
        if can.resume { Button(tr("Resume"), systemImage: "arrow.down") { center.resume(item.id) } }
        if item.status == .error || item.status == .interrupted { Button(tr("Retry download"), systemImage: "arrow.clockwise") { if !can.retry { leave() }; press.press() } }
        if can.cancel { Button(tr("Cancel download"), systemImage: "xmark", role: .destructive) { Task { try? await center.delete(item.id) } } } else if can.delete { Button(tr("Delete"), systemImage: "trash", role: .destructive) { Task { try? await center.delete(item.id) } } }
    }
}
