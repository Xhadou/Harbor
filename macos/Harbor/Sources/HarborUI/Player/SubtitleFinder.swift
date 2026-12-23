import CryptoKit
import Foundation
import HarborKit
import HarborPlayer
import Observation

/// Subtitles from outside the film: add-ons, OpenSubtitles and the viewer's own folder. They are
/// listed as soon as they are found and only fetched when one is picked, so a film with sixty of
/// them costs nothing (use-track-autoload.ts).
@MainActor
@Observable
final class SubtitleFinder {
    typealias Ranked = (subtitle: FoundSubtitle, fit: ReleaseTags.Fit)

    private(set) var found: [Ranked] = []
    private(set) var searching = false
    private(set) var searched = false
    /// Being fetched now, by address.
    private(set) var fetching: String?
    /// What a search over again brought.
    private(set) var note: String?

    /// The file each fetched one became, so its track is known in mpv's list.
    private(set) var files: [String: String] = [:]
    @ObservationIgnored private var all: [FoundSubtitle] = []
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var film = ReleaseTags(nil)
    @ObservationIgnored private var langs: [String] = []
    @ObservationIgnored private weak var app: AppModel?

    init(app: AppModel) { self.app = app }

    private var search: SubtitleSearch {
        // Test runs ask a stand-in, never the real service.
        if let other = app?.environment["HARBOR_OPENSUBTITLES_URL"] { return SubtitleSearch(http: URLSessionHTTP(), openSubtitles: other) }
        return SubtitleSearch(http: URLSessionHTTP())
    }

    /// Begins with a film. `ready` runs once everything has answered.
    func begin(_ r: PlaybackRequest, langs: [String], ready: @escaping () -> Void) {
        work?.cancel()
        found = []; all = []; files = [:]; searched = false; searching = false; note = nil
        self.langs = langs
        let hints = r.source?.stream.behaviorHints
        film = ReleaseTags(hints?.filename ?? hints?.fileName ?? r.source?.stream.title)
        guard !r.isLive, !r.fromPlaylist else { return }
        run(ask(r), ready: ready)
    }

    private func ask(_ r: PlaybackRequest) -> SubtitleSearch.Ask {
        let hints = r.source?.stream.behaviorHints
        return .init(type: r.title.isMovie ? "movie" : "series", id: r.videoId, season: r.numbers?.season, episode: r.numbers?.episode,
                     file: hints?.filename ?? hints?.fileName, size: hints?.videoSize.map { Int64($0) }, hash: hints?.videoHash)
    }

    func again(_ r: PlaybackRequest) {
        let before = found.count
        note = nil
        run(ask(r)) { [weak self] in
            guard let self else { return }
            let more = self.found.count - before
            self.note = more > 0 ? tr("Added {count} more subtitles.", ["count": more]) : tr("No new subtitles found beyond what is already listed.")
        }
    }

    private func run(_ ask: SubtitleSearch.Ask, ready: @escaping () -> Void) {
        guard let app else { return }
        work?.cancel()
        searching = true
        let stream = search.run(ask, addons: app.addons, sources: SubtitleSources(settings: app.settings))
        work = Task { [weak self] in
            for await some in stream {
                guard let self, !Task.isCancelled else { return }
                self.all += some
                self.found = SubtitleSearch.ranked(self.all, langs: self.langs, film: self.film)
            }
            guard let self, !Task.isCancelled else { return }
            self.searching = false
            self.searched = true
            log.info("\(self.found.count) subtitles found online")
            ready()
        }
    }

    /// Another title's, for a film whose own id leads nowhere.
    func look(_ title: TitleRef, season: Int?, episode: Int?) async -> [Ranked] {
        guard let app else { return [] }
        let id = title.isMovie ? title.id : "\(title.id):\(season ?? 1):\(episode ?? 1)"
        var out: [FoundSubtitle] = []
        for await some in search.run(.init(type: title.type, id: id, season: season, episode: episode), addons: app.addons, sources: SubtitleSources(settings: app.settings)) { out += some }
        return SubtitleSearch.ranked(out, langs: langs, film: film)
    }

    func titles(_ query: String) async -> [TitleRef] {
        guard let app else { return [] }
        let id = "top/search=" + (query.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")
        async let films = (try? await app.client.catalog(Stremio.cinemeta, type: "movie", id: id)) ?? []
        async let shows = (try? await app.client.catalog(Stremio.cinemeta, type: "series", id: id)) ?? []
        let a = await films, b = await shows
        return (0..<6).flatMap { i in [a, b].compactMap { $0.indices.contains(i) ? TitleRef($0[i]) : nil } }
    }

    /// The film's best online subtitle in the first language that has one that surely fits.
    func best(_ wanted: [String]) -> FoundSubtitle? {
        for lang in wanted {
            let own = found.filter { $0.subtitle.lang == lang && !$0.subtitle.forced && $0.fit.confidence != .wrong }
            if let pick = own.first(where: { !$0.subtitle.hearingImpaired }) ?? own.first { return pick.subtitle }
        }
        return nil
    }

    /// Fetches one to a file of our own. Not by mpv: it would send the film's headers along, and
    /// those can hold the viewer's sign-in to where the film is.
    func fetch(_ s: FoundSubtitle) async -> String? {
        if let have = files[s.url] { return have }
        fetching = s.url
        defer { if fetching == s.url { fetching = nil } }
        guard let url = URL(string: s.url), ["http", "https"].contains(url.scheme?.lowercased()), let (data, r) = try? await URLSession.shared.data(from: url),
              (r as? HTTPURLResponse).map({ $0.statusCode == 200 }) ?? true, !data.isEmpty, data.count < 20_000_000 else { return nil }
        let folder = AppPaths.caches.appending(path: "subtitles", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let known = ["srt", "ass", "ssa", "vtt", "sub"]
        let ext = [s.format ?? "", url.pathExtension.lowercased()].first(where: known.contains) ?? (data.prefix(400).contains(Data("[Script Info]".utf8)) ? "ass" : "srt")
        let name = SHA256.hash(data: Data(s.url.utf8)).prefix(10).map { String(format: "%02x", $0) }.joined()
        let file = folder.appending(path: "\(name).\(ext)")
        guard (try? data.write(to: file, options: .atomic)) != nil else { return nil }
        files[s.url] = file.path
        return file.path
    }

    func stop() { work?.cancel() }
}

private extension Data {
    func contains(_ other: Data) -> Bool { range(of: other) != nil }
}
