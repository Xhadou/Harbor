import HarborKit
import Observation
import SwiftUI

/// One line or card of a show's list.
struct EpisodeItem: Identifiable, Hashable {
    var video: Video
    var runtime: Int?
    var score: Double?
    /// IMDb's rather than TMDB's.
    var imdb = false
    /// Its number through the whole show, where that is known.
    var absolute: Int?
    /// Its place in the whole count, where all episodes stand in one.
    var counted: Int?
    var number: Int { counted ?? video.episode }
    /// Not from the book it follows: an anime's fans skip it.
    var filler = false
    var id: String { video.id }
}

/// What a show's list has besides its addon's episodes (series-episodes.tsx): better words and stills,
/// scores, other orders of the same episodes, the hidden ones and the search.
@MainActor
@Observable
final class EpisodesModel {
    enum Layout: String, CaseIterable { case list, strip, grid }
    enum Group: Hashable { case season(Int), arc(String), ordered(Int) }

    /// What the menu beside the heading lists.
    struct GroupItem: Identifiable, Equatable {
        var group: Group
        var id: String { "\(group)" }
        var name: String
        /// "Season 2", where the name is another.
        var pill: String?
        var note: String
        var special = false
        var number: Int?
        var count = 0
        /// Its first and last day.
        var from: String?, to: String?
        /// "New" or "Ongoing" beside the name.
        var tag: String?
        var isNew = false
    }

    private(set) var show: String?
    private(set) var arcs: [StoryArc] = []
    private(set) var kinds: [(kind: TvdbOrder.Kind, name: String)] = []
    private(set) var order: TvdbOrder?
    private var putAside: Set<String> = []
    /// "Hide and skip episodes" is on; without it what was hidden before is simply there again.
    var hidesSome = false
    var hidden: Set<String> { hidesSome ? putAside : [] }
    var showsHidden = false
    var byArc = false
    private(set) var arc: String?
    private(set) var ordered: Int?
    var searching = false { didSet { if !searching { query = ""; asksAi = false } } }
    var query = "" { didSet { if asksAi, query != oldValue { forgetAnswer() } } }

    /// What came of asking a model which episode is meant.
    enum Answer: Equatable { case none, asking, found([SeasonEpisode]), missed }
    /// The search asks the profile's model instead of matching words.
    var asksAi = false { didSet { if asksAi != oldValue { forgetAnswer() } } }
    private(set) var answer = Answer.none
    @ObservationIgnored private var asking: Task<Void, Never>?
    /// A list of matches takes the place of the season's.
    var finds: Bool { searching && !query.trimmingCharacters(in: .whitespaces).isEmpty && (!asksAi || answer != .none) }
    private(set) var gathering = false
    private var notes: [Int: [Int: EpisodeNote]] = [:]
    private var scores: [String: Double] = [:]
    private var names: [Int: String] = [:]
    /// By their numbers through the show.
    private var fillers: Set<Int> = []
    /// The seasons' pictures and stories, for the shelf above an anime's episodes.
    private(set) var looks: [Int: SeasonLook] = [:]
    private var stories: [Int: SeasonStory] = [:]
    private(set) var telling: Int?
    private var listedSeasons: [TmdbSeason] = []
    /// The page of a long season somebody turned to, for as long as that season is the one shown.
    private var turned: (list: String, page: Int)?
    /// The card that has opened over the strip or the grid.
    let peek = EpisodePeek()
    /// Fifty at a time: in the grid.
    @ObservationIgnored var inPages = false
    @ObservationIgnored var newestFirst = false
    /// How many stand side by side; nil in a strip.
    @ObservationIgnored var columns: Int? = 1

    /// It is known who to ask about the show.
    private(set) var ready = false
    /// The addon counts or words them its own way: TMDB only fills what is missing.
    @ObservationIgnored private var own = false
    @ObservationIgnored private var asked: Set<Int> = []
    @ObservationIgnored private var imdb: String?
    @ObservationIgnored private var remote: String?
    @ObservationIgnored private var hiding: HiddenEpisodes?
    /// The episodes by where they aired.
    @ObservationIgnored private var placed: (count: Int, by: [SeasonEpisode: Video]) = (-1, [:])
    /// Only what the installed addons say is wanted.
    @ObservationIgnored private var strict = false
    /// An anime addon's entry: a part of a show, or all of it as one season.
    @ObservationIgnored private var isEntry = false
    @ObservationIgnored private var session: BrowseSession?
    @ObservationIgnored private var turn = 0

