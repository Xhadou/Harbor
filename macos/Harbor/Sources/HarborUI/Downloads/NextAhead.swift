import HarborKit
import Observation
import SwiftUI

/// Saves the next episode while this one plays, from the same release (pre-download-next.tsx).
@MainActor
@Observable
final class NextAheadDesk {
    @ObservationIgnored private unowned let app: AppModel
    private(set) var on = false
    private(set) var tells = true
    private(set) var step = AheadStep.idle
    /// The episode `step` is about.
    private(set) var video: Video?
    @ObservationIgnored private var since = 0.0
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var ran = false

    init(app: AppModel) { self.app = app; read() }

    private func read() {
        on = app.flag("autoPreDownloadNextEpisode")
        tells = app.setting("autoPreDownloadNotifications")?.looseBool ?? true
        since = app.setting("autoPreDownloadNextEpisodeEnabledAt")?.looseDouble ?? 0
    }

    func item(_ player: PlayerModel) -> DownloadItem? {
        guard let video else { return nil }
        let title = player.request.title.id
        // One stopped by hand counts here, which the list of downloads otherwise leaves out.
        return app.extras.downloads.item(title: title, video: video.id) ?? app.extras.downloads.items.first { $0.titleId == title && $0.videoId == video.id }
    }

    /// Everything it goes by, looked at again: what plays, what is next, the switch, the download itself.
    func look(_ player: PlayerModel) {
        read()
        let next = player.canPrepareNext ? app.nextEpisode(after: player.request) : nil
        if next?.id != video?.id { stop(); video = next; ran = false }
        let d = item(player)
        guard on, let next, app.canDownload else { return stop() }
        if ran, d?.status == .done { ran = false; tell(player, tr("Next episode downloaded")) }
        if d?.active == true { ran = true }
        if AheadStep.isStopped(d, since: since) { stop(); return set(.stopped) }
        if step == .stopped { set(.idle) }
        guard d?.status != .done, d?.active != true, step == .idle else { return }
        // Wait until the film itself is up: its own source comes first.
        guard player.opened != nil else { return }
        set(.finding)
        work = Task { await find(next, player) }
    }

    func stop() {
        work?.cancel()
        work = nil
        if step != .idle { set(.idle) }
    }

    private func set(_ s: AheadStep) { if s != step { withAnimation(Motion.quick) { step = s } } }
    private func tell(_ player: PlayerModel, _ s: String) { if tells { player.tools.tell(s, for: 4) } }

    private func find(_ v: Video, _ player: PlayerModel) async {
        let r = player.request, mark = mark(r), app = app
        let ask = SourcesRequest(title: r.title, videoId: v.id, episode: v)
        let ranked: [ScoredStream]? = await withTaskGroup(of: [ScoredStream]?.self) { group in
            group.addTask { await app.sources(ask) }
            group.addTask { try? await Task.sleep(for: .seconds(45)); return nil }
            defer { group.cancelAll() }
            return await group.next() ?? nil
        }
        guard !Task.isCancelled else { return }
        func fail(_ why: String, _ said: String? = nil) { set(.failed(why)); tell(player, said ?? why) }
        guard let ranked else { return fail(tr("Could not find a source for the next episode."), tr("Next episode: no matching source found")) }
        guard let pick = ReleaseMark.pick(ranked, like: mark, season: v.season, episode: v.episode) else {
            return fail(mark?.names == true ? tr("No matching release found for the next episode.") : tr("No downloadable next-episode source is available."))
        }
        let desk = await app.extras.debrids.current(), torrents = app.extras.debrids.torrents, s = pick.parsed
        let peers = TorrentSource(s.stream) != nil && SourceRoute.ofDownload(s, held: SourceRoute.isHeld(s, by: desk.slugs), by: desk.slugs, torrents: torrents) == .peers
        if peers, let playing = player.opened?.torrent, playing.infoHash.lowercased() == s.stream.infoHash?.lowercased() {
            return fail(tr("Pre-download skipped to protect the currently playing torrent."))
        }
        set(.preparing)
        if TorrentSource(s.stream) != nil, !peers, (try? await desk.link(s, episode: EpisodeHint(season: v.season, episode: v.episode))) == nil {
            if !Task.isCancelled { fail(tr("Could not prepare the next-episode download.")) }
            return
        }
        guard !Task.isCancelled else { return }
        guard app.extras.downloads.add(r.title, video: v, videoId: v.id, source: s) != nil else { return fail(tr("Could not start the next-episode download.")) }
        ran = true
        set(.queued)
        tell(player, tr("Pre-downloading {episode}", ["episode": Self.name(v)]))
    }

