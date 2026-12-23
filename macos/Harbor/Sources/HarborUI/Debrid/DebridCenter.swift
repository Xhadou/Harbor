import AppKit
import HarborEngine
import HarborKit
import Observation
import SwiftUI

/// The debrid services of the profile that is on, and what the lists of sources ask of them.
@MainActor
@Observable
final class DebridCenter {
    @ObservationIgnored private unowned let app: AppModel
    /// By the keys as they stood when something last asked; `current()` looks again.
    private(set) var desk = DebridDesk()
    @ObservationIgnored private var keys: [DebridSlug: String] = [:]
    /// The services that couldn't be asked what they hold, the last time a list was made.
    private(set) var troubles: [DebridDesk.Trouble] = []
    /// Torrents a service was told to fetch, and the one it is being told of.
    private(set) var queued: Set<String> = []
    private(set) var sending: String?
    /// The services' own failures in a row: two, and it is said that they are down.
    @ObservationIgnored var failures = 0

    init(app: AppModel) { self.app = app }

    func current() async -> DebridDesk {
        guard let profile = app.active?.syncId else { return DebridDesk() }
        var now: [DebridSlug: String] = [:]
        for slug in DebridSlug.allCases { now[slug] = await app.keyInUse(slug.keyField) }
        guard now != keys, app.active?.syncId == profile else { return desk }
        keys = now
        desk = DebridDesk(keys: now, http: app.outside)
        (troubles, queued, failures) = ([], [], 0)
        return desk
    }

    /// The addons' answer and what the services add to it, asked for side by side.
    func gather(_ asked: StreamChoices.Asked, _ addons: () async -> [AddonStream]) async -> ([AddonStream], SourceServices) {
        let desk = await current()
        guard !desk.isEmpty else { return (await addons(), SourceServices()) }
        async let mine = desk.libraries()
        let streams = await addons(), libraries = await mine
        let own = desk.slugs.flatMap { DebridLibrary.streams(libraries.entries[$0] ?? [], for: .init(asked)) }
        let holdings = await desk.holdings(of: own + streams, libraries)
        if desk === self.desk, troubles != libraries.troubles { withAnimation(Motion.quick) { troubles = libraries.troubles } }
        return (streams, SourceServices(slugs: desk.slugs, holdings: holdings, library: own))
    }

    var torrents: TorrentRules { TorrentRules(settings: app.settings) }

    /// Links asked for ahead, where the profile wants Play to be quick.
    func prepare(_ list: [ScoredStream], for r: SourcesRequest) {
        guard app.flag("instantPlaybackPreparation"), !desk.isEmpty else { return }
        let desk = desk, hint = r.hint
        Task { await desk.prepare(list.map(\.parsed), episode: hint) }
    }

    // MARK: Told to fetch

    func canQueue(_ s: ParsedStream) -> Bool {
        desk.fetcher != nil && s.stream.infoHash != nil && (s.stream.url ?? "").isEmpty && !SourceRoute.isHeld(s, by: desk.slugs)
    }

    func isQueued(_ s: ParsedStream) -> Bool { s.stream.infoHash.map { queued.contains($0.lowercased()) } ?? false }

    func queue(_ s: ParsedStream) {
        guard let service = desk.fetcher, let hash = s.stream.infoHash?.lowercased(), sending == nil, !queued.contains(hash) else { return }
        withAnimation(Motion.quick) { sending = hash }
        Task {
            var refused: String?
            do { try await service.queue(hash: hash) } catch { refused = (error as? DebridFailure)?.code ?? "error" }
            withAnimation(Motion.quick) { sending = nil; if refused == nil { queued.insert(hash) } }
            if let refused { app.say(tr(DebridWords.key(refused)), "exclamationmark.triangle") } else { app.say(tr("Queued on {provider}", ["provider": service.name]), "checkmark") }
        }
    }

    // MARK: A download

    /// A link for a torrent a service is to be asked for; nil where it comes from peers.
    func link(_ d: DownloadItem) async throws -> String? {
        let desk = await current(), s = StreamParser.parse(d.source.stream)
        guard case .services = SourceRoute.ofDownload(s, held: d.source.held == true, by: desk.slugs, torrents: torrents) else { return nil }
        do {
            return try await desk.link(s, episode: d.season.flatMap { s in d.episode.map { EpisodeHint(season: s, episode: $0) } }).link.url
        } catch let r as DebridDesk.Refused { throw Said(words: tr(DebridWords.key(r.code))) }
    }

    struct Said: LocalizedError {
        var words: String
        var errorDescription: String? { words }
    }
}

