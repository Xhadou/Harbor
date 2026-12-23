import Foundation

// Where one title stands on the profile's trackers, for its page and its card's menu
// (add-to-mal-button.tsx, overflow-sync-items.tsx, drop-show-eligibility.ts, media-provider-actions.ts).

/// The numbers a title goes by there.
public struct TrackedIds: Hashable, Sendable {
    public var imdb: String?
    public var tmdb: Int?
    public var mal: Int?
    public var aniList: Int?
    public var kitsu: Int?
    public var isMovie: Bool
    public var isAnime: Bool

    public init(imdb: String? = nil, tmdb: Int? = nil, mal: Int? = nil, aniList: Int? = nil, kitsu: Int? = nil, isMovie: Bool, isAnime: Bool) {
        self.imdb = imdb; self.tmdb = tmdb; self.mal = mal; self.aniList = aniList; self.kitsu = kitsu; self.isMovie = isMovie; self.isAnime = isAnime
    }

    /// Simkl has an anime by its season, which MyAnimeList's number names; anything else by the show.
    var simkl: JSON.Object? {
        if isAnime, let mal { return ["mal": JSON(mal)] }
        return trakt
    }

    var trakt: JSON.Object? {
        var ids = JSON.Object()
        if let imdb { ids["imdb"] = .string(imdb) }
        if let tmdb { ids["tmdb"] = JSON(tmdb) }
        return ids.isEmpty ? nil : ids
    }
}

public struct TitleStanding: Hashable, Sendable {
    public var ids: TrackedIds
    /// The lists that can have the title, and how it stands there; without a status it isn't on it.
    /// A list that couldn't be read is left out, so that nothing there is overwritten unseen.
    public var on: [Tracker: TrackedTitle] = [:]
    /// Trakt is connected and knows the film.
    public var marksOnTrakt = false
    /// One of them really has the show: being connected isn't enough.
    public var canDrop = false

    public init(ids: TrackedIds) { self.ids = ids }

    /// Simkl has a film planned, seen or dropped.
    public static func choices(_ t: Tracker, isMovie: Bool) -> [TrackedStatus] {
        switch t {
        case .simkl: isMovie ? [.planned, .completed, .dropped] : TrackedStatus.sections
        default: TrackedStatus.choices(t)
        }
    }
}

/// What became of one tracker's part in dropping a show.
public struct DropOutcome: Hashable, Sendable {
    public enum Result: Hashable, Sendable { case dropped, unknown, failed }
    public var tracker: Tracker
    public var result: Result
}

extension Browsing {
    /// A title's numbers. An anime's come from the sites that match them; asking takes a moment.
    public func trackedIds(of m: Meta, facts: TitleFacts?) async -> TrackedIds {
        let imdb = [m.imdbId, m.id].compactMap { $0 }.first { $0.hasPrefix("tt") }?.substringBefore(":")
        var ids = TrackedIds(imdb: imdb, tmdb: Tmdb.tmdbId(m.id).flatMap { Int($0.id) }, isMovie: m.type == "movie", isAnime: false)
        if let a = await animeIds(m, facts) {
            ids.mal = a.mal; ids.aniList = a.aniList; ids.kitsu = a.kitsu
            ids.isAnime = true
        }
        return ids
    }
}

extension TrackerLists {
    public func standing(_ ids: TrackedIds) async -> TitleStanding {
        async let mal = entry(ids, on: .mal)
        async let aniList = entry(ids, on: .aniList)
        async let simkl = entry(ids, on: .simkl)
        var out = TitleStanding(ids: ids)
        let found: [(Tracker, TrackedTitle?)] = await [(.mal, mal), (.aniList, aniList), (.simkl, simkl)]
        for (t, x) in found { out.on[t] = x }
        let trakt = await connected(.trakt)
        out.marksOnTrakt = trakt && ids.isMovie && ids.trakt != nil
        if !ids.isMovie {
            out.canDrop = out.on.values.contains { $0.status != nil }
            // The slowest to ask, and only where the others didn't answer the question.
            if !out.canDrop, trakt { out.canDrop = await onTrakt(ids) }
        }
        return out
    }

