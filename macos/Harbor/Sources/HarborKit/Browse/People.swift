import Foundation

/// A person's page (person.tsx).
public struct PersonPage: Hashable, Sendable, Identifiable {
    public var id: Int
    public var name: String
    public var photo: String?
    /// "Acting", "Directing": what TMDB knows them for.
    public var department: String?
    public var born: String?
    public var died: String?
    public var place: String?
    /// Without the asterisks TMDB's texts put around titles.
    public var bio: String?
    public var imdbId: String?
    /// The most popular first.
    public var cast: [PersonCredit]
    public var crew: [PersonCredit]

    private var acts: Bool { ["", "Acting", "Actors"].contains(department ?? "") }

    /// The dozen titles they are known for, by their own craft.
    public var knownFor: [PersonCredit] {
        let pool = (department ?? "Acting") == "Acting" ? cast.filter { !$0.isCameo } : crew.filter { $0.department == department }.distinct(\.media)
        return Array(pool.stableSorted { $0.notable > $1.notable }.prefix(12))
    }

    /// Their best rated parts; none at all when there are fewer than three.
    public var topPerformances: [PersonCredit] {
        let best = cast.filter { !$0.isCameo }.best(12)
        return best.count < 3 ? [] : best
    }

    /// The picture behind the page's top.
    public var backdrop: String? { knownFor.lazy.compactMap(\.meta.background).first }

    /// Everything they did. `minRating` leaves out what is rated lower, or by too few.
    public func filmography(_ sort: FilmographySort = .popularity, minRating: Double = 0) -> Filmography {
        Filmography(cast: cast, crew: crew, sort: sort, minRating: minRating)
    }

    /// How many of their films were watched, of how many (filmography-completion.ts); nil for
    /// fewer than five films, or none watched.
    public func completion(_ watched: (Meta) -> Bool) -> (seen: Int, of: Int)? {
        let films: [PersonCredit]
        if acts {
            films = cast.filter { !$0.isShow && !$0.isCameo }
        } else {
            let jobs = FilmographyGroup.craft(department ?? "")?.jobs ?? []
            films = crew.filter { !$0.isShow && jobs.contains($0.job ?? "") }.distinct(\.id)
        }
        let seen = films.count { watched($0.meta) }
        return films.count < 5 || seen == 0 ? nil : (seen, films.count)
    }

    /// How old they are, or were.
    public func age(_ clock: BrowseClock = BrowseClock()) -> Int? {
        func parts(_ s: String?) -> [Int]? {
            let p = (s ?? "").split(on: "-").compactMap(\.toInt)
            return p.count == 3 ? p : nil
        }
        guard let b = parts(born) else { return nil }
        let now = clock.wall(), end = parts(died) ?? [now.year, now.month, now.day]
        return end[0] - b[0] - ((end[1], end[2]) < (b[1], b[2]) ? 1 : 0)
    }

    /// The text about them, cut at the titles in it that are theirs, so those can be opened (bio.tsx).
    public struct BioPart: Hashable, Sendable {
        public var text: String
        public var credit: PersonCredit?
    }

    public var bioParts: [BioPart] {
        guard let bio else { return [] }
        var named: [String: PersonCredit] = [:]
        for c in cast + crew where c.meta.name.trimmed.count >= 4 {
            if let had = named[c.meta.name.trimmed], had.title.popularity >= c.title.popularity { continue }
            named[c.meta.name.trimmed] = c
        }
        let names = named.keys.sorted { ($0.count, $1) > ($1.count, $0) }.map(NSRegularExpression.escapedPattern).joined(separator: "|")
        guard !names.isEmpty, let rx = try? NSRegularExpression(pattern: "(?<![\\p{L}\\p{N}])(?:\(names))(?![\\p{L}\\p{N}])") else { return [BioPart(text: bio)] }
        let whole = bio as NSString
        var out: [BioPart] = [], at = 0
        for hit in rx.matches(in: bio, range: NSRange(location: 0, length: whole.length)).map(\.range) {
            if hit.location > at { out.append(BioPart(text: whole.substring(with: NSRange(location: at, length: hit.location - at)))) }
            let name = whole.substring(with: hit)
            out.append(BioPart(text: name, credit: named[name]))
            at = hit.location + hit.length
        }
        if at < whole.length { out.append(BioPart(text: whole.substring(from: at))) }
        return out
    }