extension AppModel {
    /// The key the active profile uses for a service, from the vault itself: Settings needn't have been open.
    func keyInUse(_ field: String) async -> String? {
        guard let p = active else { return nil }
        let main = profiles.first(where: \.isPrimary)?.syncId ?? p.syncId
        return await vault.sealedSetting(await trackers.source(p.syncId, field) == "own" ? p.syncId : main, field)
    }
}

extension SourcesRequest {
    var hint: EpisodeHint? {
        guard !title.isMovie else { return nil }
        if let e = episode { return EpisodeHint(season: e.season, episode: e.episode) }
        return seasonEpisode(title.id, videoId).map { EpisodeHint(season: $0.season, episode: $0.episode) }
    }
}

// MARK: Opening one

extension SourceOpener {
    /// A torrent from a service that has it or can get it, or from peers; `peers` is told which it is.
    func open(_ torrent: TorrentSource, _ source: ParsedStream, for r: PlaybackRequest, attempt: SourceAttempt, highBitrate: Bool,
              peers: @MainActor (Bool) -> Void) async throws -> OpenedSource {
        let center = extras.debrids, desk = await center.current()
        let route = SourceRoute.of(source, by: desk.slugs, torrents: center.torrents)
        func shared() async throws -> OpenedSource {
            peers(true)
            return try await self.open(torrent, for: r, highBitrate: highBitrate)
        }
        switch route {
        case .peers: return try await shared()
        case .peersFirst:
            do { return try await shared() } catch is CancellationError { throw CancellationError() } catch { try Task.checkCancellation(); peers(false) }
        case .services: break
        }
        let hint = r.numbers.map { EpisodeHint(season: $0.season, episode: $0.episode) }
        if attempt != .first { await desk.forget(source, episode: hint) }
        do {
            let link = try await desk.link(source, episode: hint).link
            center.failures = 0
            guard attempt == .proxied || attempt == .repacked, let engine = extras.engine() else {
                return OpenedSource(url: link.url, highBitrate: highBitrate)
            }
            var ask = StreamProxy.Source(link.url, headers: [:])
            ask.transcode = attempt == .repacked
            let session = try await engine.proxy.open(ask)
            return OpenedSource(url: session.url, highBitrate: highBitrate, proxy: session)
        } catch let refused as DebridDesk.Refused {
            guard route == .services(orPeers: true) else { throw refused }
            return try await shared()
        }
    }
}

extension PlayerModel {
    /// No service gave a link. Their own trouble may pass in a moment, so the same is asked again a
    /// few times; twice in a row over, and they are said to be down (use-pick-handler.ts).
    func refused(_ r: DebridDesk.Refused, startMs: Int?) {
        log.notice("no service gave a link: \(r.code, privacy: .public)")
        if request.auto {
            if !tryAnother() { failure = SourceError(status: nil, host: nil, exhausted: true) }
            return
        }
        if r.isOutage, refusals < 4 {
            refusals += 1
            let wait = refusals
            waitForService(.milliseconds(1500 * wait)) { [weak self] in self?.open(attempt: .first, startMs: startMs) }
            return
        }
        refusals = 0
        guard let center = app?.extras.debrids else { return }
        center.failures = r.isOutage ? center.failures + 1 : 0
        var e = SourceError(status: nil, host: nil)
        e.detail = tr(DebridWords.key(r.code))
        e.down = center.failures >= 2
        failure = e
    }

    /// The link that plays, for "Copy stream link" and the browser; a torrent from peers has none.
    var streamLink: URL? {
        guard !kid, let s = request.source?.stream, opened?.torrent == nil else { return nil }
        return s.webAddress ?? (opened?.proxy == nil ? opened.flatMap { URL(string: $0.url) } : nil)
    }

    func notes(_ s: ParsedStream) -> [String] { app.map { sourceNotes(s, $0.extras.debrids) } ?? [] }

    var magnet: String? { kid ? nil : request.source.flatMap { TorrentSource($0.stream) }?.magnet }
}

/// Copy the link, open it in a browser: the player's More.
struct LinkRows: View {
    let model: PlayerModel

    var body: some View {
        if let link = model.streamLink {
            PanelRow(icon: "link", title: tr("Copy stream link"), ticks: false) { copy(link.absoluteString) }
        }
        if let magnet = model.magnet {
            PanelRow(icon: "link.badge.plus", title: tr("Copy magnet link"), ticks: false) { copy(magnet) }
        }
        if let link = model.streamLink {
            PanelRow(icon: "safari", title: tr("Open stream in browser"), ticks: false) { model.tools.closePanel(); NSWorkspace.shared.open(link) }
        }
    }

    private func copy(_ text: String) {
        Clipboard.copy(text)
        model.tools.closePanel()
        model.tools.tell(tr("Copied to clipboard"), for: 2)
    }
}

enum Clipboard {
    @MainActor static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}