    /// How one entry stands on the lists that count its episodes.
    public func counts(_ ids: AnimeEntryIds) async -> [Tracker: TrackedTitle] {
        let ids = TrackedIds(mal: ids.mal, aniList: ids.aniList, isMovie: false, isAnime: true)
        async let mal = entry(ids, on: .mal)
        async let aniList = entry(ids, on: .aniList)
        var out: [Tracker: TrackedTitle] = [:]
        out[.mal] = await mal
        out[.aniList] = await aniList
        return out
    }

    /// Nil where the tracker isn't connected, can't have the title or couldn't be read.
    private func entry(_ ids: TrackedIds, on t: Tracker) async -> TrackedTitle? {
        guard await connected(t) else { return nil }
        var x = TrackedTitle(meta: Meta(id: "", type: ids.isMovie ? "movie" : "series", name: ""))
        switch t {
        case .mal:
            guard let n = ids.mal, let a = try? await ask(.mal, "GET", "/anime/\(n)?fields=num_episodes,my_list_status")?.object, a.int("id") == n else { return nil }
            x.media = n
            x.total = a.int("num_episodes").flatMap { $0 > 0 ? $0 : nil }
            if let s = a.object("my_list_status") {
                guard let status = TrackedStatus.allCases.first(where: { $0.mal != nil && $0.mal == s.content("status") }) else { return nil }
                x.status = status
                x.progress = s.int("num_episodes_watched") ?? 0
            }
        case .aniList:
            let query = "query ($id: Int) { Media(id: $id, type: ANIME) { episodes mediaListEntry { id status progress private } } }"
            guard let n = ids.aniList, let m = try? await ask(.aniList, "POST", "", json: ["query": .string(query), "variables": ["id": JSON(n)]])?["data"]?["Media"]?.object else { return nil }
            x.media = n
            x.total = m.int("episodes")
            if let e = m.object("mediaListEntry") {
                guard let status = TrackedStatus.allCases.first(where: { $0.aniList == e.content("status") }) else { return nil }
                x.status = status
                x.entry = e.int("id") ?? 0
                x.progress = e.int("progress") ?? 0
                x.isPrivate = e.bool("private") ?? false
            }
        case .simkl:
            guard ids.simkl != nil, let all = try? await simklItems() else { return nil }
            x.status = all.status(ids)
        case .trakt: return nil
        }
        return x
    }

    /// On its watchlist, watched in part, or dropped already. An answer that doesn't come says nothing.
    private func onTrakt(_ ids: TrackedIds) async -> Bool {
        for path in ["/sync/watchlist/shows", "/sync/watched/shows", "/users/hidden/dropped"] {
            let rows = (try? await ask(.trakt, "GET", path))?.array ?? []
            let there = rows.contains { r in
                guard let theirs = r["show"]?["ids"]?.object else { return false }
                return (ids.imdb != nil && theirs.content("imdb") == ids.imdb) || (ids.tmdb != nil && theirs.int("tmdb") == ids.tmdb)
            }
            if there { return true }
        }
        return false
    }

    /// Puts it on a list, or changes how it stands there.
    public func put(_ s: TitleStanding, on t: Tracker, _ status: TrackedStatus) async throws -> TrackedTitle {
        guard let x = s.on[t] else { throw BrowseFailure.unreachable }
        guard t == .simkl else { return try await set(x, on: t, status: status) }
        guard let ids = s.ids.simkl, let word = status.simkl else { throw BrowseFailure.unreachable }
        let bucket = s.ids.isMovie ? "movies" : "shows", kinds = ["movies", "shows", "anime"]
        let answer = try await ask(.simkl, "POST", "/sync/add-to-list", json: ["to": .string(word), bucket: [["to": .string(word), "ids": .object(ids)]]])
        let added = kinds.lazy.compactMap { answer?["added"]?[$0]?.array?.first?["to"]?.content }.first
        if added == nil, kinds.contains(where: { answer?["not_found"]?[$0]?.array?.isEmpty == false }) { throw BrowseFailure.unreachable }
        var next = x
        next.status = TrackedStatus.allCases.first { $0.simkl != nil && $0.simkl == added } ?? status
        return next
    }

