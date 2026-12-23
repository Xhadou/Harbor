import Foundation

/// A prize with its ceremony (awards-catalog.ts, award-tiles.tsx).
public struct Award: Hashable, Sendable, Identifiable, Decodable {
    public struct Category: Hashable, Sendable, Decodable { public var key: String; public var name: String }

    public var type: String
    /// As its tile and as its page call it.
    public var name: String
    public var sub: String
    public var title: String
    public var shorthand: String
    /// One of them: "Oscar".
    public var label: String
    public var founded: Int
    public var categories: [Category]
    var filmKeys: [String]
    /// "#D4AF37"
    public var tint: String
    /// A file in "Lists/awards".
    public var logo: String
    public var id: String { type }
}

/// Who won in a category, year by year.
public struct AwardHistory: Hashable, Sendable, Identifiable {
    public struct Work: Hashable, Sendable { public var title: String; public var imdb: String? }
    public struct Winner: Hashable, Sendable, Identifiable {
        public var id: Int
        public var year: Int
        public var work: String
        public var recipients: [String]
        public var imdb: String?
        public var nominees: [Work]
    }
    public var category: Award.Category
    public var winners: [Winner]
    public var id: String { category.key }
    /// award-list.tsx: whether its titles are shows.
    public var isSeries: Bool { Awards.namesSeries(category.name) }

    /// award-list.tsx: those of a decade, or with the words in the title or a name.
    public static func filtered(_ all: [AwardHistory], decade: Int?, text: String) -> [AwardHistory] {
        let q = text.trimmed.lowercased()
        return all.compactMap { g in
            var g = g
            g.winners = g.winners.filter { w in
                if let decade, !(decade..<decade + 10).contains(w.year) { return false }
                return q.isEmpty || w.work.lowercased().contains(q) || w.recipients.contains { $0.lowercased().contains(q) }
            }
            return g.winners.isEmpty ? nil : g
        }
    }
}

/// Someone who won it, before TMDB is asked who they are.
public struct AwardWinner: Hashable, Sendable {
    public enum Role: String, Sendable { case actor, director, writer }
    public var name: String
    public var role: Role
    public var work: String
    public var year: Int
    public var wins: Int
}

/// What a person won and was put up for, of one prize.
public struct PersonAward: Hashable, Sendable, Identifiable {
    public struct Entry: Hashable, Sendable { public var category: String; public var year: Int; public var won: Bool; public var work: String?; public var imdb: String? }
    public var award: Award
    public var entries: [Entry]
    public var wins: Int { entries.count { $0.won } }
    public var nominations: Int { entries.count { !$0.won } }
    public var id: String { award.type }
}

