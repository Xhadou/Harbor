import Foundation

// What the services with skip times are asked, and what they said (skip-intro/index.ts, aniskip.ts, theintrodb.ts).

/// Where an episode, or a film, stands at the services that go by IMDb's numbers.
public struct SkipPlace: Hashable, Sendable {
    public var imdb: String?
    /// TheIntroDB takes TMDB's number as well.
    public var tmdb: String?
    public var season: Int?
    public var episode: Int?

    /// `aired`: where the show's IMDb page has the episode; `imdb`: the title's page there, for one that goes by another number.
    public init?(titleId: String, numbers: SeasonEpisode?, aired: SeasonEpisode?, imdb: String?) {
        if titleId.hasPrefix("tt") {
            self.imdb = titleId.substringBefore(":")
        } else {
            if titleId.hasPrefix("tmdb:") { tmdb = titleId.split(separator: ":").last.map(String.init) }
            if let imdb, imdb.hasPrefix("tt") { self.imdb = imdb.substringBefore(":") }
        }
        guard self.imdb != nil || tmdb != nil else { return nil }
        // An anime listing counts each season from 1: its own numbers would bring another season's times.
        if aired == nil, numbers != nil, SourceHistory.isAnimeListing(titleId) { return nil }
        season = (aired ?? numbers)?.season
        episode = (aired ?? numbers)?.episode
    }
}

/// An episode of an anime as Kitsu counts it, which leads to AniSkip.
public struct SkipEntry: Hashable, Sendable {
    public var kitsu: Int
    public var episode: Int

    public init(kitsu: Int, episode: Int) { self.kitsu = kitsu; self.episode = episode }

    /// "kitsu:1:3".
    public init?(_ id: String?) {
        let parts = id?.split(separator: ":") ?? []
        guard parts.count >= 3, parts[0] == "kitsu", let n = Int(parts[1]), let e = Int(parts[parts.count - 1]) else { return nil }
        self.init(kitsu: n, episode: e)
    }
}

/// Asks the services once for each episode: what came while the source was opening is there when the film begins.
public actor SkipServices {
    private enum Reply: Sendable {
        /// Nil: it has nothing for this.
        case said(JSON?)
        case failed

        func read(_ read: (JSON?) -> SourceAnswer) -> SourceAnswer { if case .said(let j) = self { read(j) } else { .failed } }
    }

    private let http: HTTPClient
    private let now: @Sendable () -> Int
    private var had: [String: JSON?] = [:]
    private var asking: [String: Task<HTTPResponse?, Never>] = [:]
    private var until: [String: Int] = [:]

    public init(http: HTTPClient, now: @escaping @Sendable () -> Int = nowMs) { self.http = http; self.now = now }

    /// The asks for one episode, once the film's length is known. Neither its place at IMDb nor its entry waits for the other.
    public nonisolated func asks(place: Task<SkipPlace?, Never>, entry: Task<SkipEntry?, Never>, durationMs: Int, introDbKey: String?) -> [SkipSource: @Sendable () async throws -> SourceAnswer] {
        [
            .aniSkip: { [self] in if let e = await entry.value { await aniSkip(e, durationMs: durationMs) } else { SourceAnswer() } },
            .skipDb: { [self] in if let p = await place.value { await skipDb(p, durationMs: durationMs) } else { SourceAnswer() } },
            .theIntroDb: { [self] in if let p = await place.value { await theIntroDb(p, durationMs: durationMs, key: introDbKey) } else { SourceAnswer() } },
            .introDbApp: { [self] in if let p = await place.value { await introDbApp(p) } else { SourceAnswer() } },
        ]
    }

    /// Before the length is known: all but SkipDB, whose answer hangs on it.
    public nonisolated func prefetch(place: Task<SkipPlace?, Never>, entry: Task<SkipEntry?, Never>, introDbKey: String?) {
        Task {
            guard let e = await entry.value else { return }
            _ = await aniSkip(e, durationMs: 0)
        }
        Task {
            guard let p = await place.value else { return }
            async let one = theIntroDb(p, durationMs: 0, key: introDbKey), two = introDbApp(p)
            _ = await (one, two)
        }
    }

    // MARK: Each service

    /// Asked without a length it gives its best times of each kind, for whatever length: those do when all were sent
    /// in for a file as long as this one. Else it is asked for this length, and the first answer tells which times
    /// are another release's.
    func aniSkip(_ e: SkipEntry, durationMs: Int) async -> SourceAnswer {
        guard case .said(let maps) = await get(SkipTimes.kitsuMappingsURL(kitsu: e.kitsu)) else { return .failed }
        guard let mal = SkipTimes.malId(inKitsuMappings: maps) else { return SourceAnswer() }
        let any = await get(SkipTimes.aniSkipURL(mal: mal, episode: e.episode, durationSec: 0))
        var known: JSON?
        if case .said(let best) = any {
            if durationMs <= 0 || SkipTimes.aniSkipFits(best, durationMs: durationMs) { return SkipTimes.aniSkipAnswer(best, durationMs: durationMs) }
            known = best
        }
        let length = Int((Double(durationMs) / 1000).rounded())
        return await get(SkipTimes.aniSkipURL(mal: mal, episode: e.episode, durationSec: length)).read { SkipTimes.aniSkipAnswer($0, any: known, durationMs: durationMs) }
    }

    func skipDb(_ p: SkipPlace, durationMs: Int) async -> SourceAnswer {
        guard let imdb = p.imdb else { return SourceAnswer() }
        return await get(SkipTimes.skipDbURL(imdb: imdb, season: p.season, episode: p.episode, durationSec: durationMs / 1000)).read(SkipTimes.skipDbAnswer)
    }

    func theIntroDb(_ p: SkipPlace, durationMs: Int, key: String?) async -> SourceAnswer {
        await get(SkipTimes.theIntroDbURL(p), headers: key.map { ["Authorization": "Bearer \($0)"] } ?? [:]).read { SkipTimes.theIntroDbAnswer($0, durationMs: durationMs) }
    }

    func introDbApp(_ p: SkipPlace) async -> SourceAnswer {
        guard let imdb = p.imdb, let s = p.season, let e = p.episode else { return SourceAnswer() }
        return await get(SkipTimes.introDbAppURL(imdb: imdb, season: s, episode: e)).read(SkipTimes.introDbAppAnswer)
    }

    // MARK: Asking

    private func get(_ url: String, headers: [String: String] = [:]) async -> Reply {
        // Another key may be told more.
        let key = url + (headers["Authorization"] ?? "")
        if let hit = had[key] { return .said(hit) }
        if let t = until[key], now() < t { return .failed }
        let http = http
        // Of its own: who asked first may be gone before the answer is here, and it is kept all the same.
        let task = asking[key] ?? Task { try? await http.send(HTTPRequest("GET", url, headers: headers)) }
        asking[key] = task
        let r = await task.value
        if asking[key] == task { asking[key] = nil }
        guard let r else { return .failed }
        if r.ok || r.status == 404 {
            let said = r.ok ? r.json : nil
            had[key] = .some(said)
            return .said(said)
        }
        // A refusal is let be for a while, that episode's only (cooldown.ts).
        until[key] = now() + min(30 * 60, max(0, r.retryAfter ?? 60)) * 1000
        return .failed
    }
}