    // MARK: Loading

    func load(_ title: TitleModel, _ model: AppModel) async {
        guard let b = model.browse, !b.isKid, let m = title.meta, !title.ref.isMovie, session == nil else { return }
        session = b
        hiding = model.active.map { HiddenEpisodes(model.store, profile: $0.syncId) }
        putAside = hiding?.of(m.id) ?? []
        let tt = m.imdbId ?? m.id
        imdb = tt.hasPrefix("tt") ? String(tt.prefix { $0 != ":" }) : nil
        strict = b.sources(model.addons).strict
        isEntry = m.videos.contains { $0.aired != nil || $0.place == nil }
        if let key = b.tmdbKey, let found = await b.tmdb.showId(key, m) { show = found; own = strict }
        remote = imdb ?? show
        ready = true
        for s in asked { fetch(s) }
        async let order: Void = reorder(title, model)
        async let kinds: Void = findKinds(title, model)
        if let show {
            let named = strict ? [:] : await b.episodes.seasonNames(show), all = strict ? [] : await b.episodes.seasons(show)
            withAnimation(Motion.quick) { names = named; listedSeasons = all }
            if model.flag("episodeArcGroups") {
                let found = await b.episodes.arcs(show)
                withAnimation(Motion.quick) { arcs = found }
            }
        }
        _ = await (order, kinds)
    }

    /// A season's words and scores, once it is looked at.
    func need(_ v: Video) { if let s = v.place?.season { need(s) } }

    func need(season: Int, of title: TitleModel) {
        for s in Set((title.meta?.videos ?? []).filter { $0.season == season }.compactMap(\.place?.season)) where !isEntry { need(s) }
    }

    private func need(_ season: Int) {
        guard asked.insert(season).inserted, ready else { return }
        fetch(season)
    }

    private func fetch(_ season: Int) {
        guard let b = session else { return }
        let imdb = imdb, show = show
        if let show {
            Task {
                let got = await b.episodes.season(show, season)
                if got.isEmpty { asked.remove(season) } else { withAnimation(Motion.quick) { notes[season] = got } }
            }
        }
        Task {
            let got = await b.episodes.scores(imdb: imdb, season: season, omdbKey: b.omdbKey)
            if !got.isEmpty { withAnimation(Motion.quick) { scores.merge(got) { $1 } } }
        }
    }

    // MARK: TheTVDB's orders

    private func wantsTvdb(_ model: AppModel) -> Bool { model.setting("episodeOrderProvider")?.string != "tmdb" }

    /// Without a key of the profile's own Harbor's service asks for anime only.
    private func tvdb(_ title: TitleModel) -> Tvdb? { session.flatMap { $0.tvdb.hasKey || title.isAnime && !strict ? $0.tvdb : nil } }

    /// TMDB says it is anime, which the id didn't tell.
    func turnedOutAnime(_ title: TitleModel, _ model: AppModel) async {
        guard ready, order == nil, kinds.isEmpty, session?.tvdb.hasKey == false else { return }
        async let order: Void = reorder(title, model)
        async let kinds: Void = findKinds(title, model)
        _ = await (order, kinds)
    }

    private func kind(_ model: AppModel) -> TvdbOrder.Kind? {
        wantsTvdb(model) ? TvdbOrder.Kind(setting: model.setting("tvdbSeasonType")?.string ?? "aired") : nil
    }

    private func findKinds(_ title: TitleModel, _ model: AppModel) async {
        guard let t = tvdb(title), let remote, wantsTvdb(model), model.flag("tvdbOrderPanel") else { return }
        let found = await t.kinds(remote)
        withAnimation(Motion.quick) { kinds = found }
    }

