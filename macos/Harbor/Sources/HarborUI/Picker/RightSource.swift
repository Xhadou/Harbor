import HarborKit
import SwiftUI

// What is known of a video before its sources are asked for, and the one rule for what starts by itself
// (use-stream-ids.ts, use-pipeline-result.ts, use-auto-candidates.ts).

/// What is remembered between searches while the app is open.
@MainActor final class SourceMind {
    let anime: AnimeSourceNames
    let skips: SkipServices
    let parts: AnimeParts
    var shelf = SourceShelf()
    var details = KeptDetails()
    private var titles: [String: Meta] = [:]
    private var order: [String] = []

    init(http: HTTPClient) {
        anime = AnimeSourceNames(http: http, store: FileStore("anime-entries"), folder: AppPaths.caches.appending(path: "anime-entries"))
        skips = SkipServices(http: http)
        parts = AnimeParts(http: http)
    }

    func keep(_ m: Meta, for id: String) -> Meta {
        for id in Set([id, m.id]) {
            order.removeAll { $0 == id }
            order.append(id)
            titles[id] = m
        }
        while order.count > 40 { titles[order.removeFirst()] = nil }
        return m
    }

    func title(_ id: String) -> Meta? { titles[id] }
}

/// What was read of the titles opened a little while ago, so that one opened again stands at once. An answer is for
/// exactly the question it was given to: other addons, another profile or a setting changed, and it is asked anew.
struct KeptDetails {
    struct Question: Equatable {
        var profile: String?
        var type, id: String
        var addons: [String]
        var strict, cinemeta: Bool
        var settings: JSON.Object?
    }

    static let lasts = Duration.seconds(300), most = 30
    private var kept: [(asked: Question, meta: Meta, until: ContinuousClock.Instant)] = []

    func get(_ q: Question, now: ContinuousClock.Instant = .now) -> Meta? { kept.first { $0.asked == q && $0.until > now }?.meta }

    mutating func put(_ m: Meta, for q: Question, now: ContinuousClock.Instant = .now) {
        // A show that says nothing of its episodes is asked about again.
        guard q.type == "movie" || !m.videos.isEmpty else { return }
        kept.removeAll { $0.until <= now || $0.asked.type == q.type && $0.asked.id == q.id }
        kept.append((q, m, now + Self.lasts))
        if kept.count > Self.most { kept.removeFirst(kept.count - Self.most) }
    }

    mutating func clear() { kept = [] }
}

/// The ids a video goes by and the names it is checked against, as far as they are known when the search starts.
struct SourceBrief {
    var request: SourcesRequest
    var meta: Meta?
    /// The anime entry its episode was found in.
    var entry: String?
    var names: [String] = []
    var question: SourceQuestion
}

extension AppModel {
    // MARK: What to ask for

    func video(_ r: SourcesRequest, _ m: Meta?) -> StreamEpisode? {
        guard !r.title.isMovie else { return nil }
        let v = r.episode ?? m?.videos.first { $0.id == r.videoId }
        guard let at = v.map({ SeasonEpisode(season: $0.season, episode: $0.episode) }) ?? seasonEpisode(r.title.id, r.videoId) else { return nil }
        let kitsu = r.videoId.wholeMatch(of: /kitsu:\d+:\d+/) != nil ? r.videoId : nil
        return StreamEpisode(season: at.season, episode: at.episode, imdbSeason: v?.aired?.season, imdbEpisode: v?.aired?.episode, kitsuStreamId: kitsu, videoId: r.videoId)
    }

