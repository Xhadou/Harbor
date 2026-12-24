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
    struct GroupItem: Identifiable {
        var id: Group
        var name: String
        /// "Season 2", where the name is another.
        var pill: String?
        var note: String
        var special = false
    }

    private(set) var show: String?
    private(set) var arcs: [StoryArc] = []
    private(set) var kinds: [(kind: TvdbOrder.Kind, name: String)] = []
    private(set) var order: TvdbOrder?
    private(set) var hidden: Set<String> = []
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
    /// How many stand side by side; nil in a strip.
    @ObservationIgnored var columns: Int? = 1

    @ObservationIgnored private var ready = false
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
        hidden = hiding?.of(m.id) ?? []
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
            let named = strict ? [:] : await b.episodes.seasonNames(show)
            withAnimation(Motion.quick) { names = named }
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

    private func item(_ v: Video, over: EpisodeNote? = nil) -> EpisodeItem {
        let at = v.place, note = at.flatMap { notes[$0.season]?[$0.episode] }, score = at.flatMap { scores[$0.key] }
        var shown = v.noted(note, own: own)
        // TheTVDB's words come before TMDB's, where it has any.
        if let over { shown = shown.noted(over); if note?.still != nil || v.thumbnail != nil { shown.thumbnail = note?.still ?? v.thumbnail } }
        return EpisodeItem(video: shown, runtime: over?.runtime ?? note?.runtime, score: score ?? note?.vote, imdb: score != nil)
    }

    var isReordered: Bool { byArc && !arcs.isEmpty || order != nil }
    private var arcNow: StoryArc? { byArc ? arcs.first { $0.id == arc } ?? arcs.first : nil }
    private var seasonNow: TvdbOrder.Season? { order.flatMap { o in o.seasons.first { $0.number == ordered } ?? o.seasons.first } }

    func items(_ title: TitleModel, newest: Bool = false, hides: Bool = true) -> [EpisodeItem] {
        var list: [EpisodeItem]
        if let a = arcNow { list = a.episodes.map { item(video($0.season, $0.episode, title)) } }
        else if let s = seasonNow, s.number == TvdbOrder.rest { list = own(s.episodes.map { SeasonEpisode(season: $0.season, episode: $0.episode) }, title) }
        else if let s = seasonNow { list = s.episodes.map { item(video($0.season, $0.episode, title), over: $0.note) } }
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
        if byArc, !arcs.isEmpty { return arcs.map { .init(id: .arc($0.id), name: $0.name, note: episodeCount($0.episodes.count)) } }
        func named(_ n: Int, _ name: String?) -> (String, String?) {
            guard let name, !EpisodeRules.isGenericSeason(name, n) else { return (Self.seasonName(n), nil) }
            return (name, n > 0 ? Self.seasonName(n) : nil)
        }
        if let order {
            return order.seasons.map { s in
                if s.name == "All Episodes" { return .init(id: .ordered(s.number), name: tr("All Episodes"), note: episodeCount(s.episodes.count)) }
                let (name, pill) = named(s.number, s.isGeneric && order.kind == .aired ? names[s.number] ?? s.name : s.name)
                let years = s.dates.map { d in d.from.prefix(4) == d.to.prefix(4) ? String(d.from.prefix(4)) : "\(d.from.prefix(4))–\(d.to.prefix(4))" }
                return .init(id: .ordered(s.number), name: name, pill: pill, note: [episodeCount(s.episodes.count), years].compactMap { $0 }.joined(separator: " · "), special: s.number <= 0)
            }
        }
        let by = Dictionary(grouping: title.meta?.videos ?? [], by: \.season)
        return title.seasons.map { n in
            let all = by[n] ?? [], (name, pill) = named(n, isEntry ? nil : names[n])
            let year = all.compactMap(\.released).min().map { String($0.prefix(4)) }
            return .init(id: .season(n), name: name, pill: pill, note: [episodeCount(all.count), year].compactMap { $0 }.joined(separator: " · "), special: n == 0)
        }
    }

    /// The day the season that is looked at began.
    func began(_ title: TitleModel) -> String? {
        if arcNow != nil { return nil }
        if let s = seasonNow { return s.dates?.from }
        return title.episodes.compactMap(\.released).min()
    }

    func pick(_ g: Group, _ title: TitleModel) {
        title.seasonPicked = true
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
        withAnimation(Motion.pick(Motion.open, reduce: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)) {
            if on { hidden.insert(v.key) } else { hidden.remove(v.key) }
            if hidden.isEmpty { showsHidden = false }
        }
    }

    /// Those of a season that are out.
    func out(_ title: TitleModel) -> [SeasonEpisode] {
        title.episodes.last.map { EpisodeRules.upTo($0, in: title.episodes, now: nowMs()) } ?? []
    }

    func mark(_ list: [SeasonEpisode], _ on: Bool, _ title: TitleModel, _ model: AppModel) {
        guard let m = title.meta, !list.isEmpty else { return }
        Task {
            guard await model.setWatched(m, episodes: list, on: on) else { return model.say(tr("Couldn't save the change. Try again."), "exclamationmark.triangle") }
            let keys = list.map(\.key)
            withAnimation(Motion.quick) { if on { title.watched.formUnion(keys) } else { title.watched.subtract(keys) } }
        }
    }
}