    private func reorder(_ title: TitleModel, _ model: AppModel) async {
        turn += 1
        let now = turn
        guard let t = tvdb(title), let remote, let kind = kind(model) else { return withAnimation(Motion.quick) { order = nil } }
        let language = Tvdb.language(session?.browsing.options.language ?? "")
        let all = await t.order(remote, kind, language: language), found = all.flatMap { own($0, title) }
        guard now == turn else { return }
        withAnimation(Motion.quick) {
            order = found
            ordered = found.flatMap { o in
                if let n = session?.viewedSeasons[title.meta?.id ?? ""], o.seasons.contains(where: { $0.number == n }) { return n }
                let at = title.opening?.episode.place
                return (o.seasons.first { s in at.map { a in s.episodes.contains { $0.season == a.season && $0.episode == a.episode } } ?? false } ?? o.seasons.first)?.number
            }
        }
        guard let all, found != nil, !all.named else { return }
        let named = await t.named(all, remote, language: language)
        if now == turn { withAnimation(Motion.quick) { order = own(named, title) } }
    }

    private func own(_ o: TvdbOrder, _ title: TitleModel) -> TvdbOrder? {
        isEntry ? o.of(title.meta?.videos ?? [], rest: tr("Extras")) : o
    }

    func pick(_ kind: TvdbOrder.Kind?, _ title: TitleModel, _ model: AppModel) {
        model.change("tvdbSeasonType", .string(kind?.rawValue ?? "tmdb"))
        Task { await reorder(title, model) }
    }

    /// Whose order it is, for the menu.
    func isPicked(_ kind: TvdbOrder.Kind?, _ model: AppModel) -> Bool { self.kind(model) == kind }

    // MARK: What is listed

    private func listed(_ season: Int, _ episode: Int, _ title: TitleModel) -> Video? {
        let all = title.meta?.videos ?? []
        if placed.count != all.count {
            placed = (all.count, Dictionary(all.compactMap { v in v.place.map { ($0, v) } }) { a, _ in a })
        }
        return placed.by[SeasonEpisode(season: season, episode: episode)]
    }

    /// The episodes under the addon's own numbers.
    private func own(_ list: [SeasonEpisode], _ title: TitleModel) -> [EpisodeItem] {
        let all = Dictionary((title.meta?.videos ?? []).map { ($0.key, $0) }) { a, _ in a }
        return list.compactMap { all[$0.key].map { item($0) } }
    }

    private func video(_ season: Int, _ episode: Int, _ title: TitleModel) -> Video {
        listed(season, episode, title) ?? Video(id: "\(imdb ?? title.meta?.id ?? title.ref.id):\(season):\(episode)", season: season, episode: episode)
    }

    private func item(_ v: Video, over: EpisodeNote? = nil, absolute: Int? = nil) -> EpisodeItem {
        let at = v.place, note = at.flatMap { notes[$0.season]?[$0.episode] }, score = at.flatMap { scores[$0.key] }
        var shown = v.noted(note, own: own)
        // TheTVDB's words come before TMDB's, where it has any.
        if let over { shown = shown.noted(over); if note?.still != nil || v.thumbnail != nil { shown.thumbnail = note?.still ?? v.thumbnail } }
        return EpisodeItem(video: shown, runtime: over?.runtime ?? note?.runtime, score: score ?? note?.vote, imdb: score != nil, absolute: absolute, counted: isOneCount ? absolute : nil, filler: !fillers.isEmpty && fillers.contains(absolute ?? (v.season <= 1 ? v.episode : 0)))
    }

    var isReordered: Bool { byArc && !arcs.isEmpty || order != nil }
    private var arcNow: StoryArc? { byArc ? arcs.first { $0.id == arc } ?? arcs.first : nil }
    private var seasonNow: TvdbOrder.Season? { order.flatMap { o in o.seasons.first { $0.number == ordered } ?? o.seasons.first } }

