import Foundation
import Synchronization

// Discover's fourteen rows (feed/daily-rows*.ts): what is asked changes with the day, the pages
// with it, and a row shown in the last ten days gives way to one that wasn't.

struct DailyRow: Hashable, Sendable {
    enum Source: Sendable { case discover, trending, awards }
    var key: String
    var title: String
    var kicker: String?
    var kind = "movie"
    var source = Source.discover
    var params: [String: String]
    /// The first page asked: the rows that don't have to lead with the best start anywhere in the first three.
    var firstPage = 1

    /// daily-rows-types.ts `relax`: what is asked when the row comes back short.
    var relaxed: [String: String] {
        if source == .trending { return params }
        var p = params
        if let v = p["vote_count.gte"].flatMap(Double.init) { p["vote_count.gte"] = String(max(20, Num.javaRound(v * 0.6))) }
        if let v = p["vote_average.gte"].flatMap(Double.init) { p["vote_average.gte"] = String(format: "%.1f", v - 0.4) }
        return p
    }
}

enum DailyRows {
    static let count = 14
    private static let daysKept = 10
    private static let lambda = 0.85

    private static let services = StreamingService.all

    /// Every row the day offers, before the order is made.
    static func candidates(day: Int, since: String, recent: String, today: String, options: BrowseOptions, taste: Taste) -> [DailyRow] {
        let base = UInt32(truncatingIfNeeded: day)
        func mix(_ salt: UInt32) -> UInt32 { Chance.mixSeed(base, salt) }
        func genres(_ base: UInt32, _ n: Int) -> [(name: String, id: Int)] {
            Chance.weighted(Genres.movie, n, Chance.Numbers(base, "genre")) { 1 + lambda * Taste.share(taste.genres, $0.name) }
        }
        func decades(_ base: UInt32, _ n: Int) -> [Genres.Decade] {
            Chance.weighted(Genres.decades, n, Chance.Numbers(base, "decade")) { 1 + lambda * Taste.share(taste.decades, $0.from.take(4) + "s") }
        }
        func languages(_ base: UInt32, _ n: Int) -> [Genres.Language] {
            Chance.weighted(Genres.languages, n, Chance.Numbers(base, "lang")) { 1 + lambda * Taste.share(taste.languages, $0.code) }
        }
        func floor(_ score: String, _ votes: Int, _ more: [String: String], by sort: String = "vote_average.desc") -> [String: String] {
            ["vote_average.gte": score, "vote_count.gte": String(votes), "sort_by": sort].merging(more) { $1 }
        }
        var out: [DailyRow] = []
        for g in genres(base, 3) {
            out.append(DailyRow(key: "top_genre:\(g.name)", title: "Top Rated \(g.name)", params: floor("6.8", 300, ["with_genres": String(g.id), "with_runtime.gte": "70"])))
        }
        for g in genres(mix(2), 2) {
            out.append(DailyRow(
                key: "fresh_genre:\(g.name)", title: "New in \(g.name)",
                params: floor("6.3", 80, ["with_genres": String(g.id), "with_runtime.gte": "70", "primary_release_date.gte": since], by: "popularity.desc")))
        }
        if !taste.isEmpty {
            let four = genres(mix(4), 4)
            for (a, b) in [(four[0], four[1]), (four[2], four[3])] {
                out.append(DailyRow(
                    key: "genre_blend:\(a.name)_\(b.name)", title: "\(a.name) + \(b.name)",
                    params: floor("6.6", 200, ["with_genres": "\(a.id),\(b.id)", "with_runtime.gte": "70"])))
            }
        }
        for d in decades(base, 2) {
            out.append(DailyRow(
                key: "hidden_gem_decade:\(d.label)", title: "Hidden Gems from the \(d.label)", kicker: "Quietly great, \(d.label)",
                params: floor("7.2", 200, ["primary_release_date.gte": d.from, "primary_release_date.lte": d.to, "vote_count.lte": "3000", "with_runtime.gte": "70"])))
        }
        for d in decades(mix(7), 1) {
            out.append(DailyRow(key: "best_decade:\(d.label)", title: "Best of the \(d.label)", params: floor("7.5", 800, ["primary_release_date.gte": d.from, "primary_release_date.lte": d.to])))
        }
        for l in languages(base, 1) {
            out.append(DailyRow(key: "language:\(l.code)", title: l.label, kicker: "Top rated abroad", params: floor("7.0", 150, ["with_original_language": l.code])))
        }
        for l in languages(mix(11), 2).filter({ $0.country != nil }).prefix(1) {
            out.append(DailyRow(key: "country:\(l.country!)", title: "\(l.adjective) Films", kicker: "From the region", params: floor("7.0", 120, ["with_origin_country": l.country!])))
        }
        for g in genres(mix(3), 1) {
            out.append(DailyRow(
                key: "runtime_short:\(g.name)", title: "A Short Tonight: \(g.name) Under 90",
                params: floor("7.0", 250, ["with_runtime.lte": "90", "with_runtime.gte": "70", "with_genres": String(g.id)])))
        }
        var usedTv = Set<Int>()
        for g in genres(mix(5), 6) {
            guard usedTv.count < 3, let tv = Genres.movieToTv[g.id], usedTv.insert(tv).inserted else { continue }
            if usedTv.count == 2 {
                out.append(DailyRow(
                    key: "tv_genre:new:\(g.name)", title: "New \(g.name) Series", kicker: "Fresh on TV", kind: "tv",
                    params: floor("6.8", 60, ["with_genres": String(tv), "first_air_date.gte": since], by: "popularity.desc")))
            } else {
                out.append(DailyRow(
                    key: "tv_genre:top:\(g.name)", title: "Top Rated \(g.name) Series", kicker: "Critically acclaimed TV", kind: "tv",
                    params: floor("7.5", 200, ["with_genres": String(tv)])))
            }
        }
        let mine = services.filter { options.services.contains($0.key) }
        if let s = Chance.weighted(mine, 1, Chance.Numbers(base, "provider"), weight: { _ in 1 }).first {
            var p = ["with_watch_providers": s.ids, "watch_region": options.region, "vote_count.gte": "80", "sort_by": "popularity.desc"]
            p["with_genres"] = genres(mix(13), 1).first.map { String($0.id) }
            out.append(DailyRow(key: "provider:\(s.key)", title: "On \(s.name), picked for you", params: p))
        }
        // daily-rows-people.ts
        for id in taste.makers(2) {
            out.append(DailyRow(
                key: "person_director:\(id)", title: taste.names[id].map { "More from \($0)" } ?? "More from a Favorite Director", kicker: "A name you keep watching",
                params: floor("6.5", 200, ["with_people": String(id)])))
        }
        for id in taste.players(2) {
            out.append(DailyRow(
                key: "person_cast:\(id)", title: taste.names[id].map { "Starring \($0)" } ?? "Starring a Favorite", kicker: "An actor you keep watching",
                params: floor("6.5", 250, ["with_cast": String(id)], by: "popularity.desc")))
        }
        for id in taste.themes(2) {
            out.append(DailyRow(
                key: "keyword:\(id)", title: "More stories like these", kicker: "Themes you keep returning to",
                params: floor("6.6", 200, ["with_keywords": String(id), "with_runtime.gte": "70"])))
        }
        out += [
            DailyRow(key: "trending:_", title: "Trending This Week", kicker: "What people are watching", source: .trending, params: [:]),
            DailyRow(key: "award_winning:_", title: "Award Winning", kicker: "Best Picture winners", source: .awards, params: [:]),
            DailyRow(key: "critically_loved:_", title: "Top Rated", kicker: "Critically acclaimed, all time", params: floor("8.0", 1000, ["with_runtime.gte": "70"])),
            DailyRow(key: "hidden_gems_anchor:_", title: "Highly Rated, Quietly Loved", kicker: "High score, low fanfare", params: floor("7.2", 300, ["vote_count.lte": "3500", "with_runtime.gte": "70"])),
            DailyRow(key: "cult:_", title: "Cult Classics", kicker: "Beloved, slightly forgotten", params: floor("7.4", 300, ["primary_release_date.lte": "1999-12-31", "vote_count.lte": "5000"])),
            DailyRow(key: "animated:_", title: "Animated, For Grown-Ups", kicker: "Beyond the kids' shelf", params: floor("7.4", 500, ["with_genres": "16"])),
            DailyRow(key: "documentaries:_", title: "Documentaries Worth Your Night", kicker: "Highly rated, real life", params: floor("7.5", 200, ["with_genres": "99"])),
            DailyRow(
                key: "recently_released:_", title: "Recently Released", kicker: "Last 90 days",
                params: ["primary_release_date.gte": recent, "primary_release_date.lte": today, "vote_count.gte": "50", "with_runtime.gte": "70", "sort_by": "popularity.desc"]),
        ]
        var seen = Set<String>()
        return out.filter { seen.insert($0.key).inserted }.map { r in
            var r = r
            if !["trending:_", "critically_loved:_", "award_winning:_"].contains(r.key) {
                var chance = Chance.Numbers(base, r.key)
                r.firstPage = 1 + chance.index(3)
            }
            return r
        }
    }

