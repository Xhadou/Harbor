import HarborKit
import SwiftUI

/// What a title page loads, in the TV's order: the details, then where the profile left it and
/// what it has seen, then the episode the page opens on.
@MainActor
@Observable
final class TitleModel {
    var ref: TitleRef
    var meta: Meta?
    var failed = false
    var place: LibItem?
    var watched: Set<String> = []
    var filmWatched = false
    var season = 1
    /// Whoever chose a season keeps it.
    @ObservationIgnored var seasonPicked = false
    var opening: Opening?
    /// The page has its episodes and what was watched of them.
    var arrived = false
    var extras: TitleExtras?
    var ratings: TitleRatings?
    /// MyAnimeList's score of an anime, and IMDb's where OMDb has none.
    var animeScores: AnimeScores?
    /// The film series it is part of.
    var series: TmdbCollection?
    var people: [PersonRef] = []
    var related: [TitleRef] = []
    /// An anime's seasons as entries of their own, and the one that is looked at: its picture and story stand on the page.
    @ObservationIgnored var franchise: [FranchiseEntry] = []
    private(set) var seasonEntry: FranchiseEntry?
    @ObservationIgnored private var tellsStory = true
    /// Why some of those are there, by their ids.
    var reasons: [String: TitleReason] = [:]
    @ObservationIgnored private var like: (all: [Meta], first: Int) = ([], 0)
    /// The story is cut, with a button for the rest.
    var longStory = false
    /// What it won, where critics' lists have it, and an anime's own prizes.
    var awards: [TitleAward] = []
    var places: [CanonPlace] = []
    var animeAwards: [TitleAward] = []
    var anime: AnimeDetails?
    private var animeAsked = false
    /// How it stands on the profile's trackers; nil while none is connected.
    var standing: TitleStanding?
    @ObservationIgnored var trackedIds: TrackedIds?
    @ObservationIgnored var changing: Set<Tracker> = []
    var accolades: [Accolade] = []
    /// What Information has from elsewhere than TMDB.
    var background = TitleBackground()
    var facts: [TitleFacts.Line] { extras?.facts?.lines(with: background) ?? [] }
    /// What people say about it, where Settings asks for that: on Trakt, or on AniList for an anime.
    var talk: CommentsModel?
    var threads: ThreadsModel?
    /// What Letterboxd has of the film, and PublicMetaDB's list, where the profile uses them.
    var letterboxd: LetterboxdModel?
    var pmdb: PmdbStanding?
    @ObservationIgnored var pmdbChanging = false
    /// The addon's own trailers stand before TMDB's.
    var trailersFirst = false
    /// Settings: partly watched videos pick up where they were left.
    var resumes = true

    /// What the card that opened it calls it.
    @ObservationIgnored let asked: String

    init(ref: TitleRef) { self.ref = ref; asked = ref.id }

    var seasons: [Int] {
        let all = Set((meta?.videos ?? []).map(\.season))
        let main = all.filter { $0 > 0 }.sorted()
        return main + (all.contains(0) ? [0] : [])
    }

    var episodes: [Video] {
        (meta?.videos ?? []).filter { $0.season == season }.sorted { $0.episode < $1.episode }
    }

    var isAnime: Bool { Self.animeId(meta?.id ?? ref.id) || extras?.facts?.isAnime == true }
    private static func animeId(_ id: String) -> Bool { ["kitsu:", "mal:", "anilist:"].contains(where: id.hasPrefix) }

    /// Where it streams: an anime by Kitsu, which knows the services for it, else by TMDB.
    var services: [TitleFacts.Service] {
        if isAnime {
            guard animeAsked else { return [] }
            if let s = anime?.services, !s.isEmpty { return s }
        }
        return extras?.facts?.services ?? []
    }

    func load(_ model: AppModel) async {
        do {
            let m = try await model.meta(ref, by: nil, lately: true)
            meta = m
            ref = TitleRef(m).merging(ref)
            if model.browse?.sources(model.addons).strict == true { await sourced(model) }
        } catch {
            failed = meta == nil
        }
        await refresh(model)
        arrived = !ref.isMovie && meta != nil
        Task { await readElsewhere(model) }
        await more(model)
        await track(model)
        await readLists(model)
    }

