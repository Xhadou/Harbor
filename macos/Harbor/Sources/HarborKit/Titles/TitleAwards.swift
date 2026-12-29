import Foundation

/// What a title won and was up for, of one prize (awards-block.tsx).
public struct TitleAward: Hashable, Sendable, Identifiable {
    public struct Entry: Hashable, Sendable {
        public var category: String?
        public var year: Int?
        public var won: Bool
        public var people: [String]
    }
    public var prize: Award
    public var entries: [Entry]
    public var id: String { prize.type }

    public var wins: Int { entries.count { $0.won } }
    public var nominations: Int { entries.count { !$0.won } }
    /// Those with a category, newest first.
    public func listed(won: Bool) -> [Entry] { entries.filter { $0.won == won && $0.category != nil }.stableSorted { ($0.year ?? 0) > ($1.year ?? 0) } }

    /// "2020", "2019–2021"
    public var years: String? { Self.span(entries.compactMap(\.year)) }

    static func span(_ all: [Int]) -> String? {
        guard let first = all.min(), let last = all.max() else { return nil }
        return first == last ? String(first) : "\(first)–\(last)"
    }

    static let order = [
        "oscar", "emmy", "bafta", "bafta_tv", "golden_globe", "sag", "critics_choice", "cannes", "venice", "berlin", "cesar", "goya", "blue_dragon", "baeksang", "bifa", "spirit", "annie", "saturn",
    ]
    private static let corner = [
        "oscar", "emmy", "bafta", "bafta_tv", "golden_globe", "sag", "cannes", "venice", "berlin", "critics_choice", "spirit", "annie", "saturn", "cesar", "goya", "blue_dragon", "baeksang", "bifa",
    ]
    private static let prestige = ["oscar", "cannes", "emmy", "golden_globe", "bafta", "venice", "berlin", "sag", "critics_choice", "bafta_tv"]

    /// The two prizes named beside the title's facts, those it won first, and the most renowned of
    /// all if it isn't one of them (wikidata.ts `awardSummary`, `pickHeroAwards`).
    public static func forCorner(_ all: [TitleAward]) -> [TitleAward] {
        let ranked = corner.compactMap { t in all.first { $0.id == t } }.stableSorted { $0.wins > 0 && $1.wins == 0 }
        let top = Array(ranked.prefix(2))
        guard let best = prestige.lazy.compactMap({ t in ranked.first { $0.id == t } }).first, !top.contains(where: { $0.id == best.id }) else { return top }
        return top + [best]
    }
}

/// Where a kept list has a title: "Ranked #12" (canon.ts).
public struct CanonPlace: Hashable, Sendable, Identifiable {
    public var list: CuratedList
    public var place: Int?
    public var id: String { list.id }
    /// A film about the list, where it is about this title.
    public var companion: CuratedList.Companion? { list.companion.flatMap { $0.forRank == nil || $0.forRank == place ? $0 : nil } }
    public var isSpine: Bool { list.ordering == .spine }

    private var ranked: Bool { list.ordering == .ranked && place != nil }

    /// A place says more than being listed, and a poll's more than a spine number; four at most.
    static func ordered(_ all: [CanonPlace]) -> [CanonPlace] {
        Array(all.stableSorted { a, b in
            if a.ranked != b.ranked { return a.ranked }
            if a.ranked { return a.place! < b.place! }
            if (a.place == nil) != (b.place == nil) { return a.place != nil }
            return a.list.curator.localizedStandardCompare(b.list.curator) == .orderedAscending
        }.prefix(4))
    }
}

extension BundledLists {
    /// The lists a title is on. Festivals' winners aren't among them: they have a prize of their own.
    public func places(imdb: String, series: Bool) -> [CanonPlace] {
        CanonPlace.ordered(lists().compactMap { l in
            guard l.isOfShows == series, l.ordering != .awarded else { return nil }
            if l.ordering == .spine { return l.spine(imdb).map { CanonPlace(list: l, place: $0) } }
            return items(l).first { $0.imdb == imdb }.map { CanonPlace(list: l, place: $0.rank) }
        })
    }
}