    /// daily-rows.ts `orderRows`: trending, top rated and the prizes first, one of three to close,
    /// and between them the day's draw, rows not shown lately before the rest.
    static func ordered(_ rows: [DailyRow], day: Int, lately: Set<String>) -> [DailyRow] {
        let base = UInt32(truncatingIfNeeded: day)
        var anchor = Chance.Numbers(Chance.mixSeed(base, 90001))
        let closing = ["documentaries", "hidden_gems_anchor", "cult"][anchor.index(3)] + ":_"
        let lead = ["trending:_", "critically_loved:_", "award_winning:_"].compactMap { k in rows.first { $0.key == k } }
        let last = rows.filter { $0.key == closing }
        let pinned = Set((lead + last).map(\.key))
        let middle = rows.filter { !pinned.contains($0.key) }
        var draw = Chance.Numbers(Chance.mixSeed(base, 90007))
        let body = draw.shuffled(middle.filter { !lately.contains($0.key) }) + draw.shuffled(middle.filter { lately.contains($0.key) })
        return lead + body.prefix(max(0, count - pinned.count) + 2) + last
    }

    /// The day's rows, noted so the next days bring others. Kept per profile on the device:
    /// `[{ "day": 20444, "keys": [...] }]`, as the Mac's `harbor.discover.rows.v1`.
    static func today(clock: BrowseClock, options: BrowseOptions, taste: Taste, store: Store, profile: String) -> [DailyRow] {
        let day = clock.dayIndex
        let key = "discover.rows.\(profile)"
        let kept = (store.string(key).flatMap { try? JSON(parsing: $0) }?.array ?? []).suffix(daysKept)
        let lately = Set(kept.filter { $0["day"]?.int != day }.flatMap { $0["keys"]?.array?.compactMap(\.string) ?? [] })
        let rows = ordered(
            candidates(day: day, since: clock.utcDate(-540), recent: clock.utcDate(-90), today: clock.utcDate(), options: options, taste: taste),
            day: day, lately: lately)
        let mine: JSON = ["day": JSON(day), "keys": .array(rows.map { .string($0.key) })]
        store.set(JSON.array(Array((kept.filter { $0["day"]?.int != day } + [mine]).suffix(daysKept))).serialized, for: key)
        return rows
    }
}