    /// An anime's episodes change by the week: asked for again when Harbor is come back to, no more than hourly.
    func wake(_ model: AppModel) async {
        guard isAnime, !ref.isMovie, let was = meta, nowMs() - read > 3_600_000 else { return }
        read = nowMs()
        guard let m = try? await model.meta(ref), !m.videos.isEmpty, m.videos != was.videos else { return }
        withAnimation(Motion.quick) { meta?.videos = m.videos }
        await refresh(model)
    }
    @ObservationIgnored private var read = nowMs()

    /// Nothing was said of its episodes the first time.
    func askAgain(_ model: AppModel) async {
        guard let m = try? await model.meta(ref), !m.videos.isEmpty else { return }
        withAnimation(Motion.quick) { meta?.videos = m.videos }
        await refresh(model)
    }

    /// Ticks from Trakt, Simkl and PublicMetaDB, once they have answered.
    func readElsewhere(_ model: AppModel) async {
        guard let m = meta, await model.extras.lists.read(m) else { return }
        await retick(model)
    }

    /// And AniList's and MyAnimeList's, for the season that is looked at.
    func readLists(_ model: AppModel) async {
        guard let m = meta, isAnime, !ref.isMovie, await model.extras.lists.read(m, season: season, standing: standing) else { return }
        await retick(model)
    }

    private func retick(_ model: AppModel) async {
        guard let m = meta else { return }
        let now = await model.extras.lists.with(watched, m)
        guard now != watched else { return }
        withAnimation(Motion.quick) { watched = now; open(model, m) }
    }

    private func open(_ model: AppModel, _ m: Meta) {
        opening = model.opening(m, ref, place: place, watched: watched)
        guard !seasonPicked else { return }
        // Where somebody was looking when they left comes before where the show is at.
        let viewed = model.pointed(at: ref) == nil ? model.browse?.viewedSeasons[m.id] : nil
        season = viewed.flatMap { seasons.contains($0) ? $0 : nil } ?? opening?.episode.season ?? seasons.first ?? 1
    }

    /// The cast, titles like it, its age rating and scores: what TMDB and the rating services add.
    private func more(_ model: AppModel) async {
        guard let m = meta, let b = model.browse, extras == nil else { return }
        let kid = b.isKid
        if !kid { Task { let r = await b.ratings(m); withAnimation(Motion.quick) { ratings = r } } }
        guard let key = b.tmdbKey else {
            withAnimation(Motion.quick) { people = kid ? [] : m.cast.map { PersonRef(number: 0, name: $0, photo: nil) } }
            if let x = await b.freeCredits(m) {
                withAnimation(Motion.quick) {
                    extras = x
                    if !x.cast.isEmpty { people = x.cast.prefix(30).compactMap { c in c.id.map { PersonRef(number: $0, name: c.name, photo: c.photo, note: c.character) } } }
                }
            }
            Task { await fill(b, m) }
            if !kid { Task { await honours(m, b) } }
            return
        }
        async let found = b.tmdb.extras(key, m, region: b.browsing.options.region, kidsOn: kid ? b.browsing.clock.today : nil, options: b.browsing.options)
        async let part = b.browsing.series(of: m)
        let x = await found
        // Under strict sources the words were chosen already.
        let chosen = b.sources(model.addons)
        if let x, !chosen.strict {
            withAnimation(Motion.quick) {
                if x.translatesOverview { meta?.description = x.overview }
                if x.translatesName, let n = x.name { ref.name = n }
                if let l = x.logo { ref.logo = l } else if x.translatesName, b.browsing.options.art.differs { ref.logo = nil }
            }
        }
        let like = await b.browsing.gate.allowed(x?.related ?? []), recommended = Set((x?.related ?? []).prefix(x?.recommended ?? 0).map(\.id))
        self.like = (like, like.filter { recommended.contains($0.id) }.count)
        withAnimation(Motion.quick) {
            extras = x
            if !kid {
                var had = Set<Int>()
                people = (x?.cast ?? []).compactMap { c in c.id.flatMap { had.insert($0).inserted ? PersonRef(number: $0, name: c.name, photo: c.photo, note: c.character) : nil } }
            }
            if !kid, people.isEmpty || (chosen.strict && !chosen.tmdbLeads(.cast) && !m.cast.isEmpty) { people = m.cast.map { PersonRef(number: 0, name: $0, photo: nil) } }
            var seen = Set(people.map(\.id))
            if people.first?.number != 0 { people = people.filter { seen.remove($0.id) != nil } }
            related = like.map(TitleRef.init)
        }
        // Its prizes come from slow places: the page's marks and lists don't wait for them.
        if !kid { Task { await honours(m, b) } }
        Task { await fill(b, m) }
        if !kid { Task { await backgrounds(m, b) }; Task { await explain(m, b) } }
        let s = await part
        if let s, s.parts.count > 1 { withAnimation(Motion.quick) { series = s } }
    }