    /// The release that plays; for a saved file the one it is of, else the title's last.
    private func mark(_ r: PlaybackRequest) -> ReleaseMark? {
        if let s = r.source { let m = ReleaseMark(s); if m.names { return m } }
        if r.source == nil, let m = app.extras.downloads.items.first(where: { $0.path == r.url })?.release, m.names { return m }
        guard let last = app.lastSource(r.title), last.bingeGroup != nil else { return nil }
        return ReleaseMark(bingeGroup: last.bingeGroup)
    }

    static func name(_ v: Video) -> String { "S\(v.season) · E\(v.episode < 10 ? "0" : "")\(v.episode)" }

    // MARK: The switches

    func toggle(_ player: PlayerModel) {
        let was = on
        app.change(was ? ["autoPreDownloadNextEpisode": false]
            : ["autoPreDownloadNextEpisode": true, "autoPreDownloadNextEpisodeEnabledAt": JSON(max(Double(nowMs()), since + 1))])
        tell(player, was ? tr("Automatic next-episode downloads turned off") : tr("Automatic next-episode downloads turned on"))
        withAnimation(Motion.quick) { look(player) }
    }

    func toggleTelling() {
        app.change("autoPreDownloadNotifications", .bool(!tells))
        withAnimation(Motion.quick) { read() }
    }

    func words(_ player: PlayerModel) -> (line: String, below: String?) {
        let d = item(player), done = d?.status == .done, active = d?.active == true
        let line: String
        if done { line = tr("Saved offline") } else if active { line = tr("Downloading") } else {
            switch step {
            case .finding: line = tr("Matching source")
            case .preparing: line = tr("Preparing download")
            case .failed: line = tr("No matching source")
            case .stopped: line = tr("Manually stopped for this episode")
            case .idle, .queued:
                if mark(player.request)?.names != true { line = tr("Select best available source automatically") }
                else { line = player.request.isRemote ? tr("Use same release as current playback") : tr("Using remembered online source") }
            }
        }
        guard on else { return (line, nil) }
        if case .failed(let why) = step { return (line, why) }
        if step == .stopped { return (line, tr("Toggle off and on to retry")) }
        if done { return (line, tr("Download completed")) }
        if active { return (line, tr("Download queued · {pct}%", ["pct": Int(((d?.ratio ?? 0) * 100).rounded())])) }
        if step == .finding { return (line, tr("Searching in the background")) }
        return (line, step == .preparing ? tr("Preparing in the background") : nil)
    }
}

extension PlayerModel {
    var canPrepareNext: Bool { !kid && !follows && !request.isLive && !request.title.isMovie }
}

/// Keeps the next episode coming while the player is up, whether its panel is open or not.
struct NextAheadWatch: View {
    let model: PlayerModel

    private struct Seen: Equatable { var video: String, up: Bool, status: DownloadItem.Status? }

    var body: some View {
        if let desk = model.app?.extras.ahead {
            Color.clear.allowsHitTesting(false)
                .onChange(of: Seen(video: model.request.videoId, up: model.opened != nil, status: desk.item(model)?.status), initial: true) { desk.look(model) }
                .onDisappear { desk.stop() }
        }
    }
}

/// Over the episodes in the player: the switch, and how the next one stands.
struct NextAheadRow: View {
    let model: PlayerModel

    var body: some View {
        if model.canPrepareNext, let desk = model.app?.extras.ahead, let next = desk.video {
            let words = desk.words(model)
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(tr("Auto pre-download next episode")).font(.system(size: 13, weight: .semibold)).lineLimit(2)
                    Text("\(NextAheadDesk.name(next)) · \(words.line)").font(Typeface.caption).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                    if let below = words.below { Text(below).font(Typeface.caption.monospacedDigit()).foregroundStyle(.white.opacity(0.6)).lineLimit(2).transition(.opacity) }
                }
                Spacer(minLength: 0)
                if desk.on {
                    IconChip(icon: desk.tells ? "bell" : "bell.slash", label: desk.tells ? tr("Turn off pre-download notifications") : tr("Turn on pre-download notifications")) { desk.toggleTelling() }.transition(.opacity)
                }
                WhiteSwitch(on: desk.on) { desk.toggle(model) }.accessibilityLabel(tr("Auto pre-download next episode"))
            }
            .padding(.horizontal, 16).padding(.bottom, 14)
            .animation(Motion.quick, value: words.below)
        }
    }
}