    /// Off the list; on Simkl that forgets what was watched of it too.
    public func takeOff(_ s: TitleStanding, _ t: Tracker) async throws {
        guard let x = s.on[t] else { return }
        guard t == .simkl else { return try await remove(x, from: t) }
        guard let ids = s.ids.simkl else { return }
        _ = try await ask(.simkl, "POST", "/sync/history/remove", json: [s.ids.isMovie ? "movies" : "shows": [["ids": .object(ids)]]])
    }

    /// "Mark watched on Trakt", for a film.
    public func watchedOnTrakt(_ ids: TrackedIds) async throws {
        guard let there = ids.trakt else { return }
        _ = try await ask(.trakt, "POST", "/sync/history", json: ["movies": [["ids": .object(there)]]])
    }

    /// Marks the show Dropped wherever the profile is connected, one after another; what one
    /// refuses doesn't undo the others.
    public func drop(_ s: TitleStanding) async -> [DropOutcome] {
        var out: [DropOutcome] = []
        for t in [Tracker.aniList, .mal, .simkl, .trakt] where await connected(t) {
            let result: DropOutcome.Result
            switch t {
            case .aniList, .mal:
                guard s.ids.isAnime else { continue }
                if let n = t == .mal ? s.ids.mal : s.ids.aniList { result = await dropped(s, t, media: n) } else { result = .unknown }
            case .simkl: result = s.ids.simkl == nil ? .unknown : await dropped(s, t, media: 0)
            case .trakt:
                if let ids = s.ids.trakt {
                    let answer = try? await ask(.trakt, "POST", "/users/hidden/dropped", json: ["shows": [["ids": .object(ids)]]])
                    let took = answer?["added"]?["shows"]?.looseInt != nil && (answer?["not_found"]?["shows"]?.array ?? []).isEmpty
                    result = took ? .dropped : .failed
                } else { result = .unknown }
            }
            out.append(DropOutcome(tracker: t, result: result))
        }
        return out
    }

    /// A list that couldn't be read before is asked to change all the same: here that is the wish.
    private func dropped(_ s: TitleStanding, _ t: Tracker, media: Int) async -> DropOutcome.Result {
        var s = s
        if s.on[t] == nil { s.on[t] = TrackedTitle(meta: Meta(id: "", type: "series", name: ""), media: media) }
        return (try? await put(s, on: t, .dropped))?.status == .dropped ? .dropped : .failed
    }
}

extension SimklCache {
    /// By the anime's own number first: the seasons of one show share the show's.
    func status(_ ids: TrackedIds) -> TrackedStatus? {
        let mine = items.values.filter { $0.isMovie == ids.isMovie || $0.kind == "anime" }
        func of(_ there: [Item]) -> TrackedStatus? {
            let all = Set(there.compactMap { i in TrackedStatus.allCases.first { $0.simkl != nil && $0.simkl == i.status } })
            return TrackedStatus.sections.first(where: all.contains)
        }
        if ids.isAnime, let mal = ids.mal {
            // With a number of its own, another season's place isn't this one's.
            return of(mine.filter { $0.mal == mal || ($0.mal == nil && $0.kitsu != nil && $0.kitsu == ids.kitsu) })
        }
        return of(mine.filter { ($0.imdb != nil && $0.imdb == ids.imdb) || ($0.tmdb != nil && $0.tmdb == ids.tmdb) })
    }
}
