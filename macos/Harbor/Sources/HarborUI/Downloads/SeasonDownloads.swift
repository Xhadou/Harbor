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

    /// The addons and services asked are those of the profile that is on: with another one the rest is left.
    private func isStill(_ who: String?) -> Bool {
        if app.active?.syncId != who { work?.cancel() }
        return !Task.isCancelled
    }

    /// Nothing more is said of one that was left.
    private func rest() { working = nil; each = false; note = nil }

    private func say(_ s: String?) { withAnimation(Motion.quick) { note = s } }

    private var left: [Video] {
        SeasonPack.pending(request.season, title: request.title.id, in: app.extras.downloads.items) { FileManager.default.fileExists(atPath: $0.path) }
    }

    func take(_ s: ParsedStream) {
        guard working == nil, !each, !taken.contains(s) else { return }
        let episodes = left
        guard !episodes.isEmpty else { return say(tr("These episodes are already downloading.")) }
        withAnimation(Motion.quick) { working = s; note = nil }
        let who = app.active?.syncId
        work = Task {
            let r = await fetch(s, episodes, for: who)
            guard isStill(who) else { return rest() }
            withAnimation(Motion.quick) {
                working = nil
                if r.queued > 0 { taken.insert(s) }
                note = r.queued == 0 ? tr("No downloadable episode files were found in this season package. Pick another package.")
                    : r.failed > 0 ? tr("Queued {queued} of {total} episodes. Harbor could not match every episode in this package.", ["queued": r.queued, "total": r.total])
                    : tr("Queued {queued} of {total} episodes.", ["queued": r.queued, "total": r.total])
            }
        }
    }

    private func fetch(_ s: ParsedStream, _ episodes: [Video], for who: String?) async -> SeasonResult {
        var r = SeasonResult(total: episodes.count)
        let desk = await app.extras.debrids.current(), torrents = app.extras.debrids.torrents, center = app.extras.downloads, opener = app.extras.opener
        // What a service has comes from there, as with a single episode; else from peers, all by one torrent.
        if !SourceRoute.isHeld(s, by: desk.slugs), torrents.allows(s), let found = try? await opener.files(of: s.stream) {
            let files = SeasonPack.files(found.files, for: episodes)
            for f in files where isStill(who) {
                if center.add(request.title, video: f.video, videoId: f.video.id, source: SeasonPack.source(s, file: f.file)) != nil { r.queued += 1 }
            }
            if r.queued == 0 { await opener.finished(found.hash) }
            r.failed = r.total - r.queued
            if r.queued > 0 || desk.isEmpty { return r }
        }
        guard !desk.isEmpty, isStill(who) else { r.failed = r.total; return r }
        let pack = SeasonPack.source(s)
        var queued = 0
        await inPairs(episodes) { [self] v in
            guard isStill(who), let link = try? await desk.link(pack, episode: EpisodeHint(season: v.season, episode: v.episode)).link, isStill(who),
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
        let who = app.active?.syncId
        work = Task {
            var done = 0, queued = 0
            await inPairs(episodes) { [self] v in
                guard isStill(who) else { return }
                if let s = await app.bestDownload(request.title, v, peers: app.extras.debrids.torrents.enabled), isStill(who),
                   app.extras.downloads.add(request.title, video: v, videoId: v.id, source: s.parsed, label: BestDownload.label(s.parsed)) != nil { queued += 1 }
                done += 1
                if isStill(who) { say(tr("Checked {done} of {total} episodes.", ["done": done, "total": episodes.count])) }
            }
            guard isStill(who) else { return rest() }
            withAnimation(Motion.quick) { each = false }
            say(queued == 0 ? tr("No source was found for any of these episodes. Try refreshing or another addon.") : tr("Queued {queued} of {total} episodes.", ["queued": queued, "total": episodes.count]))
        }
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