    private func facts(_ b: SourceBrief, _ m: Meta?) -> AskedFacts {
        let r = b.request, id = r.title.id, origin = m?.origin ?? r.title.origin
        let imdb = id.hasPrefix("tt") ? String(id.prefix { $0 != ":" }) : m?.imdbId.flatMap { $0.hasPrefix("tt") ? $0 : nil }
        var own = m ?? Meta(id: id, type: r.title.type)
        own.id = id; own.origin = origin
        let e = video(r, m)
        var f = AskedFacts(id: id, type: r.title.type, episode: e, imdb: imdb, verified: imdb != nil, entry: b.entry,
                           // A show whose video says nothing of its number is asked for by that video's id.
                           defaultVideo: r.videoId != id ? r.videoId : m?.defaultVideo, prefersImdb: flag("animePreferImdbStreams"), native: own.isAddonOwn)
        f.question.origin = origin
        f.originId = origin.flatMap { o in addons.first { $0.origin == o }?.id }
        f.released = m?.released ?? r.title.released
        f.runtime = m?.runtimeMinutes.map(Double.init)
        f.titles = f.isAnime ? b.names.isEmpty ? nil : [r.title.name] + b.names : m.flatMap { $0.name.isEmpty || $0.name == r.title.name ? nil : [$0.name] }
        if let e { f.embedded = own.embedded(r.videoId, SeasonEpisode(season: e.season, episode: e.episode), addon: addons.first { $0.origin != nil && $0.origin == origin }) }
        else { f.embedded = own.embedded(nil, nil, addon: addons.first { $0.origin != nil && $0.origin == origin }) }
        if let p = active, let s = f.season, let n = f.episode, n > 1, e != nil {
            f.group = SourceHistory(store).played(profile: p.syncId, title: id, season: s, episode: n - 1)?.releaseGroup
        }
        return f
    }

    /// The title's details, waited for only where the ids to ask for are in them, and the anime entry of the episode.
    func placed(_ r: SourcesRequest) async -> (meta: Meta?, entry: String?) {
        let id = r.title.id, anime = SourceHistory.isAnimeListing(id)
        var m = mind.title(id)
        if m == nil, !id.hasPrefix("tt") || r.title.origin != nil || (!r.title.isMovie && video(r, nil) == nil) { m = try? await limited(.seconds(8)) { try await self.meta(r.title) } }
        let genres = r.title.genres.isEmpty ? m?.genres ?? [] : r.title.genres
        let known = anime || isAnime(id: id, genres: genres)
        if let e = video(r, m), anime || AnimeSourceNames.eligible(id, e), known || genres.isEmpty || genres.contains(where: { $0.lowercased().contains("animation") }) {
            return (m, await mind.anime.entry(id, imdb: m?.imdbId, e, title: r.title.name, known: known))
        }
        return (m, nil)
    }

    func brief(_ r: SourcesRequest) async -> SourceBrief {
        let id = r.title.id, (m, entry) = await placed(r)
        var b = SourceBrief(request: r, meta: m, entry: entry, question: SourceQuestion(type: r.title.type, ids: [r.videoId]))
        if SourceHistory.isAnimeListing(id), let n = await mind.anime.kitsu(id) { b.names = await mind.anime.names(kitsu: n) }
        b.question = facts(b, m).question
        return b
    }

    /// What the answers are checked against, with what the title's details added since.
    func asked(_ b: SourceBrief) -> StreamChoices.Asked {
        var r = b.request
        let m = b.meta ?? mind.title(r.title.id)
        if r.title.genres.isEmpty { r.title.genres = m?.genres ?? [] }
        r.title.releaseInfo = r.title.releaseInfo ?? m?.releaseInfo
        var a = asked(r)
        a.facts = facts(b, m)
        return a
    }