    func items(_ title: TitleModel, newest: Bool = false, hides: Bool = true) -> [EpisodeItem] {
        var list: [EpisodeItem]
        if let a = arcNow { list = a.episodes.map { item(video($0.season, $0.episode, title)) } }
        else if let s = seasonNow, s.number == TvdbOrder.rest { list = own(s.episodes.map { SeasonEpisode(season: $0.season, episode: $0.episode) }, title) }
        else if let s = seasonNow { list = s.episodes.map { item(video($0.season, $0.episode, title), over: $0.note, absolute: $0.absolute) } }
        else { list = title.episodes.map { item($0) }; if newest { list.reverse() } }
        var seen = Set<String>()
        return list.filter { seen.insert($0.id).inserted && (!hides || showsHidden || !hidden.contains($0.video.key)) }
    }

    private func forgetAnswer() {
        asking?.cancel(); asking = nil
        if answer != .none { withAnimation(Motion.quick) { answer = .none } }
    }

    func ask(_ title: TitleModel) {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard asksAi, !q.isEmpty, let ai = session?.ai, answer != .asking else { return }
        asking?.cancel()
        withAnimation(Motion.quick) { answer = .asking }
        asking = Task {
            // The model goes by what the episodes are about, so every season's words come first.
            await gather(title)
            let all = (title.meta?.videos ?? []).map { item($0).video }
            let got = (try? await ai.episodes(q, of: title.meta?.name ?? title.ref.name, among: all)) ?? []
            guard !Task.isCancelled else { return }
            withAnimation(Motion.quick) { answer = got.isEmpty ? .missed : .found(got) }
        }
    }

    func found(_ title: TitleModel) -> [EpisodeItem] {
        if asksAi {
            switch answer {
            case .none, .asking: return []
            case .found(let l): return own(l, title)
            case .missed: break
            }
        }
        return EpisodeRules.matching((title.meta?.videos ?? []).map { item($0).video }, query).map { v in EpisodeItem(video: v) }
    }

    /// The words of every season, for the search to look through.
    func gather(_ title: TitleModel) async {
        guard let b = session, let show, !gathering else { return }
        let missing = Set((title.meta?.videos ?? []).compactMap(\.place?.season)).filter { $0 > 0 && notes[$0] == nil }.sorted()
        guard !missing.isEmpty else { return }
        gathering = true
        for start in stride(from: 0, to: missing.count, by: 4) where searching {
            await withTaskGroup(of: (Int, [Int: EpisodeNote]).self) { g in
                for s in missing[start..<min(start + 4, missing.count)] { g.addTask { (s, await b.episodes.season(show, s)) } }
                for await (s, got) in g where !got.isEmpty { notes[s] = got }
            }
        }
        withAnimation(Motion.quick) { gathering = false }
    }

    // MARK: Groups

    func group(_ title: TitleModel) -> Group { arcNow.map { .arc($0.id) } ?? seasonNow.map { .ordered($0.number) } ?? .season(title.season) }

    static func seasonName(_ n: Int) -> String { n == 0 ? tr("Specials") : tr("Season {n}", ["n": n]) }

    func groups(_ title: TitleModel) -> [GroupItem] {
        if byArc, !arcs.isEmpty { return arcs.map { .init(group: .arc($0.id), name: $0.name, note: episodeCount($0.episodes.count)) } }
        func named(_ n: Int, _ name: String?) -> (String, String?) {
            guard let name, !EpisodeRules.isGenericSeason(name, n) else { return (Self.seasonName(n), nil) }
            return (name, n > 0 ? Self.seasonName(n) : nil)
        }
        if let order {
            return order.seasons.map { s in
                if s.name == "All Episodes" { return .init(group: .ordered(s.number), name: tr("All Episodes"), note: episodeCount(s.episodes.count)) }
                let (name, pill) = named(s.number, s.isGeneric && order.kind == .aired ? names[s.number] ?? s.name : s.name)
                let d = s.dates, runs = SeasonDays.isRunning(until: d?.to, clock)
                return .init(group: .ordered(s.number), name: name, pill: pill, note: [episodeCount(s.episodes.count), EpisodeText.months(d?.from, d?.to, runs: runs)].compactMap { $0 }.joined(separator: " · "), special: s.number <= 0,
                             number: s.number, count: s.episodes.count, from: d?.from, to: d?.to, tag: runs ? tr("Ongoing") : nil)
            }
        }
        let by = Dictionary(grouping: title.meta?.videos ?? [], by: \.season)
        return title.seasons.map { n in
            let all = by[n] ?? [], (name, pill) = named(n, isEntry ? nil : names[n])
            let days = all.compactMap(\.released), year = days.min().map { String($0.prefix(4)) }, new = SeasonDays.isNew(n, in: title.meta?.videos ?? [], clock)
            let ahead = title.isAnime && n > 0 && !all.isEmpty && all.allSatisfy { v in v.released.map { EpisodeDates.isUpcoming($0, clock) } ?? true }
            return .init(group: .season(n), name: name, pill: pill, note: [episodeCount(all.count), year ?? (ahead ? tr("TBA") : nil)].compactMap { $0 }.joined(separator: " · "), special: n == 0,
                         number: n, count: all.count, from: days.min(), to: days.max(), tag: ahead ? tr("Upcoming") : new ? tr("New") : nil, isNew: new)
        }
    }