extension Browsing {
    /// The Discover page: the day's rows, or Cinemeta's lists without a TMDB key. `store` keeps
    /// which rows were shown lately.
    /// `picture` keeps what the big picture was chosen from.
    public func discover(store: Store, profile: String, taste: Taste = Taste(), seen: SeenTitles = SeenTitles(), picture: FeaturedPool = FeaturedPool()) -> RowsLoader {
        if viewer.isKid { return kids() }
        let rows = daily(store: store, profile: profile, taste: taste)
        let picks = Chance.pick(["Drama", "Comedy", "Action", "Crime", "Sci-Fi", "Thriller", "Horror", "Romance"], 5, seed: clock.dailySeed)
        return RowsLoader(
            rows.map { r in RowSpec(r.key, r.title, kicker: r.kicker) { [self] in try await daily(r, page: $0, taste, seen) } },
            rules: RowRules(
                repeats: .topUp(least: 16, first: ["critically_loved", "award_winning"]), least: 1, most: .max, fullPage: 1, mostPages: 10, leastPage: 4),
            fallback: [cinemetaRow("cinemeta_movies", "Top Movies", "movie"), cinemetaRow("cinemeta_series", "Top Series", "series")]
                + picks.map { cinemetaRow("cinemeta_\($0)", "Top \($0)", "movie", genre: $0) },
            hero: { [self] in tmdb.hasKey ? await featured(taste, seen, picture) : [] },
            fallbackHero: { [self] in
                Array(shown(try await cinemeta.top("movie")).filter { $0.background != nil && !seen.has($0) && !seen.refused.contains($0.id) }.prefix(10))
            })
    }