    private func limited<T: Sendable>(_ limit: Duration, _ work: @escaping @Sendable () async throws -> T) async throws -> T {
        try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask { try await work() }
            group.addTask { try await Task.sleep(for: limit); throw CancellationError() }
            defer { group.cancelAll() }
            return try await group.next()!
        }
    }

    // MARK: What starts by itself

    private var history: SourceHistory { SourceHistory(store) }

    /// The episode as the history knows it.
    private func place(_ r: SourcesRequest) -> SeasonEpisode? {
        let v = asked(r)
        return v.season.flatMap { s in v.episode.map { SeasonEpisode(season: s, episode: $0) } }
    }

    /// The source the season keeps to, where the profile wants one.
    func keptSource(_ r: SourcesRequest) -> PlayedSource? {
        guard flag("seasonSourceLock"), !r.title.isMovie || SourceHistory.isAnimeListing(r.title.id) else { return nil }
        return history.season(title: r.title.id, place(r)?.season)
    }

    /// What the title was last played from, whichever episode.
    func shownSource(_ t: TitleRef) -> PlayedSource? { active.flatMap { history.last(profile: $0.syncId, title: t.id) } }

    /// What this very video was last played from.
    func playedSource(_ r: SourcesRequest) -> PlayedSource? {
        guard let p = active else { return nil }
        let at = place(r)
        return history.played(profile: p.syncId, title: r.title.id, season: at?.season, episode: at?.episode)
    }

    /// The rule for Play, the next episode, a party's guests and the episode panel.
    func choice(_ r: SourcesRequest, _ auto: AutoPick, _ facts: AskedFacts?, names: [String] = [], host: RoomSource? = nil) -> AutoChoice {
        var c = AutoChoice(), listing = SourceHistory.isAnimeListing(r.title.id)
        let at = place(r), s = settings
        listing = listing && !r.title.isMovie
        c.name = r.title.name
        c.titles = names.isEmpty ? [] : [r.title.name] + names
        if !listing { c.season = at?.season; c.episode = at?.episode }
        c.isAnime = facts?.isAnime ?? isAnime(id: r.title.id, genres: r.title.genres)
        c.unchecked = StreamChoices(settings: s).safety == .off
        c.languages = AutoChoice.languages(s, anime: c.isAnime, original: nil)
        c.prefers1080 = active?.kid == true
        c.prefersPacks = flag("seasonSourceLock") && !r.title.isMovie
        if auto.last, flag("rememberLastStream") { c.played = playedSource(r) }
        if let kept = keptSource(r) { c.series = kept; c.locked = true }
        else if auto.best, flag("keepSourceNextEpisode"), !r.title.isMovie, let p = active { c.series = history.last(profile: p.syncId, title: r.title.id) }
        c.knownOnly = !auto.best
        c.take(addons + pluginAddons)
        c.torrents = extras.debrids.torrents
        c.peers = flag("p2pAutoConsent")
        c.smaller = extras.usage.stops == .smaller
        c.host = host
        c.dead = deadSources.list
        c.failed = failedSources.keys
        return c
    }

    /// What Play may start without asking; nil shows the list.
    func autoPick(_ r: SourcesRequest) -> AutoPick? {
        let pick = AutoPick(last: flag("rememberLastStream") && playedSource(r) != nil, season: keptSource(r) != nil, best: flag("instantPlay"))
        return pick.last || pick.season || pick.best ? pick : nil
    }

    /// The first of `list` that needs no question, with those to try after it. Nothing starts in place of a host's.
    func starting(_ list: [ScoredStream], host: RoomSource? = nil) -> (pick: ScoredStream, others: [ScoredStream])? {
        let able = list.filter { mayStart($0.parsed) }
        guard let pick = able.first, host == nil || list.first == pick else { return nil }
        return (pick, Array(able.dropFirst()))
    }

    /// The source to start `r` with, best first: found as Play finds it.
    func automatic(_ r: SourcesRequest, host: RoomSource? = nil) async -> (list: [ScoredStream], standsIn: Bool) {
        let desk = SourceDesk()
        await desk.run(r, model: self, partial: false, auto: AutoPick(last: true, season: true, best: true), host: { host })
        return (desk.order, desk.standsIn)
    }

    // MARK: What was played

    /// Every source that is opened, by hand or not.
    func noteHistory(_ req: PlaybackRequest) {
        guard let p = active, let s = req.source, !req.isCloudFile, !req.fromPlaylist, !req.isLive else { return }
        let at = req.title.isMovie ? nil : req.numbers
        history.note(PlayedSource(s), profile: p.syncId, title: req.title.id, season: at?.season, episode: at?.episode, locks: flag("seasonSourceLock"), standsIn: req.standsIn)
    }

    /// It was a clip in place of the film.
    func dropHistory(_ req: PlaybackRequest) {
        guard let p = active, let s = req.source else { return }
        let at = req.title.isMovie ? nil : req.numbers
        history.drop(s, profile: p.syncId, title: req.title.id, season: at?.season, episode: at?.episode)
    }

    /// The one marked in a list: what this video was played from, else what the show is.
    func playedLast(_ list: [ScoredStream], _ r: SourcesRequest) -> ScoredStream? {
        if let mine = playedSource(r)?.remembered(in: list) { return mine }
        guard !r.title.isMovie, let p = active, let series = keptSource(r) ?? history.last(profile: p.syncId, title: r.title.id) else { return nil }
        return series.nearest(list, series.isRelease)
    }
}