    /// The day the season that is looked at began.
    func began(_ title: TitleModel) -> String? {
        if arcNow != nil { return nil }
        if let s = seasonNow { return s.dates?.from }
        return title.episodes.compactMap(\.released).min()
    }

    private var clock: BrowseClock { session?.browsing.clock ?? BrowseClock() }

    /// The season before or after; specials are only come to by name (season-stepper.tsx).
    func beside(_ by: Int, _ title: TitleModel) -> Group? {
        let all = groups(title).filter { !$0.special }, now = group(title)
        guard let i = all.firstIndex(where: { $0.group == now }) else { return by > 0 ? all.first?.group : nil }
        return all.indices.contains(i + by) ? all[i + by].group : nil
    }

    func pick(_ g: Group, _ title: TitleModel) {
        title.seasonPicked = true
        peek.close()
        let all = groups(title), now = group(title)
        if let a = all.firstIndex(where: { $0.group == now }), let b = all.firstIndex(where: { $0.group == g }) { way = b < a ? -1 : 1 }
        if let id = title.meta?.id { switch g { case .season(let n), .ordered(let n): session?.viewedSeasons[id] = n; case .arc: break } }
        withAnimation(Motion.quick) {
            switch g {
            case .season(let n): title.season = n
            case .arc(let id): arc = id
            case .ordered(let n):
                ordered = n
                if !isEntry, title.seasons.contains(n), order?.kind == .aired { title.season = n }
            }
        }
    }

    // MARK: Hidden and watched

    func hide(_ v: Video, of title: TitleModel, _ on: Bool) {
        hiding?.set(title.meta?.id ?? title.ref.id, v, on)
        withAnimation(Motion.pick(Motion.open, reduce: System.reducesMotion)) {
            if on { putAside.insert(v.key) } else { putAside.remove(v.key) }
            if putAside.isEmpty { showsHidden = false }
        }
    }

    /// Those of a season that are out.
    func out(_ title: TitleModel) -> [SeasonEpisode] {
        title.episodes.last.map { EpisodeRules.upTo($0, in: title.episodes, now: nowMs()) } ?? []
    }

    func mark(_ list: [SeasonEpisode], _ on: Bool, _ title: TitleModel, _ model: AppModel) {
        guard let m = title.meta, !list.isEmpty, let w = model.presser else { return }
        Task {
            guard await model.setWatched(m, episodes: list, on: on, by: w) else { return model.say(tr("Couldn't save the change. Try again."), "exclamationmark.triangle", to: w.profile.syncId) }
            let keys = list.map(\.key)
            withAnimation(Motion.quick) { if on { title.watched.formUnion(keys) } else { title.watched.subtract(keys) } }
        }
    }

    // MARK: Pages of a long season

    private func list(_ title: TitleModel) -> String { "\(group(title)) \(shelfKind) \(newestFirst)" }

    /// All episodes in one count.
    private var isOneCount: Bool { shelfKind == .absolute || shelfKind == .tvdbabsolute }