    /// fanart.tv's logo and picture, where nobody else had one.
    private func fill(_ b: BrowseSession, _ m: Meta) async {
        guard let f = b.fanart, app.map({ b.sources($0.addons).strict }) == false, ref.logo == nil || ref.background == nil,
              let art = await b.browsing.fanart(of: m, tmdb: extras?.tmdbId, from: f) else { return }
        withAnimation(Motion.quick) {
            // Under a translated name, a logo in English would say another.
            if ref.logo == nil, extras?.translatesName != true || !b.browsing.options.art.differs { ref.logo = art.logo }
            if ref.background == nil { ref.background = art.backdrop }
        }
    }

    /// The work it is based on; for a film also what it was shot on, and who talked about it. An anime has none of these.
    private func backgrounds(_ m: Meta, _ b: BrowseSession) async {
        guard let f = extras?.facts, !isAnime else { return }
        let imdb = (m.imdbId ?? m.id).hasPrefix("tt") ? String((m.imdbId ?? m.id).prefix { $0 != ":" }) : nil
        let year = (m.releaseInfo ?? ref.releaseInfo).flatMap { Int($0.prefix(4)) }, film = ref.isMovie, from = b.backgrounds
        let original = f.lines.first { $0.label == "Original title" }.flatMap { if case .text(let t) = $0.value { t } else { nil } }
        let directors = f.credits.first { ["Director", "Directors"].contains($0.label) }?.people.map(\.name) ?? []
        async let work = from.adaptation(of: imdb ?? "")
        async let made = film ? from.production(title: m.name, original: original, year: year, imdb: imdb) : nil
        async let talks = film ? from.talks(title: m.name, original: original, year: year, directors: directors) : []
        let all = await (work, made, talks)
        withAnimation(Motion.quick) { background.adaptation = all.0; background.production = all.1; background.talks = all.2 }
    }

    /// The ones by the same people or from the same work come first in the titles like it, and say so (use-graph-reasons.ts).
    private func explain(_ m: Meta, _ b: BrowseSession) async {
        guard !isAnime, !like.all.isEmpty, (m.imdbId ?? m.id).hasPrefix("tt") else { return }
        let imdb = String((m.imdbId ?? m.id).prefix { $0 != ":" })
        async let work = b.backgrounds.adaptation(of: imdb)
        async let crew = b.backgrounds.sharedCrew(of: imdb)
        let found = await TitleReason.of(work, crew)
        guard like.all.contains(where: { found[$0.id] != nil }) else { return }
        withAnimation(Motion.quick) { reasons = found; related = TitleReason.ordered(like.all, first: like.first, by: found).map(TitleRef.init) }
    }