/// The history of eighteen prizes (awards-history.ts, award-page.ts), from a file of four
/// megabytes: kept for a minute after it was last asked, as a visitor goes from page to page.
public actor Awards {
    private struct Entry: Decodable { var year: Int; var title: String?; var recipients: [String]?; var won: Bool?; var imdb: String? }
    private struct Bucket: Decodable { var name: String; var entries: [Entry] }

    private let lists: BundledLists
    private var data: [String: [String: Bucket]]?
    private var letGo: Task<Void, Never>?

    public init(_ lists: BundledLists) { self.lists = lists }

    private func all() -> [String: [String: Bucket]] {
        letGo?.cancel()
        letGo = Task { [weak self] in if (try? await Task.sleep(for: .seconds(60))) != nil { await self?.forget() } }
        if let data { return data }
        let d = lists.files.decode([String: [String: Bucket]].self, "awards.json") ?? [:]
        data = d
        return d
    }

    private func forget() { data = nil }

    /// awards-history.ts `readAwardHistory`.
    public func history(_ award: Award) -> [AwardHistory] {
        let buckets = all()[award.type] ?? [:]
        return award.categories.compactMap { c in
            guard let raw = buckets[c.key]?.entries else { return nil }
            var nominees: [Int: [AwardHistory.Work]] = [:]
            for e in raw { if e.won == false, let t = e.title, !t.isEmpty { nominees[e.year, default: []].append(.init(title: t, imdb: e.imdb)) } }
            let winners = raw.enumerated().compactMap { i, e -> AwardHistory.Winner? in
                let names = e.recipients ?? []
                guard e.won != false, let work = e.title ?? names.first, !work.isEmpty else { return nil }
                return .init(id: i, year: e.year, work: work, recipients: names, imdb: e.imdb, nominees: nominees[e.year] ?? [])
            }
            return winners.isEmpty ? nil : AwardHistory(category: c, winners: winners)
        }
    }

    /// The titles that won its main prizes or were up for them, newest first, and the people who
    /// won most (award-page.ts `buildSeeds`).
    public func summary(_ award: Award) -> (films: [Meta], people: [AwardWinner]) {
        struct Film { var title: String; var year: Int; var series: Bool; var imdb: String? }
        var films: [String: Film] = [:], order: [String] = []
        var people: [AwardWinner.Role: [String: AwardWinner]] = [:], peopleOrder: [AwardWinner.Role: [String]] = [:]
        func add(_ title: String, _ year: Int, _ series: Bool, _ imdb: String?) {
            let k = Self.plain(title)
            guard !title.isEmpty else { return }
            let had = films[k]
            if had == nil || (had?.imdb == nil && imdb != nil) || ((had?.imdb != nil) == (imdb != nil) && year > had!.year) {
                if had == nil { order.append(k) }
                films[k] = Film(title: title, year: year, series: series, imdb: imdb ?? had?.imdb)
            }
        }
        for g in history(award) {
            if award.filmKeys.contains(g.category.key) {
                let series = Self.isSeries(g.category.name)
                for w in g.winners {
                    add(w.work, w.year, series, w.imdb)
                    for n in w.nominees { add(n.title, w.year, series, n.imdb) }
                }
            } else if let role = Self.role(g.category.name) {
                for w in g.winners {
                    for name in w.recipients.flatMap(Self.names) {
                        let k = Self.plain(name)
                        guard !k.isEmpty else { continue }
                        if var had = people[role]?[k] {
                            had.wins += 1
                            if w.year > had.year { had.year = w.year; had.work = w.work }
                            people[role]?[k] = had
                        } else {
                            people[role, default: [:]][k] = AwardWinner(name: name, role: role, work: w.work, year: w.year, wins: 1)
                            peopleOrder[role, default: []].append(k)
                        }
                    }
                }
            }
        }
        let shown = order.compactMap { films[$0] }.filter { $0.imdb?.hasPrefix("tt") == true }.stableSorted { $0.year > $1.year }.prefix(800)
        let most: [(AwardWinner.Role, Int)] = [(.actor, 18), (.director, 14), (.writer, 14)]
        return (
            shown.map { f in
                Meta(id: f.imdb!, type: f.series ? "series" : "movie", name: f.title, poster: "https://images.metahub.space/poster/small/\(f.imdb!)/img",
                     background: CuratedList.backdrop(f.imdb!), releaseInfo: String(f.year))
            },
            most.flatMap { role, n in
                (peopleOrder[role] ?? []).compactMap { people[role]?[$0] }.stableSorted { ($0.wins, $0.year) > ($1.wins, $1.year) }.prefix(n)
            })
    }

    /// Everything a person won or was up for, by prize, the one with most wins first
    /// (awards-history.ts `bundledAwardsForPerson`, `dedupePersonAwards`).
    public func of(person name: String) async -> [PersonAward] {
        let want = Self.plain(name)
        guard !want.isEmpty else { return [] }
        let catalogue = await lists.awards()
        let data = all()
        return catalogue.compactMap { award in
            var best: [String: PersonAward.Entry] = [:], order: [String] = []
            for (_, bucket) in (data[award.type] ?? [:]).sorted(by: { $0.key < $1.key }) {
                for e in bucket.entries where (e.recipients ?? []).contains(where: { $0.utf8.count >= want.utf8.count - 4 && Self.plain($0) == want }) {
                    let entry = PersonAward.Entry(category: bucket.name, year: e.year, won: e.won != false, work: e.title, imdb: e.imdb)
                    let key = "\(Self.plain(e.title ?? name))|\(Self.categoryKey(bucket.name))|\(e.year)"
                    guard let had = best[key] else { best[key] = entry; order.append(key); continue }
                    if entry.won && !had.won { best[key] = entry }
                }
            }
            return order.isEmpty ? nil : PersonAward(award: award, entries: order.compactMap { best[$0] }.stableSorted { $0.year > $1.year })
        }.stableSorted { ($0.wins, $0.nominations) > ($1.wins, $1.nominations) }
    }

    // MARK: Names

    /// Letters and numbers only, without accents.
    static func plain(_ s: String) -> String {
        var out = "", gap = false
        for u in s.decomposedStringWithCompatibilityMapping.lowercased().unicodeScalars {
            if u.properties.isDiacritic || u.properties.generalCategory == .nonspacingMark { continue }
            if u.isASCII, u.properties.isAlphabetic || u.properties.numericType != nil {
                if gap, !out.isEmpty { out += " " }
                gap = false
                out.unicodeScalars.append(u)
            } else { gap = true }
        }
        return out
    }

    static func role(_ category: String) -> AwardWinner.Role? {
        let n = category.lowercased()
        if n.contains("actor") || n.contains("actress") || n.contains("performance") { return .actor }
        if n.contains("director") || n.contains("directing") { return .director }
        return n.contains("screenplay") || n.contains(/\bwrit/) ? .writer : nil
    }

    static func isSeries(_ name: String) -> Bool { name.lowercased().contains(/\bseries\b|television|\btv\b/) }

    public static func namesSeries(_ name: String) -> Bool {
        name.lowercased().contains(/series|television|\btv\b|daytime|talk|host|reality|variety|game show|soap|anthology/)
    }

    /// "Joel Coen & Ethan Coen" is two people; a network or "the novel" is nobody.
    static func names(_ raw: String) -> [String] {
        raw.replacing(/\s*&\s*|\s+[aA][nN][dD]\s+|\s*,\s*/, with: "\u{1}").split(separator: "\u{1}").map { String($0).trimmed }.filter { name in
            let k = plain(name)
            return !k.isEmpty && !nobody.contains(k) && !name.lowercased().contains(/\bbrothers\b/)
        }
    }

    private static let nobody: Set<String> = [
        "various", "various artists", "abc", "cbs", "nbc", "fx", "hbo", "hbo max", "max", "showtime", "amazon", "amazon prime video", "netflix", "hulu", "usa", "amc", "apple tv",
        "the novel", "the play", "the memoir", "the book", "the novella", "the short story", "the television play", "the story", "a story", "novel", "p r", "p n",
    ]

    private static let small: Set<String> = [
        "outstanding", "performance", "by", "a", "an", "the", "in", "of", "for", "role", "award", "awards", "best", "achievement", "motion", "picture", "television", "tv", "miniseries",
        "series", "mini", "and", "or", "at", "as", "to",
    ]

    /// The same category under its names over the years.
    static func categoryKey(_ s: String) -> String { plain(s).split(separator: " ").map(String.init).filter { !small.contains($0) }.joined(separator: " ") }
}