/// Wikidata's prizes and nominations of a title (wikidata.ts), kept for a month.
public actor WikidataAwards {
    struct Entry: Codable, Hashable, Sendable {
        var type: String, name: String
        var category: String?
        var year: Int?
        var won: Bool
        var people: [String]
        var work: String?
        var imdb: String?
    }
    private struct Kept: Codable { var at: Int; var entries: [Entry] }

    private let http: HTTPClient
    private let store: Store
    private let clock: @Sendable () -> Int
    private static let month = 30 * 24 * 3_600_000

    public init(http: HTTPClient, kept: Store, clock: @escaping @Sendable () -> Int = { nowMs() }) { self.http = http; store = kept; self.clock = clock }

    func of(imdb: String, series: Bool) async -> [Entry] {
        guard imdb.wholeMatch(of: /tt\d+/) != nil else { return [] }
        if let k = store.string(imdb).flatMap({ try? JSONDecoder().decode(Kept.self, from: Data($0.utf8)) }), clock() - k.at < Self.month { return k.entries }
        async let wins = ask("P166", imdb)
        async let noms = ask("P1411", imdb)
        let (w, n) = await (wins, noms)
        let all = Self.collapsed(Self.named(Self.rows(w, won: true) + Self.rows(n, won: false)), series: series)
        // Half an answer is shown but not kept.
        if w != nil, n != nil, let text = try? JSONEncoder().encode(Kept(at: clock(), entries: all)) { store.set(String(decoding: text, as: UTF8.self), for: imdb) }
        return all
    }

    private func ask(_ property: String, _ imdb: String) async -> JSON? {
        let query = Self.query(property, imdb).addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
        let r = await within(15_000) { [http] in try await http.send(HTTPRequest("GET", "https://query.wikidata.org/sparql?format=json&query=\(query)", headers: ["Accept": "application/sparql-results+json"])) }
        return r.flatMap { $0.ok ? $0.json : nil }
    }

    static func query(_ p: String, _ imdb: String) -> String {
        """
        SELECT DISTINCT ?awardLabel ?categoryLabel ?recipientLabel ?date ?workLabel ?workImdb WHERE {
          ?film wdt:P345 "\(imdb)".
          {
            ?film p:\(p) ?statement. ?statement ps:\(p) ?award.
            OPTIONAL { ?statement pq:P585 ?date. }
            OPTIONAL { ?statement pq:P642 ?category. }
            OPTIONAL { ?statement pq:P1686 ?work. OPTIONAL { ?work wdt:P345 ?workImdb. } }
          } UNION {
            ?recipient p:\(p) ?statement. ?statement pq:P1686 ?film. ?statement ps:\(p) ?award.
            OPTIONAL { ?statement pq:P585 ?date. }
            OPTIONAL { ?statement pq:P642 ?category. }
            BIND(?film AS ?work)
            OPTIONAL { ?film wdt:P345 ?workImdb. }
          }
          SERVICE wikibase:label { bd:serviceParam wikibase:language "en,mul". }
        }
        LIMIT 400
        """
    }

    static func rows(_ answer: JSON?, won: Bool) -> [Entry] {
        var by: [String: Entry] = [:], order: [String] = []
        for r in (answer?["results"]?["bindings"]?.array ?? []).compactMap(\.object) {
            func s(_ k: String) -> String? { r.object(k)?.content("value") }
            guard let name = s("awardLabel") else { continue }
            let category = s("categoryLabel") ?? shortened(name), year = s("date").flatMap { Int($0.prefix(4)) }
            let work = s("workLabel").flatMap { $0.hasPrefix("http") ? nil : $0 }, imdb = s("workImdb")
            let key = "\(name)|\(category)|\(year ?? 0)|\(imdb ?? work ?? "")"
            if by[key] == nil { by[key] = Entry(type: kind(name), name: name, category: category, year: year, won: won, people: [], work: work, imdb: imdb); order.append(key) }
            if let p = s("recipientLabel"), !by[key]!.people.contains(p) { by[key]!.people.append(p) }
            if by[key]!.work == nil { by[key]!.work = work }
        }
        return order.compactMap { by[$0] }.filter { !wholeBody($0) }
    }

    private static let prefixes = [
        "Academy Award for ", "Primetime Creative Arts Emmy Award for ", "Primetime Emmy Award for ", "Creative Arts Emmy Award for ", "Daytime Emmy Award for ", "International Emmy Award for ",
        "Golden Globe Award for ", "British Academy Film Award for ", "BAFTA TV Award for ", "BAFTA Television Award for ", "BAFTA Award for ", "Screen Actors Guild Award for ",
        "Critics' Choice Movie Award for ", "Critics' Choice Television Award for ", "Critics' Choice Documentary Award for ", "Critics' Choice Real TV Award for ", "Critics' Choice Super Award for ",
        "Critics' Choice Award for ", "Annie Award for ", "Independent Spirit Award for ", "Saturn Award for ",
    ]

    static func shortened(_ name: String) -> String {
        prefixes.first { name.hasPrefix($0) }.flatMap { String(name.dropFirst($0.count)).trimmed.nilIfBlank } ?? name
    }

    private static let kinds: [(String, [String])] = [
        ("oscar", ["academy award", "oscar"]), ("emmy", ["emmy"]), ("golden_globe", ["golden globe"]), ("bafta_tv", ["bafta tv", "bafta television", "british academy television"]),
        ("bafta", ["bafta", "british academy"]), ("annie", ["annie award"]), ("bifa", ["british independent film"]), ("spirit", ["independent spirit"]), ("saturn", ["saturn award"]),
        ("cesar", ["césar award", "cesar award"]), ("goya", ["goya award"]), ("blue_dragon", ["blue dragon"]), ("baeksang", ["baeksang"]), ("sag", ["screen actors guild", "sag award"]),
        ("critics_choice", ["critics' choice", "critics choice"]), ("cannes", ["palme", "cannes"]), ("venice", ["golden lion", "venice"]), ("berlin", ["golden bear", "berlin"]),
    ]

    static func kind(_ name: String) -> String {
        let n = name.lowercased()
        return kinds.first { $0.1.contains(where: n.contains) }?.0 ?? "other"
    }

    private static let bodies: Set<String> = ["cannes film festival", "venice film festival", "berlin international film festival"]

    /// "Academy Awards" alone says nothing of what for.
    private static func wholeBody(_ e: Entry) -> Bool {
        let n = e.name.trimmed.lowercased()
        return (n.hasSuffix(" awards") || bodies.contains(n)) && (e.category == nil || e.category!.trimmed.lowercased() == n)
    }

    /// The same prize twice, with and without what it was for: the one that says it.
    private static func named(_ all: [Entry]) -> [Entry] {
        func key(_ e: Entry) -> String { "\(e.name)|\(e.category ?? "")|\(e.year ?? 0)|\(e.won)" }
        let known = Set(all.filter { $0.imdb != nil || $0.work != nil }.map(key))
        return all.filter { $0.imdb != nil || $0.work != nil || !known.contains(key($0)) }
    }

    /// A category once, won rather than nominated; a show's once a year. A film's prizes of one
    /// kind were all given in one night, whatever year each was filed under.
    static func collapsed(_ all: [Entry], series: Bool) -> [Entry] {
        var best: [String: Entry] = [:], order: [String] = []
        func score(_ e: Entry) -> Int { (e.won ? 1000 : 0) + e.people.count }
        for e in all {
            let k = "\(e.name.lowercased())|\((e.category ?? "").lowercased())" + (series ? "|\(e.year ?? 0)" : "")
            guard let had = best[k] else { best[k] = e; order.append(k); continue }
            var (w, l) = score(e) > score(had) ? (e, had) : (had, e)
            w.year = [w.year, l.year].compactMap { $0 }.max()
            if w.people.isEmpty { w.people = l.people }
            l = w
            best[k] = l
        }
        var out = order.compactMap { best[$0] }
        if !series {
            var night: [String: Int] = [:]
            for e in out { if let y = e.year { night[e.type] = max(night[e.type] ?? 0, y) } }
            for i in out.indices { if let y = night[out[i].type] { out[i].year = y } }
        }
        return out
    }
}

extension Awards {
    /// Everything a title won or was up for: Wikidata's, and for the prizes it knows nothing of,
    /// those in the app's own file (awards-history.ts `mergeBundledAwards`).
    public func of(imdb: String?, title: String, year: Int?, series: Bool, wikidata: WikidataAwards?) async -> [TitleAward] {
        async let asked = imdb.asyncMap { id in await wikidata?.of(imdb: id, series: series) ?? [] }
        let own = bundled(title: title, year: year)
        var by: [String: [TitleAward.Entry]] = Dictionary(grouping: await asked ?? [], by: \.type).mapValues { $0.map { .init(category: $0.category, year: $0.year, won: $0.won, people: $0.people) } }
        for (type, entries) in own where by[type] == nil { by[type] = entries }
        let known = await catalogue()
        return TitleAward.order.compactMap { t in by[t].flatMap { e in known.first { $0.type == t }.map { TitleAward(prize: $0, entries: e) } } }
    }
}