    private func daily(store: Store, profile: String, taste: Taste) -> [DailyRow] {
        tmdb.hasKey && !viewer.isKid ? DailyRows.today(clock: clock, options: options, taste: taste, store: store, profile: profile) : []
    }

    /// The rows Discover would have now, by name: others than it has, and what was learnt since changed them.
    public func dailyKeys(store: Store, profile: String, taste: Taste) -> [String] { daily(store: store, profile: profile, taste: taste).map(\.key) }

    /// daily-rows-select.ts `fetchRowWithFallback`: watched titles last, and a short page asked again less strictly.
    private func daily(_ r: DailyRow, page: Int, _ taste: Taste, _ seen: SeenTitles) async throws -> [Meta] {
        func ask(_ params: [String: String]) async throws -> [BrowseTitle] {
            let n = r.firstPage + page - 1
            return r.source == .trending ? try await tmdb.trending(r.kind, page: n) : try await tmdb.discover(r.kind, params, page: n)
        }
        func freshFirst(_ list: [Meta]) -> [Meta] {
            let kept = list.filter { !seen.refused.contains($0.id) }
            return kept.filter { !seen.has($0) } + kept.filter(seen.has)
        }
        if r.source == .awards { return freshFirst(AwardWinners.films.page(page)) }
        var first = r.params
        if options.localeBias, r.kind == "movie", first["with_original_language"] == nil, first["with_origin_country"] == nil { first["region"] = options.region }
        var titles = try await ask(first)
        if titles.cards.count < 8, r.source == .discover {
            var ids = Set(titles.map(\.number))
            titles += ((try? await ask(r.relaxed)) ?? []).filter { ids.insert($0.number).inserted }
        }
        return freshFirst(ranked(titles, taste).cards)
    }

    /// rank.ts: titles in the profile's languages first, then by what it likes.
    func ranked(_ titles: [BrowseTitle], _ taste: Taste) -> [BrowseTitle] {
        func strongest(_ m: [String: Double]) -> Double { m.values.map(abs).max().flatMap { $0 > 0 ? $0 : nil } ?? 1 }
        let genreMost = strongest(taste.genres), decadeMost = strongest(taste.decades)
        let codes = options.languages
        func score(_ t: BrowseTitle) -> Double {
            var s = 0.0
            if options.localeBias, !codes.isEmpty, let l = t.language, !codes.contains(l) { s -= 3 * (1 - Taste.share(taste.languages, l)) }
            for g in t.meta.genres { s += (taste.genres[g] ?? 0) / genreMost * 4 }
            if let y = t.meta.year { s += (taste.decades["\(y / 10 * 10)s"] ?? 0) / decadeMost * 1.5 }
            return s
        }
        return titles.map { ($0, score($0)) }.stableSorted { $0.1 > $1.1 }.map(\.0)
    }

