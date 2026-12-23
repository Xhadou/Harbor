import CryptoKit
import Foundation
import HarborKit
import HarborPlayer
import Observation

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
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var waiting: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var film: SyncFilm?
    @ObservationIgnored private var langs: [String] = []
    @ObservationIgnored private weak var app: AppModel?

    init(app: AppModel) { self.app = app }

    private var tags: ReleaseTags { film?.tags ?? ReleaseTags(nil) }

    /// Begins with a film. `ready` runs once everything has answered.
    func begin(_ film: SyncFilm?, langs: [String], ready: @escaping () -> Void) {
        work?.cancel()
        dropTranslations()
        found = []; files = [:]; refused = [:]; searched = false; searching = false; note = nil
        self.langs = langs
        self.film = film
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

    private func run(everywhere: Bool, ready: @escaping () -> Void) {
        guard let app, let film else { return }
        work?.cancel()
        searching = true
        let had = found.map(\.subtitle), langs = langs, tags = tags
        let stream = app.onlineSubtitles.run(app.subtitleQuery(film, langs: langs), addons: app.subtitleAddons, film: tags, everywhere: everywhere, again: everywhere)
        work = Task { [weak self] in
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

    /// Another title's, for a film whose own id leads nowhere.
    func look(_ title: TitleRef, season: Int?, episode: Int?) async -> [RankedSubtitle] {
        guard let app else { return [] }
        let show = !title.isMovie, s = show ? season ?? 1 : nil, e = show ? episode ?? 1 : nil
        let other = SyncFilm(url: "", title: title, videoId: show ? "\(title.id):\(s!):\(e!)" : title.id, season: s, episode: e)
        var all: [OnlineSubtitle] = []
        for await some in app.onlineSubtitles.run(app.subtitleQuery(other, langs: langs), addons: app.subtitleAddons, film: tags, everywhere: true) { all = some }
        return SubtitleChoice.ranked(all.filter { !SubLang.isOffer($0.lang) }, langs: langs, film: tags)
    }

    func titles(_ query: String) async -> [TitleRef] {
        guard let app else { return [] }
        let id = "top/search=" + (query.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")
        async let films = (try? await app.client.catalog(Stremio.cinemeta, type: "movie", id: id)) ?? []
        async let shows = (try? await app.client.catalog(Stremio.cinemeta, type: "series", id: id)) ?? []
        let a = await films, b = await shows
        return (0..<6).flatMap { i in [a, b].compactMap { $0.indices.contains(i) ? TitleRef($0[i]) : nil } }
    }

    /// Those the player may start with by itself, best first.
    var automatic: [OnlineSubtitle] {
        SubtitleChoice.automatic(found.map(\.subtitle), langs: langs, film: tags, season: film?.counted.season, episode: film?.counted.episode)
    }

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
                                  season: film?.season, episode: film?.episode, release: s.releaseName ?? film?.release, file: s.rawFilename ?? film?.release, duration: duration)
        let out: Fetched
        do throws(SubtitleProblem) {
            let ready = try await app.subtitleDownload.fetch(s.url, hints, trusted: s.localTrusted == true)
            out = await Self.write(ready, s.url).map(Fetched.file) ?? .failed
        } catch {
            out = error == .translating ? .translating : error == .limited ? .limited : .failed
        }
        guard film == self.film else { return .failed }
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
