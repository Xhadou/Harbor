import CryptoKit
import Foundation
import HarborKit
import HarborPlayer
import Observation
import os

/// Subtitles from outside the film: add-ons, OpenSubtitles and whichever other services the profile
/// turned on. They are listed as soon as they are found and only fetched when one is picked, so a
/// film with sixty of them costs nothing (use-track-autoload.ts).
@MainActor
@Observable
final class SubtitleFinder {
    /// What became of asking for one.
    enum Fetched: Equatable { case file(String), translating, limited, failed }

    private(set) var found: [RankedSubtitle] = []
    private(set) var searching = false
    private(set) var searched = false
    /// Being fetched now, by address.
    private(set) var fetching: String?
    /// Being translated by its add-on, and those that didn't work out, by address.
    private(set) var translating: Set<String> = []
    private(set) var refused: [String: Fetched] = [:]
    /// What a search over again brought.
    private(set) var note: String?

    /// The file each fetched one became, so its track is known in mpv's list.
    private(set) var files: [String: String] = [:]
    /// When the lines of a fetched one show, by address.
    @ObservationIgnored private(set) var cues: [String: [SubCue]] = [:]
    /// Those of the film's very file were asked for.
    @ObservationIgnored private var byFile = false
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var waiting: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var film: SyncFilm?
    @ObservationIgnored private(set) var langs: [String] = []
    /// The search by a title's name, and whether the panel shows it.
    @ObservationIgnored private(set) lazy var search = SubtitleSearch(self)
    var searchShown = false
    @ObservationIgnored private weak var app: AppModel?

    init(app: AppModel) { self.app = app }

    /// How the subtitle sites count this episode.
    var numbers: AnimeNumbers? { film?.numbers }

    private var tags: ReleaseTags { film?.tags ?? ReleaseTags(nil) }

    /// Begins with a film. `ready` runs once everything has answered.
    func begin(_ film: SyncFilm?, langs: [String], ready: @escaping () -> Void) {
        work?.cancel()
        dropTranslations()
        found = []; files = [:]; cues = [:]; byFile = false; refused = [:]; searched = false; searching = false; note = nil
        self.langs = langs
        self.film = film
        search.reset(); searchShown = false
        if film != nil { run(everywhere: false, ready: ready) }
    }

    /// Asks every source once more, those without a key too.
    func again() {
        let before = found.count
        note = nil
        run(everywhere: true) { [weak self] in
            guard let self else { return }
            let more = self.found.count - before
            self.note = more > 0 ? tr("Added {count} more subtitles.", ["count": more]) : tr("No new subtitles found beyond what is already listed.")
        }
    }

    /// Asks once more for those made for this very file, which is known by a fingerprint of its two ends.
    /// Reading them can take a while, so the first search doesn't wait. `ready` runs where that brought something.
    func lookByFile(_ film: SyncFilm, ready: @escaping () -> Void) {
        guard searched, !searching, !byFile, let mine = self.film, mine.memoryKey == film.memoryKey else { return }
        byFile = true
        guard mine.hash == nil, let kind = SyncRequest.Kind(url: film.url, infoHash: film.infoHash), kind != .torrent, kind != .hls, let engine = app?.subtitleEngine() else { return }
        work = Task { [weak self] in
            if film.home != nil { await engine.subtitleSync.trust(film.url) }
            let size = mine.size
            let hash = await OnlineSubtitles.within(4) { try? await engine.subtitleSync.hash(.init(url: film.url, headers: film.headers, duration: 0), size: size) }
            guard let self, let hash, !Task.isCancelled, self.film?.key == mine.key else { return }
            self.film?.hash = hash.hash
            self.film?.size = hash.size
            let before = self.found.count
            self.run(everywhere: false, byFile: true) { [weak self] in if let self, self.found.count > before { ready() } }
        }
    }

    private func run(everywhere: Bool, byFile: Bool = false, ready: @escaping () -> Void) {
        guard let app, film != nil else { return }
        work?.cancel()
        searching = true
        let had = found.map(\.subtitle), langs = langs
        work = Task { [weak self] in
            if let f = self?.film, f.numbers == nil, let n = await app.browse?.browsing.animeNumbers(f.videoId, episode: f.episode), !Task.isCancelled { self?.film?.numbers = n }
            guard let film = self?.film, !Task.isCancelled else { return }
            let tags = film.tags
            let stream = app.onlineSubtitles.run(app.subtitleQuery(film, langs: langs), addons: app.subtitleAddons, film: tags, everywhere: everywhere, again: everywhere, byFile: byFile)
            for await all in stream {
                let next = await Task.detached { SubtitleChoice.ranked(all + had, langs: langs, film: tags) }.value
                guard let self, !Task.isCancelled else { return }
                self.found = next
            }
            guard let self, !Task.isCancelled else { return }
            self.searching = false
            self.searched = true
            log.info("\(self.found.count) subtitles found online")
            ready()
        }
    }

    /// One title's, each time a source answers, and how many are still out. `own`: the film on screen, by all that is known of it.
    func look(_ title: TitleRef, season: Int?, episode: Int?, own: Bool) -> AsyncStream<(found: [RankedSubtitle]?, left: Int)> {
        AsyncStream { out in
            guard let app else { return out.finish() }
            let show = !title.isMovie, named = title.id.isEmpty
            let other = SyncFilm(url: "", title: title, videoId: named ? "" : show ? "\(title.id):\(season ?? 1):\(episode ?? 1)" : title.id, season: show ? season ?? 1 : nil, episode: show ? episode ?? 1 : nil)
            let film = own ? self.film ?? other : other, tags = own ? film.tags : tags(for: .init(title: title, season: season, episode: episode)), langs = langs
            let left = OSAllocatedUnfairLock(initialState: 0)
            let stream = app.onlineSubtitles.run(app.subtitleQuery(film, langs: langs), addons: app.subtitleAddons, film: tags, everywhere: true) { n in
                left.withLock { $0 = n }
                out.yield((nil, n))
            }
            let work = Task {
                for await all in stream { out.yield((await Task.detached { SubtitleChoice.ranked(all, langs: langs, film: tags) }.value, left.withLock { $0 })) }
                out.finish()
            }
            out.onTermination = { _ in work.cancel() }
        }
    }