    /// The one that is open: with the episode the show is at, until somebody turns.
    func page(_ items: [EpisodeItem], _ title: TitleModel) -> Int {
        if let t = turned, t.list == list(title) { return min(t.page, EpisodePages.count(items.count) - 1) }
        return EpisodePages.page(at: title.opening.flatMap { o in items.firstIndex { $0.id == o.episode.id } })
    }

    func turn(to page: Int, _ title: TitleModel) {
        peek.close()
        withAnimation(Motion.quick) { turned = (list(title), page) }
    }

    /// What stands on the page of them that is open.
    func shown(_ items: [EpisodeItem], _ title: TitleModel) -> [EpisodeItem] {
        inPages && items.count > EpisodePages.size ? Array(items[EpisodePages.range(page(items, title), of: items.count)]) : items
    }

    // MARK: An anime's seasons as a shelf

    /// The numbered ones and the specials; none where all episodes stand in one count, or by story.
    func shelf(_ title: TitleModel, _ model: AppModel) -> [GroupItem] {
        guard title.isAnime, model.active?.kid != true, model.flag("tvdbSeasonExplorer"), !(byArc && !arcs.isEmpty), (title.meta?.videos.count ?? 0) > 1 else { return [] }
        if isOneCount { return [] }
        return groups(title).filter { ($0.number ?? -1) >= 0 }
    }

    /// Which way the last pick went along them.
    @ObservationIgnored private(set) var way: CGFloat = 1
    func runs(_ s: GroupItem) -> Bool { SeasonDays.isRunning(until: s.to, clock) }
    var shelfKind: TvdbOrder.Kind { order?.kind ?? .aired }

    /// TMDB counts other orders differently: only the aired one's seasons are the same there.
    private func listed(_ n: Int) -> TmdbSeason? { shelfKind == .aired ? listedSeasons.first { $0.number == n } : nil }

    func look(_ n: Int, _ title: TitleModel) -> SeasonLook {
        var l = looks[n] ?? SeasonLook()
        l.poster = l.poster ?? listed(n)?.poster ?? title.ref.poster
        return l
    }

    func story(_ n: Int) -> String? { stories[n]?.text ?? (telling == n ? nil : listed(n)?.overview) }

    func openShelf(_ title: TitleModel) async {
        let kind = shelfKind
        stories = [:]
        guard let t = tvdb(title), let remote else { return }
        let found = await t.looks(remote, kind, language: Tvdb.language(session?.browsing.options.language ?? ""))
        if kind == shelfKind { withAnimation(Motion.quick) { looks = found } }
    }

    /// What the season that is looked at is about.
    func tell(_ n: Int, _ title: TitleModel) async {
        guard stories[n] == nil, let b = session, let remote else { return }
        telling = n
        defer { if telling == n { withAnimation(Motion.quick) { telling = nil } } }
        let o = b.browsing.options, language = o.translateOverviews && !o.language.isEmpty ? o.language : "en", kind = shelfKind, book = b.episodes, t = tvdb(title), show = strict || kind != .aired ? nil : show
        async let theirs = t?.story(remote, kind, season: n, language: language)
        async let tmdb = show == nil ? nil : book.story(show!, season: n, language: language)
        let all = await [theirs, tmdb, SeasonStory(listed(n)?.overview)]
        guard !Task.isCancelled, let best = SeasonStory.best(all, in: String(language.lowercased().prefix { $0 != "-" })) else { return }
        withAnimation(Motion.quick) { stories[n] = best }
    }

    // MARK: Fillers

    func markFillers(_ title: TitleModel) async {
        guard fillers.isEmpty, title.isAnime, !title.ref.isMovie, let b = session, let a = title.anime else { return }
        let year = (title.meta?.releaseInfo ?? title.ref.releaseInfo).flatMap { Int($0.prefix(4)) }
        let found = await b.fillers.of([a.english, title.meta?.name, a.romaji].compactMap { $0 } + a.synonyms, year: year)
        if !found.isEmpty { withAnimation(Motion.quick) { fillers = found } }
    }
}