extension Browsing {
    /// TMDB's person of that name (award-page.ts `searchPerson`): the exact name before a near one,
    /// one who works in that role before another, then the better known.
    public func person(named name: String, role: AwardWinner.Role = .actor) async throws -> PersonHit? {
        guard !viewer.isKid else { return nil }
        let found = try await tmdb.get("search/person", ["query": name, "include_adult": "false"])["results"]?.array ?? []
        let want = Awards.plain(name), words = Set(want.split(separator: " "))
        let named = found.compactMap { e in e.object.flatMap { o in o.content("name").map { (o, Awards.plain($0)) } } }
        let exact = named.filter { $0.1 == want }
        let near = exact.isEmpty ? named.filter { n in
            let has = Set(n.1.split(separator: " "))
            return !has.isEmpty && !words.isEmpty && (has.isSubset(of: words) || words.isSubset(of: has))
        } : exact
        let department = switch role { case .actor: "Acting"; case .director: "Directing"; case .writer: "Writing" }
        func score(_ o: JSON.Object) -> Double {
            let d = o.content("known_for_department")
            return (d == nil || d == department ? 1e6 : 0) + (o.double("popularity") ?? 0)
        }
        return near.map(\.0).max { score($0) < score($1) }.flatMap { PersonHit(.object($0)) }
    }
}