    /// The film a search began with.
    var playing: SyncFilm? { film }

    /// What a subtitle's release is held against: the film's own, or only the name of another title.
    func tags(for t: SubtitleSearch.Target?) -> ReleaseTags {
        guard let t, let film, t.title.id != film.title.id || t.season != film.counted.season || t.episode != film.counted.episode else { return tags }
        return ReleaseTags(t.title.name, season: t.season, episode: t.episode)
    }

    /// Titles by what was typed, the best first.
    func titles(_ q: TitleQuery) async -> [TitleRef] {
        guard let app, q.canSearch else { return [] }
        let id = "top/search=" + (q.title.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")
        async let films = (try? await app.client.catalog(Stremio.cinemeta, type: "movie", id: id)) ?? []
        async let shows = (try? await app.client.catalog(Stremio.cinemeta, type: "series", id: id)) ?? []
        let b = await shows, a = await films
        var seen = Set<String>()
        let all = (b.prefix(12) + a.prefix(12)).map(TitleRef.init).filter { $0.id.hasPrefix("tt") && seen.insert($0.id).inserted }
        return Array(q.ranked(all, playing: film?.title.id) { ($0.id, $0.name, $0.isMovie, $0.releaseInfo.map { String($0.prefix(4)) }) }.prefix(8))
    }

    /// Fetched before, wanted afresh: an add-on may have a better one by now.
    func forget(_ s: OnlineSubtitle) { files[s.url] = nil; cues[s.url] = nil; refused[s.url] = nil }

    /// Those the player may start with by itself, best first.
    var automatic: [OnlineSubtitle] {
        SubtitleChoice.automatic(found.map(\.subtitle), langs: langs, film: tags, season: film?.counted.season, episode: film?.counted.episode)
    }

    /// How surely one fits this release.
    func sureness(_ s: OnlineSubtitle) -> Int { SubtitleChoice.sureness(s, film: tags) }

    // MARK: Fetching

    /// Fetches one to a file of our own. Not by mpv: it would send the film's headers along, and
    /// those can hold the viewer's sign-in to where the film is.
    func fetch(_ s: OnlineSubtitle, duration: Double? = nil) async -> Fetched {
        if let have = files[s.url] { return .file(have) }
        guard let app else { return .failed }
        fetching = s.url
        refused[s.url] = nil
        let film = film
        let hints = SubtitleHints(format: s.format.flatMap(SubtitleFile.Format.init(rawValue:)), encoding: s.encoding, lang: SubLang.offered(s.lang) ?? s.lang,
                                  season: film?.counted.season ?? film?.season, episode: film?.counted.episode ?? film?.episode, release: s.releaseName ?? film?.release, file: s.rawFilename ?? film?.release, duration: duration)
        let out: Fetched
        do throws(SubtitleProblem) {
            let ready = try await app.subtitleDownload.fetch(s.url, hints, trusted: s.localTrusted == true)
            if film?.key == self.film?.key { cues[s.url] = ready.cues }
            out = await Self.write(ready, s.url).map(Fetched.file) ?? .failed
        } catch {
            out = error == .translating ? .translating : error == .limited ? .limited : .failed
        }
        guard film?.key == self.film?.key else { return .failed }
        if fetching == s.url { fetching = nil }
        if case .file(let f) = out { files[s.url] = f } else if out != .translating { refused[s.url] = out }
        return out
    }

    private nonisolated static func write(_ s: ReadySubtitle, _ url: String) async -> String? {
        let folder = AppPaths.caches.appending(path: "subtitles", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = SHA256.hash(data: Data(url.utf8)).prefix(10).map { String(format: "%02x", $0) }.joined()
        let file = folder.appending(path: "\(name).\(s.format.rawValue)").path(percentEncoded: false)
        return (try? s.text.write(toFile: file, atomically: true, encoding: .utf8)) == nil ? nil : file
    }

    // MARK: Translations (translation-jobs.ts)

    /// The add-on is still translating: asked again every half minute, for ten at most.
    func wait(for s: OnlineSubtitle, duration: Double?, every: Double = 30, atMost: Double = 600, _ done: @escaping (String) -> Void) {
        guard waiting[s.url] == nil else { return }
        translating.insert(s.url)
        waiting[s.url] = Task { [weak self] in
            let end = Date(timeIntervalSinceNow: atMost)
            var last = Fetched.translating
            while last == .translating, Date() < end {
                try? await Task.sleep(for: .seconds(every))
                guard let self, !Task.isCancelled else { return }
                last = await self.fetch(s, duration: duration)
                guard !Task.isCancelled else { return }
            }
            guard let self else { return }
            self.waiting[s.url] = nil
            self.translating.remove(s.url)
            if case .file(let f) = last { done(f) } else if last == .translating { self.refused[s.url] = .failed }
        }
    }

    /// The viewer picked something else, or the film is another.
    func dropTranslations() {
        for t in waiting.values { t.cancel() }
        waiting = [:]
        translating = []
    }

    func stop() { work?.cancel(); dropTranslations() }
}
