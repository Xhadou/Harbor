import HarborKit
import SwiftUI

/// A season saved from one torrent that holds it, or an episode at a time where there is none
/// (season-download.ts, play-picker.tsx).
@MainActor
@Observable
final class SeasonDownload {
    @ObservationIgnored private let app: AppModel
    @ObservationIgnored let request: SourcesRequest
    private(set) var packs: [ScoredStream]?
    /// There were sources, but of single episodes only.
    private(set) var others = false
    private(set) var loading = false
    /// The pack being taken apart, and those that were.
    private(set) var working: ParsedStream?
    private(set) var taken: Set<ParsedStream> = []
    private(set) var note: String?
    private(set) var each = false
    @ObservationIgnored private var work: Task<Void, Never>?

    init(app: AppModel, request: SourcesRequest) { self.app = app; self.request = request }

    var number: Int? { request.season.first?.season }

    func load() async {
        guard !loading else { return }
        withAnimation(Motion.quick) { loading = true }
        let all = await app.sources(request)
        guard !Task.isCancelled else { loading = false; return }
        withAnimation(Motion.quick) {
            loading = false
            packs = all.filter { SeasonPack.isPack($0.parsed, season: number) }
            others = !all.isEmpty
        }
    }

    func stop() { work?.cancel() }

    private func say(_ s: String?) { withAnimation(Motion.quick) { note = s } }

    private var left: [Video] {
        SeasonPack.pending(request.season, title: request.title.id, in: app.extras.downloads.items) { FileManager.default.fileExists(atPath: $0.path) }
    }

    func take(_ s: ParsedStream) {
        guard working == nil, !each, !taken.contains(s) else { return }
        let episodes = left
        guard !episodes.isEmpty else { return say(tr("These episodes are already downloading.")) }
        withAnimation(Motion.quick) { working = s; note = nil }
        work = Task {
            let r = await fetch(s, episodes)
            guard !Task.isCancelled else { return }
            withAnimation(Motion.quick) {
                working = nil
                if r.queued > 0 { taken.insert(s) }
                note = r.queued == 0 ? tr("No downloadable episode files were found in this season package. Pick another package.")
                    : r.failed > 0 ? tr("Queued {queued} of {total} episodes. Harbor could not match every episode in this package.", ["queued": r.queued, "total": r.total])
                    : tr("Queued {queued} of {total} episodes.", ["queued": r.queued, "total": r.total])
            }
        }
    }

    private func fetch(_ s: ParsedStream, _ episodes: [Video]) async -> SeasonResult {
        var r = SeasonResult(total: episodes.count)
        let desk = await app.extras.debrids.current(), torrents = app.extras.debrids.torrents, center = app.extras.downloads, opener = app.extras.opener
        // What a service has comes from there, as with a single episode; else from peers, all by one torrent.
        if !SourceRoute.isHeld(s, by: desk.slugs), torrents.allows(s), let found = try? await opener.files(of: s.stream) {
            let files = SeasonPack.files(found.files, for: episodes)
            for f in files where !Task.isCancelled {
                if center.add(request.title, video: f.video, videoId: f.video.id, source: SeasonPack.source(s, file: f.file)) != nil { r.queued += 1 }
            }
            if r.queued == 0 { await opener.finished(found.hash) }
            r.failed = r.total - r.queued
            if r.queued > 0 || desk.isEmpty { return r }
        }
        guard !desk.isEmpty else { r.failed = r.total; return r }
        let pack = SeasonPack.source(s)
        var queued = 0
        await inPairs(episodes) { [request] v in
            guard let link = try? await desk.link(pack, episode: EpisodeHint(season: v.season, episode: v.episode)).link, !Task.isCancelled,
                  SeasonPack.matches(link.filename, v), center.add(request.title, video: v, videoId: v.id, source: pack) != nil else { return }
            queued += 1
        }
        r.queued = queued
        r.failed = r.total - queued
        return r
    }

    /// No pack: each episode's own best source.
    func takeEach() {
        guard working == nil, !each else { return }
        let episodes = left
        guard !episodes.isEmpty else { return say(tr("These episodes are already downloading.")) }
        withAnimation(Motion.quick) { each = true; note = tr("Checking {total} episodes for sources.", ["total": episodes.count]) }
        work = Task {
            var done = 0, queued = 0
            await inPairs(episodes) { [self] v in
                if let s = await app.bestDownload(request.title, v, peers: app.extras.debrids.torrents.enabled), !Task.isCancelled,
                   app.extras.downloads.add(request.title, video: v, videoId: v.id, source: s.parsed, label: BestDownload.label(s.parsed)) != nil { queued += 1 }
                done += 1
                if !Task.isCancelled { say(tr("Checked {done} of {total} episodes.", ["done": done, "total": episodes.count])) }
            }
            guard !Task.isCancelled else { return }
            withAnimation(Motion.quick) { each = false }
            say(queued == 0 ? tr("No source was found for any of these episodes. Try refreshing or another addon.") : tr("Queued {queued} of {total} episodes.", ["queued": queued, "total": episodes.count]))
        }
    }
}

extension SourceOpener {
    /// What a torrent holds. It is there afterwards, at rest until something of it is asked for.
    func files(of stream: AddonStream) async throws -> (hash: String, files: [TorrentSource.File]) {
        guard let t = TorrentSource(stream) else { throw OpenFailure.failed("not a torrent") }
        if let server = RemoteServer(settings: extras.app.settings) {
            if let files = try? await server.files(of: t, episode: nil, http: extras.app.outside) { return (t.infoHash, files) }
            guard TorrentRules(settings: extras.app.settings).local else { throw OpenFailure.failed(server.code(.unreachable)) }
        }
        let added = try await extras.torrents().add(magnet: t.magnet, trackers: t.trackers, file: nil)
        await chooseFiles(of: added.infoHash)
        return (added.infoHash, added.files.map { .init(index: $0.index, path: $0.path, length: $0.length) })
    }
}

extension AppModel {
    /// The season's episodes that aren't saved yet, to be saved together.
    func downloadSeason(_ title: TitleRef, _ episodes: [Video]) {
        let left = SeasonPack.pending(episodes, title: title.id, in: extras.downloads.items) { FileManager.default.fileExists(atPath: $0.path) }
        guard canDownload, let first = left.first else { return }
        showSources(SourcesRequest(title: title, videoId: first.id, episode: first, download: true, season: left))
    }
}