    static func plain(_ bio: String) -> String {
        bio.replacingOccurrences(of: #"\*{1,2}[ \t]*([^*\n]{1,160}?)[ \t]*\*{1,2}"#, with: "$1", options: .regularExpression)
    }
}

/// People: the weekly lists, and each one's page. A kid profile has neither, so it is given
/// nothing here. One is made for a profile and kept while it is in use.
///
///     let people = browsing.people(saved: files)
///     let list = try await people.list(.trending, .acting)
///     let page = try await people.person(list.people[0].id)
public actor People {
    private let browsing: Browsing
    private let service: String
    private let saved: Store?
    private var pages: [PersonPage] = []
    private var worked: [Int: [Collaborator]] = [:]
    private var manifestKept: (at: Int, manifest: PeopleManifest)?
    private var lists: [String: (at: Int, people: [RankedPerson])] = [:]
    private var popularKept: (at: Int, people: [RankedPerson])?
    private var askingPopular: Task<[RankedPerson], Error>?

    private static let fresh = 6 * 3_600_000, keep = 14 * dayLength
    private static let mostPages = 10, sample = 20

    init(_ browsing: Browsing, service: String, saved: Store?) {
        self.browsing = browsing; self.service = service; self.saved = saved
    }

    // MARK: - A person

    /// Nil when TMDB has no such person.
    public func person(_ id: Int) async throws -> PersonPage? {
        if browsing.viewer.isKid { return nil }
        if let i = pages.firstIndex(where: { $0.id == id }) {
            pages.append(pages.remove(at: i))
            return pages.last
        }
        let options = browsing.options, path = "person/\(id)"
        let raw: JSON.Object
        do { raw = try await browsing.tmdb.get(path, ["append_to_response": "combined_credits,external_ids"]) } catch BrowseFailure.refused(404) { return nil }
        guard var name = raw.content("name") else { return nil }
        func credits(_ o: JSON.Object, _ list: String) -> [JSON] { o["combined_credits"]?[list]?.array ?? [] }
        func key(_ e: JSON) -> String { "\(e["media_type"].text ?? ""):\(e["id"].text ?? "")" }
        let all = credits(raw, "cast") + credits(raw, "crew")

        var english: [String: String] = [:]
        let foreign = options.speaksOther && TitlePeople.isForeign(raw)
        let untranslated = all.contains { e in e.object.map { BrowseTitle.untranslated($0, $0.content("media_type") ?? "", options) } ?? false }
        if foreign || untranslated, let en = try? await browsing.tmdb.get(path, ["append_to_response": "combined_credits", "language": "en-US"]) {
            if foreign { name = en.content("name") ?? name }
            for e in credits(en, "cast") + credits(en, "crew") { english[key(e)] = (e["title"].content ?? e["name"].content)?.trimmed }
        }
        try Task.checkCancellation()
        func read(_ list: String) -> [PersonCredit] {
            credits(raw, list).compactMap { PersonCredit($0, options: options, english: english[key($0)]) }.filter { !($0.title.adult && options.hideAdult) }
        }
        let page = PersonPage(
            id: id, name: name, photo: raw.content("profile_path").map { tmdbImage($0, "h632") }, department: raw.content("known_for_department"),
            born: raw.content("birthday"), died: raw.content("deathday"), place: raw.content("place_of_birth"),
            bio: raw.content("biography").map(PersonPage.plain), imdbId: raw["external_ids"]?["imdb_id"].content,
            cast: read("cast").distinct(\.id).sorted(.popularity), crew: read("crew").sorted(.popularity))
        pages.removeAll { $0.id == id }
        pages.append(page)
        if pages.count > Self.mostPages { pages.removeFirst() }
        return page
    }

    /// Who they often work with (use-collaborators.ts), from the casts of their twenty best known
    /// titles; fewer than three are no row. Ask after the page is drawn: it takes twenty requests.
    public func collaborators(of page: PersonPage) async throws -> [Collaborator] {
        if browsing.viewer.isKid { return [] }
        if let kept = worked[page.id] { return kept }
        let titles = (page.cast + page.crew).filter { !$0.isCameo }.distinct(\.media).stableSorted { $0.notable > $1.notable }.prefix(Self.sample)
        if titles.isEmpty { return [] }
        let gate = RequestGate(3), browsing = browsing
        let found = await withTaskGroup(of: (Int, TitlePeople?).self) { group in
            for (i, t) in titles.enumerated() {
                group.addTask { (i, try? await gate.run { try await browsing.people(in: t.title) }) }
            }
            var out = [TitlePeople?](repeating: nil, count: titles.count)
            for await (i, p) in group { out[i] = p }
            return out.compactMap { $0 }
        }
        try Task.checkCancellation()
        if found.isEmpty { throw browsing.tmdb.hasKey ? BrowseFailure.unreachable : .noKey }
        let ranked = Collaborator.ranked(found, with: page.id)
        let row = ranked.count < Collaborator.fewest ? [] : ranked
        if found.count * 2 >= titles.count { worked[page.id] = row }
        return row
    }

    /// Their place among TMDB's hundred most popular of their department: "Top 12" on their page.
    public func place(_ id: Int, _ department: String?) async -> Int? {
        if browsing.viewer.isKid { return nil }
        return try? await popular().first { $0.id == id && $0.department.rawValue == department ?? "Acting" }?.rank
    }

    // MARK: - The lists

    /// The lists there are; all three when the service can't say.
    public func sources() async -> [PeopleSource] {
        if browsing.viewer.isKid { return [] }
        let found = await manifest()?.sources ?? []
        return found.isEmpty ? PeopleSource.allCases : PeopleSource.allCases.filter(found.contains)
    }

    public func countries() async -> [PeopleManifest.Country] { browsing.viewer.isKid ? [] : await manifest()?.countries ?? [] }

    /// One list, the first a hundred of them (people-rankings.ts). Trending and TMDB's own fall
    /// back to TMDB when the service has none.
    public func list(_ source: PeopleSource, _ department: PeopleDepartment = .acting) async throws -> PeopleList {
        if browsing.viewer.isKid { return PeopleList(people: [], origin: .service) }
        if let list = try await feed(source, department) { return list }
        guard source != .consensus else { throw BrowseFailure.unreachable }
        let people = try await popular().filter { $0.department == department }
        if people.isEmpty { throw BrowseFailure.unreachable }
        return PeopleList(people: people, origin: .tmdb)
    }

    private func feed(_ source: PeopleSource, _ department: PeopleDepartment) async throws -> PeopleList? {
        let key = "harbor.rank.\(source.rawValue):\(department.rawValue):all.v2", now = browsing.clock.now()
        if let kept = lists[key], now - kept.at < Self.fresh { return PeopleList(people: kept.people, origin: .service) }
        func read(_ e: JSON?) -> [RankedPerson]? {
            (e?.array ?? e?["list"]?.array)?.enumerated().compactMap { RankedPerson($1, place: $0 + 1, department) }
        }
        if let manifest = await manifest() {
            // Only the lists the service says it has are asked for.
            if !manifest.sources.contains(source) { return nil }
            if let json = await ask("\(source.rawValue)-\(department.rawValue.lowercased())-all.json"), let people = read(json) {
                lists[key] = (now, people)
                saved?.set(JSON.object(["at": JSON(now), "data": json]).serialized, for: key)
                return PeopleList(people: people, origin: .service)
            }
        }
        try Task.checkCancellation()
        if let kept = lists[key] { return PeopleList(people: kept.people, origin: .kept) }
        guard let text = saved?.string(key), let o = try? JSON(parsing: text), let at = o["at"].looseInt, now - at < Self.keep, let people = read(o["data"]) else { return nil }
        return PeopleList(people: people, origin: .kept)
    }

    private func manifest() async -> PeopleManifest? {
        let now = browsing.clock.now()
        if let kept = manifestKept, now - kept.at < Self.fresh { return kept.manifest }
        guard let found = PeopleManifest(await ask("manifest.json")) else { return manifestKept?.manifest }
        manifestKept = (now, found)
        return found
    }

    /// One of the service's files; nil when it didn't give one.
    private func ask(_ file: String) async -> JSON? {
        guard let r = try? await browsing.http.send(HTTPRequest("GET", "\(service)/rank/\(file)", headers: ["Accept": "application/json"])), r.ok else { return nil }
        return r.json
    }

    /// TMDB's popular people (rankings.tsx), five pages of them, in the hundred first of each department.
    private func popular() async throws -> [RankedPerson] {
        let now = browsing.clock.now()
        if let kept = popularKept, now - kept.at < Self.fresh { return kept.people }
        if let same = askingPopular { return try await same.value }
        let reading = Task { [tmdb = browsing.tmdb] in
            let pages = try await withThrowingTaskGroup(of: (Int, [JSON]).self) { group in
                for page in 1...5 { group.addTask { (page, try await tmdb.get("person/popular", ["page": String(page)]).array("results") ?? []) } }
                var out: [Int: [JSON]] = [:]
                for try await (page, list) in group { out[page] = list }
                return (1...5).flatMap { out[$0] ?? [] }
            }
            var seen = Set<Int>(), count: [PeopleDepartment: Int] = [:]
            return pages.compactMap { e -> RankedPerson? in
                guard var p = RankedPerson(tmdb: e), count[p.department, default: 0] < 100, seen.insert(p.id).inserted else { return nil }
                count[p.department, default: 0] += 1
                p.rank = count[p.department]!
                return p
            }
        }
        askingPopular = reading
        defer { askingPopular = nil }
        let people = try await reading.value
        popularKept = (now, people)
        return people
    }
}

extension BrowseOptions {
    /// Titles and names are asked for in another language than English.
    var speaksOther: Bool { !["", "en"].contains(language.lowercased().substringBefore("-")) }
}

extension Browsing {
    /// `saved` keeps the last lists for two weeks, for when the service can't be reached. A list
    /// is some 100 KB, so it wants files rather than the app's defaults.
    public func people(service: String = harborService, saved: Store? = nil) -> People { People(self, service: service, saved: saved) }

    func people(in title: BrowseTitle) async throws -> TitlePeople {
        let path = "\(title.kind)/\(title.number)/credits", o = try await tmdb.get(path)
        let all = (o.array("cast") ?? []) + (o.array("crew") ?? [])
        var english: [Int: String] = [:]
        if options.speaksOther, all.contains(where: { $0.object.map(TitlePeople.isForeign) ?? false }), let en = try? await tmdb.get(path, ["language": "en-US"]) {
            for e in (en.array("cast") ?? []) + (en.array("crew") ?? []) { if let id = e["id"].looseInt { english[id] = e["name"].content } }
        }
        return TitlePeople(key: "\(title.kind):\(title.number)", o, english: english)
    }
}