    /// Discover's big picture (feed/featured): what is on the profile's services, trending,
    /// best rated and acclaimed, by quality and place in its list with a little of the day's
    /// chance, and never four of one genre in a row.
    private func featured(_ taste: Taste, _ seen: SeenTitles, _ pool: FeaturedPool) async -> [Meta] {
        let mine = StreamingService.all.filter { options.services.contains($0.key) }.prefix(6)
        struct Lane: Sendable {
            let base: Double, trust: Double, strict: Bool
            let ask: @Sendable () async throws -> [BrowseTitle]
            init(_ base: Double, _ trust: Double, strict: Bool = true, _ ask: @escaping @Sendable () async throws -> [BrowseTitle]) {
                self.base = base; self.trust = trust; self.strict = strict; self.ask = ask
            }
        }
        var lanes: [Lane] = []
        for s in mine {
            let p = [
                "with_watch_providers": s.ids, "watch_region": options.region, "with_watch_monetization_types": "flatrate", "vote_count.gte": "300", "sort_by": "popularity.desc",
            ]
            for kind in ["movie", "tv"] { lanes.append(Lane(1, 6, strict: false) { [tmdb] in Array(try await tmdb.discover(kind, p).prefix(8)) }) }
        }
        lanes += [
            Lane(0.9, 10) { [tmdb] in try await tmdb.movies("top_rated") }, Lane(0.9, 10) { [tmdb] in try await tmdb.movies("top_rated", page: 2) },
            Lane(0.9, 10) { [tmdb] in try await tmdb.shows("top_rated") },
            Lane(0.95, 6) { [tmdb] in try await tmdb.trending("movie") }, Lane(0.95, 6) { [tmdb] in try await tmdb.trending("tv") },
            Lane(0.85, 12, strict: false) { [tmdb] in
                try await tmdb.discover("movie", ["vote_average.gte": "8.0", "vote_count.gte": "3000", "sort_by": "vote_count.desc"])
            },
        ]
        // `acclaimedLane`: the prize winners, asked by their ids as a poster row has no wide picture of them.
        let winners = AwardWinners.films.page(1).prefix(8).map(\.id)
        lanes.append(Lane(0.85, 12, strict: false) { [self] in
            try await withThrowingTaskGroup(of: (Int, BrowseTitle?).self) { group in
                for (i, id) in winners.enumerated() { group.addTask { (i, try? await title(imdb: id, type: "movie")) } }
                return try await group.reduce(into: []) { $0.append($1) }.sorted { $0.0 < $1.0 }.compactMap(\.1)
            }
        })
        // `seedGenreLane`
        let liked = taste.genres.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.prefix(6).filter { $0.value > 0 }
            .compactMap { Genres.movieId($0.key) ?? ["Action & Adventure": 28, "Sci-Fi & Fantasy": 878][$0.key] }
        var picked: [Int] = []
        for id in liked where picked.count < 3 && !picked.contains(id) { picked.append(id) }
        if !picked.isEmpty {
            lanes.append(Lane(0.7, 5) { [tmdb, picked] in
                var out: [BrowseTitle] = []
                for id in picked {
                    out += try await tmdb.discover("movie", ["with_genres": String(id), "vote_average.gte": "6.8", "vote_count.gte": "600", "sort_by": "popularity.desc"])
                }
                return out
            })
        }
        let lists = await withTaskGroup(of: (Int, [BrowseTitle]).self) { group in
            for (i, lane) in lanes.enumerated() { group.addTask { (i, (try? await lane.ask()) ?? []) } }
            var out = [[BrowseTitle]](repeating: [], count: lanes.count)
            for await (i, l) in group { out[i] = l }
            return out
        }
        let day = UInt32(truncatingIfNeeded: clock.dayIndex)
        var best: [String: (Meta, Double)] = [:]
        var order: [String] = []
        // What was watched is left out as the choice is made, which it can be again.
        for (lane, list) in zip(lanes, lists) {
            for (i, t) in list.enumerated() where t.meta.background != nil && t.meta.poster != nil && !t.adult {
                if lane.strict && t.score > 0 && t.score < 6.8 { continue }
                let quality = t.score > 0 ? (t.score / 10 * lane.trust + 0.62 * 8) / (lane.trust + 8) : 0.5
                var chance = Chance.Numbers(Chance.mixSeed(Chance.hash(t.meta.id), day))
                let score = 2 * quality + 1.2 * lane.base / Double(1 + i) + chance.next() * 0.2
                if let had = best[t.meta.id] { if had.1 >= score { continue } } else { order.append(t.meta.id) }
                best[t.meta.id] = (t.meta, score)
            }
        }
        pool.fill(order.compactMap { best[$0] })
        return pool.choose(taste, seen)
    }
}

/// What Discover's big picture is chosen from, so that a film just watched can leave it and its
/// place be taken without asking for anything again (feed/featured/index.ts `rescoreFeatured`).
public final class FeaturedPool: Sendable {
    private let items = Mutex<[(meta: Meta, worth: Double)]>([])

    public init() {}

    func fill(_ list: [(Meta, Double)]) { items.withLock { $0 = list.map { ($0.0, $0.1) } } }

    public var isEmpty: Bool { items.withLock(\.isEmpty) }

    /// The best by what they are worth and how much the profile likes their kind.
    public func choose(_ taste: Taste, _ seen: SeenTitles, _ count: Int = 10) -> [Meta] {
        var left = items.withLock { $0 }.filter { !seen.has($0.meta) && !seen.refused.contains($0.meta.id) }
            .map { ($0.meta, $0.worth + 6 * min(1, taste.score($0.meta) / 4)) }.stableSorted { $0.1 > $1.1 }.map(\.0)
        var out: [Meta] = []
        while out.count < count, !left.isEmpty {
            let run = out.suffix(3).map { $0.genres.first }
            let same = run.count == 3 && Set(run).count == 1
            out.append(left.remove(at: same ? left.firstIndex { $0.genres.first != run[0] } ?? 0 : 0))
        }
        return out
    }
}