    /// Its prizes and, for an anime, what AniList and Kitsu add.
    private func honours(_ m: Meta, _ b: BrowseSession) async {
        let imdb = (m.imdbId ?? m.id).hasPrefix("tt") ? String((m.imdbId ?? m.id).prefix { $0 != ":" }) : nil
        let year = (m.releaseInfo ?? ref.releaseInfo).flatMap { Int($0.prefix(4)) }, series = !ref.isMovie
        let history = b.extras.history, lists = b.extras.lists
        async let won = history.of(imdb: imdb, title: m.name, year: year, series: series, wikidata: b.wikidata)
        async let listed = lists.places(imdb: imdb ?? "", series: series)
        let said = await lists.accolades(imdb: imdb ?? "")
        withAnimation(Motion.quick) { accolades = said }
        if isAnime {
            if series {
                tellsStory = !b.browsing.options.translateOverviews
                Task { let all = await b.browsing.franchise(of: m, facts: extras?.facts); franchise = all; look(at: seasonStart) }
            }
            Task { let s = await b.animeScores(m, facts: extras?.facts); withAnimation(Motion.quick) { animeScores = s } }
            let a = await b.browsing.animeDetails(of: m, facts: extras?.facts)
            let theirs = await history.ofAnime([m.name, a?.english, a?.romaji].compactMap { $0 } + (a?.synonyms ?? []), year: year)
            withAnimation(Motion.quick) { anime = a; animeAsked = true; animeAwards = theirs }
        }
        let (w, l) = await (won, listed)
        withAnimation(Motion.quick) { awards = w; places = l }
    }

    @ObservationIgnored private var seasonStart: String?
    /// The season that is chosen began on this day.
    func look(at start: String?) {
        seasonStart = start
        let now = FranchiseEntry.of(season: start, in: franchise, anchor: ref.id)
        if now != seasonEntry { withAnimation(Motion.screen) { seasonEntry = now } }
    }
    /// A translated story stays: the season's own is in English.
    var story: String { (tellsStory ? seasonEntry?.meta.description?.nilIfBlank : nil) ?? meta?.description ?? ref.description ?? "" }

    /// The page's words and pictures from the sources the profile put first.
    private func sourced(_ model: AppModel) async {
        guard let m = meta, let b = model.browse else { return }
        let x: TitleExtras? = if let key = b.tmdbKey { await b.tmdb.extras(key, m, region: b.browsing.options.region, options: b.browsing.options) } else { nil }
        let s = b.sources(model.addons)
        let art: FanartPictures? = if let f = b.fanart { await b.browsing.fanart(of: m, tmdb: x?.tmdbId, from: f) } else { nil }
        let now = await s.resolve(m, client: model.client, tmdb: x, fanart: art)
        trailersFirst = !s.tmdbLeads(.trailers)
        withAnimation(Motion.quick) {
            meta = now
            ref.name = now.name
            ref.background = now.background ?? ref.background
            ref.logo = now.logo
        }
    }

    func refresh(_ model: AppModel) async {
        guard let m = meta else { return }
        app = model
        resumes = model.flag("resumePlayback")
        place = await model.place(of: ref, imdb: m.imdbId)
        let w = await model.watched(m, place: place)
        watched = await model.extras.lists.with(w.episodes, m)
        filmWatched = w.film
        if !ref.isMovie { open(model, m) }
    }

    /// Where a film or episode was left, when it is the one asked about and not finished.
    func resumeMs(_ videoId: String) -> Int? {
        resumes ? app?.leftMs(ref, videoId: ref.isMovie ? ref.id : videoId, imdb: meta?.imdbId) : nil
    }

    /// How much of an episode was seen; nil where it wasn't begun.
    func part(_ e: EpisodeItem) -> Double? {
        guard let m = meta, !watched.contains(e.video.key), let share = app?.watching.share(m, e.video, runtime: e.runtime), share > 0 else { return nil }
        return share
    }
    /// When it was last watched, or left.
    func seenAt(_ e: EpisodeItem) -> Int? {
        guard let m = meta else { return nil }
        let ids = Set([ref.id, m.id, m.imdbId].compactMap { $0 })
        return app?.watching.left(Array(ids), SeasonEpisode(season: e.video.season, episode: e.video.episode), aired: e.video.place)?.t
    }
    @ObservationIgnored private weak var app: AppModel?
}

extension TitleRef {
    /// Details that arrived win; what the card already had fills what they lack. The pictures stay
    /// the card's: the page has grown out of them.
    func merging(_ card: TitleRef) -> TitleRef {
        var t = self
        t.poster = card.poster ?? t.poster
        t.background = card.background ?? t.background
        t.logo = t.logo ?? card.logo
        t.origin = card.origin ?? t.origin
        return t
    }
}
