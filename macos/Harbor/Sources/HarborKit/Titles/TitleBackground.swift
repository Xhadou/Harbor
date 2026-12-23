import Foundation

// What Information says beyond TMDB: the work a film or show is based on (wikidata-graph.ts), what a
// film was shot on (shotonwhat-parser.ts) and the podcasts that talked about it (podcast-criticism).

public struct TitleBackground: Hashable, Sendable {
    public var adaptation: Adaptation?
    public var production: ProductionFacts?
    public var talks: [PodcastTalk] = []
    public init() {}
}

/// The book or play behind it, and what else was made of that.
public struct Adaptation: Codable, Hashable, Sendable {
    public struct Version: Codable, Hashable, Sendable, Identifiable {
        public var tmdb: Int
        public var name: String
        public var year: Int?
        public var isMovie: Bool
        public var id: String { "tmdb:\(isMovie ? "movie" : "tv"):\(tmdb)" }
    }
    public var title: String
    public var authors: [String]
    public var year: Int?
    public var versions: [Version]
}

/// Cameras, lenses and film, as shotonwhat.com lists them.
public struct ProductionFacts: Hashable, Sendable {
    public var acquisition: String?
    public var cameras: [String] = []
    public var lenses: [String] = []
    public var stock: [String] = []
    public var width: String?
    public var aperture: String?
    public var ratio: String?
    public var finish: String?
    public var page: String
}

public struct PodcastTalk: Hashable, Sendable, Identifiable {
    public var id: String
    public var title: String
    public var show: String
    /// Its page at Apple Podcasts.
    public var page: String?
    public var artwork: String?
    public var minutes: Int
    public var year: Int?
}

public actor TitleBackgrounds {
    private struct Kept: Codable { var at: Int; var family: Adaptation? }
    private let http: HTTPClient
    private let store: Store
    private let agent: String
    private let clock: @Sendable () -> Int
    private static let month = 30 * 24 * 3_600_000
    private var production: [String: ProductionFacts?] = [:]
    private var talks: [String: [PodcastTalk]] = [:]

    public init(http: HTTPClient, kept: Store, version: String, clock: @escaping @Sendable () -> Int = { nowMs() }) { self.http = http; store = kept; agent = "Harbor/\(version)"; self.clock = clock }

    // MARK: Based on

    public func adaptation(of imdb: String) async -> Adaptation? {
        guard imdb.wholeMatch(of: /tt\d+/) != nil else { return nil }
        if let k = store.string(imdb).flatMap({ try? JSONDecoder().decode(Kept.self, from: Data($0.utf8)) }), clock() - k.at < Self.month { return k.family }
        async let first = ask(Self.sources(imdb))
        async let second = ask(Self.versions(imdb))
        let (s, v) = await (first, second)
        guard let s else { return nil }
        let family = Self.family(s, v ?? [])
        // Without the other versions it is shown but not kept.
        if v != nil, let text = try? JSONEncoder().encode(Kept(at: clock(), family: family)) { store.set(String(decoding: text, as: UTF8.self), for: imdb) }
        return family
    }

    private func ask(_ query: String) async -> [JSON.Object]? {
        let r = await within(12_000) { [http, agent] in try await http.send(HTTPRequest("GET", "https://query.wikidata.org/sparql?format=json&query=\(query.queryEncoded)", headers: ["Accept": "application/sparql-results+json", "User-Agent": agent])) }
        guard let r, r.ok else { return nil }
        return r.json?["results"]?["bindings"]?.array?.compactMap(\.object)
    }

    private static func sources(_ imdb: String) -> String {
        """
        SELECT ?src ?srcLabel (MIN(?y) AS ?pub) (SAMPLE(?ol) AS ?olId) (SAMPLE(?gut) AS ?gutId) (GROUP_CONCAT(DISTINCT ?authorLabel; separator=" & ") AS ?authors) WHERE {
          ?f wdt:P345 "\(imdb)" ; wdt:P144 ?src .
          OPTIONAL { ?src wdt:P50 ?author }
          OPTIONAL { ?src wdt:P648 ?ol }
          OPTIONAL { ?src wdt:P2034 ?gut }
          OPTIONAL { ?src wdt:P577 ?d . BIND(YEAR(?d) AS ?y) }
          SERVICE wikibase:label { bd:serviceParam wikibase:language "en,mul". ?src rdfs:label ?srcLabel . ?author rdfs:label ?authorLabel }
        }
        GROUP BY ?src ?srcLabel
        LIMIT 6
        """
    }

    private static func versions(_ imdb: String) -> String {
        """
        SELECT ?src ?other ?otherLabel ?kind ?tmdb (MIN(?y) AS ?year) WHERE {
          ?f wdt:P345 "\(imdb)" ; wdt:P144 ?src .
          ?other wdt:P144 ?src .
          VALUES (?prop ?kind) { (wdt:P4947 "movie") (wdt:P4983 "tv") }
          ?other ?prop ?tmdb .
          FILTER(?other != ?f)
          OPTIONAL { ?other wdt:P577 ?d . BIND(YEAR(?d) AS ?y) }
          SERVICE wikibase:label { bd:serviceParam wikibase:language "en,mul". ?other rdfs:label ?otherLabel }
        }
        GROUP BY ?src ?other ?otherLabel ?kind ?tmdb
        ORDER BY ?year
        LIMIT 120
        """
    }

    /// Of several works, the one with the most other versions; none where nothing more than a name is known.
    static func family(_ sources: [JSON.Object], _ others: [JSON.Object]) -> Adaptation? {
        func s(_ r: JSON.Object, _ k: String) -> String? { r.object(k)?.content("value")?.trimmed.nilIfBlank }
        func named(_ n: String?) -> String? { n.flatMap { $0.startsWith("http") ? nil : $0 } }
        var by: [String: [Adaptation.Version]] = [:]
        for r in others {
            guard let src = s(r, "src"), let n = s(r, "tmdb").flatMap(Int.init), let name = named(s(r, "otherLabel")) else { continue }
            let v = Adaptation.Version(tmdb: n, name: name, year: s(r, "year").flatMap(Int.init), isMovie: s(r, "kind") != "tv")
            if by[src]?.contains(where: { $0.id == v.id }) != true { by[src, default: []].append(v) }
        }
        var best: Adaptation?, most = -1
        for r in sources {
            guard let src = s(r, "src"), let title = named(s(r, "srcLabel")) else { continue }
            let authors = (s(r, "authors") ?? "").components(separatedBy: " & ").map(\.trimmed).filter { !$0.isEmpty && !$0.lowercased().startsWith("http") && $0.wholeMatch(of: /Q\d+/) == nil }
            let a = Adaptation(title: title, authors: authors, year: s(r, "pub").flatMap(Int.init), versions: (by[src] ?? []).stableSorted { ($0.year ?? .max) < ($1.year ?? .max) })
            let score = a.versions.count * 100 + (s(r, "gutId") == nil ? 0 : 8) + (s(r, "olId") == nil ? 0 : 4) + (authors.isEmpty ? 0 : 2) + (a.year == nil ? 0 : 1)
            if score > most { most = score; best = a }
        }
        return best.flatMap { $0.versions.isEmpty && $0.authors.isEmpty ? nil : $0 }
    }

    // MARK: Shot on

    public func production(title: String, original: String?, year: Int?, imdb: String?) async -> ProductionFacts? {
        guard let year else { return nil }
        let key = "\(imdb ?? ProductionPage.slug(title)):\(year)"
        if let had = production[key] { return had }
        let titles = [title, original].compactMap { $0?.nilIfBlank }
        var found: ProductionFacts?, answered = true
        for s in ProductionPage.slugs(title, original, year) {
            let url = "https://shotonwhat.com/\(s)"
            guard let r = await within(9000, { [http, agent] in try await http.send(HTTPRequest("GET", url, headers: ["Accept": "text/html", "User-Agent": agent])) }) else { answered = false; continue }
            if r.ok, let facts = ProductionPage(r.text)?.facts(url, imdb: imdb, titles: titles, year: year) { found = facts.isEmpty ? nil : facts; break }
        }
        if answered || found != nil { production[key] = .some(found) }
        return found
    }

    // MARK: Discussed on

    public func talks(title: String, original: String?, year: Int?, directors: [String]) async -> [PodcastTalk] {
        let title = title.trimmed
        guard title.count >= 2 else { return [] }
        let key = [title, original ?? "", "\(year ?? 0)", directors.joined(separator: "/")].joined(separator: "|").lowercased()
        if let had = talks[key] { return had }
        let term = directors.first.map { "\(title) \($0)" } ?? title
        let r = await within(9000) { [http] in try await http.send(HTTPRequest("GET", "https://itunes.apple.com/search?media=podcast&entity=podcastEpisode&limit=25&term=\(term.queryEncoded)")) }
        guard let r, r.ok, let list = r.json?["results"]?.array else { return [] }
        let titles = [title] + (original.flatMap { $0.trimmed.lowercased() == title.lowercased() ? nil : [$0] } ?? [])
        let found = PodcastRank.kept(list.compactMap(\.object), titles: titles, year: year, directors: directors)
        talks[key] = found
        return found
    }
}

// MARK: ShotOnWhat's page

struct ProductionPage {
    let html: String

    /// A page that isn't there is short, whatever it says.
    init?(_ html: String) { guard html.utf16.count >= 2000 else { return nil }; self.html = html }

    static func slug(_ title: String) -> String {
        let plain = String(String.UnicodeScalarView(title.decomposedStringWithCompatibilityMapping.unicodeScalars.filter { !$0.properties.isDiacritic })).lowercased()
        return plain.replacing(/['’:]/, with: "").replacing(/[^a-z0-9]+/, with: "-").trimmingCharacters(in: ["-"])
    }

    static func slugs(_ title: String, _ original: String?, _ year: Int) -> [String] {
        guard (1000...9999).contains(year) else { return [] }
        let short = title.firstMatch(of: /:|\s+-\s+/).map { String(title[..<$0.range.lowerBound]) } ?? title
        var seen = Set<String>()
        return [title, original ?? "", short].map(slug).filter { !$0.isEmpty && seen.insert($0).inserted }.prefix(3).map { "\($0)-\(year)" }
    }

    /// Nil where the page is another film's.
    func facts(_ url: String, imdb: String?, titles: [String], year: Int) -> ProductionFacts? {
        guard isAbout(imdb, titles, year) else { return nil }
        return ProductionFacts(
            acquisition: first("Acquisition"), cameras: collect("cameras", "Cameras", /(?i)\s+Camera$/), lenses: collect("lenses", "Lenses", /(?i)\s+Lenses$/),
            stock: stock, width: first("Film Negative Width", /(?i)\s+Film\s+Negative\s+Width$/), aperture: first("Camera Aperture", /(?i)\s+Camera\s+Aperture$/),
            ratio: first("Distributed Aspect Ratio"), finish: finish, page: url)
    }

    /// It pads IMDb's numbers in its own ways, so they are compared as numbers.
    private func isAbout(_ imdb: String?, _ titles: [String], _ year: Int) -> Bool {
        func number(_ s: Substring) -> Int? { Int(s.dropFirst(2)).flatMap { $0 > 0 ? $0 : nil } }
        let ids = Set((html.matches(of: /(?i)data-id="(tt\d+)"/).map(\.output.1) + html.matches(of: /(?i)imdb\.com\/title\/(tt\d+)/).map(\.output.1)).compactMap(number))
        if let want = imdb.flatMap({ number($0[...]) }), !ids.isEmpty { return ids.contains(want) }
        guard let head = html.firstMatch(of: /(?i)<meta property="og:title" content="([^"]*)"/), let m = Self.plain(String(head.output.1)).wholeMatch(of: /(.*)\((\d{4})\)/) else { return false }
        let own = Self.slug(String(m.output.1))
        return Int(m.output.2) == year && titles.contains { !own.isEmpty && Self.slug($0) == own }
    }

    private static func plain(_ raw: String) -> String { CommentText.unescaped(raw.replacing(/<[^>]+>/, with: " ")).replacing(/\s+/, with: " ").trimmed }

    private func values(_ label: String) -> [(text: String, note: String)] {
        guard let r = try? Regex("(?is)<div class=\"tablediv\">\\s*\(NSRegularExpression.escapedPattern(for: label))\\s*</div>\\s*<div class=\"tablediv_content\">(.*?)</div>"),
              let chunk = html.firstMatch(of: r)?.output[1].substring else { return [] }
        return String(chunk).split(separator: /(?i)<br\s*\/?>/, omittingEmptySubsequences: false).compactMap { p in
            let part = String(p)
            guard !part.contains("addinfonow") else { return nil }
            let note = Self.plain(part.firstMatch(of: /(?is)<small>(.*?)<\/small>/).map { String($0.output.1) } ?? "")
            let text = Self.plain(part.firstMatch(of: /(?is)<a\b[^>]*>(.*?)<\/a>/).map { String($0.output.1) } ?? part)
            return text.isEmpty ? nil : (text, note.wholeMatch(of: /\((.*)\)/).map { String($0.output.1) } ?? note)
        }
    }

    private func first(_ label: String, _ tail: Regex<Substring>? = nil) -> String? {
        values(label).first.flatMap { v in (tail.map { v.text.replacing($0, with: "") } ?? v.text).trimmed.nilIfBlank }
    }

    private static func distinct(_ all: [String], _ most: Int) -> [String] {
        var seen = Set<String>()
        return Array(all.filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }.prefix(most))
    }

    private func collect(_ facet: String, _ label: String, _ tail: Regex<Substring>) -> [String] {
        var units: [(unit: String, name: String)] = []
        for g in html.matches(of: /(?is)<div class="single_page_group"><div class="tablediv">([^<]*)<\/div>(.*?)<\/div>/) {
            let unit = Self.plain(String(g.output.1))
            for a in g.output.2.matches(of: /(?is)<a\b([^>]*)>(.*?)<\/a>/) where !a.output.1.contains("addinfonow") {
                let href = a.output.1.firstMatch(of: /(?i)href="([^"]*)"/)?.output.1 ?? "", name = Self.plain(String(a.output.2))
                if !name.isEmpty, href.contains("/\(facet)/") { units.append((unit, name)) }
            }
        }
        let own = units.stableSorted { $0.unit.localizedCompare($1.unit) == .orderedAscending }.map(\.name)
        return Self.distinct((own + values(label).map(\.text)).map { $0.replacing(tail, with: "").trimmed }, 6)
    }

    private var stock: [String] { Self.distinct(values("Film Negative Stock").map { $0.text.replacing(/(?i)\s+Neg\.?\s+Film$/, with: "").trimmed }, 2) }

    private var finish: String? {
        guard let v = values("Finishing Method").first, let name = v.text.replacing(/(?i)\s+(?:Finishing\s+)?Process$/, with: "").trimmed.nilIfBlank else { return nil }
        return v.note.isEmpty ? name : "\(name) (\(v.note))"
    }
}

extension ProductionFacts {
    var isEmpty: Bool { [acquisition, width, aperture, ratio, finish].allSatisfy { $0 == nil } && cameras.isEmpty && lenses.isEmpty && stock.isEmpty }

    /// Information's lines for it (production-rows.tsx).
    var lines: [(label: String, words: [String])] {
        // "Celluloid" and "Digital Cinema" have words of their own.
        let medium = acquisition.map { $0.containsIgnoringCase("celluloid") ? trKey("Film") : $0.lowercased() == "digital cinema" ? trKey("Digital") : $0 }
        return [
            (trKey("Shot on"), [medium, width, aperture].compactMap(\.self)),
            (cameras.count == 1 ? trKey("Camera") : trKey("Cameras"), cameras),
            (lenses.count == 1 ? trKey("Lens") : trKey("Lenses"), lenses),
            (trKey("Film stock"), stock),
            (trKey("Finish"), [finish, ratio].compactMap(\.self)),
        ].filter { !$0.words.isEmpty }
    }
}

extension TitleFacts {
    /// Information with the rest in it, where the released app has it (info-block.tsx).
    public func lines(with b: TitleBackground?) -> [Line] {
        guard let b else { return lines }
        var out = lines
        func put(_ new: [Line], before labels: Set<String>) { out.insert(contentsOf: new, at: out.firstIndex { labels.contains($0.label) } ?? out.count) }
        if let a = b.adaptation { put([Line(label: trKey("Based on"), value: .source(a))], before: ["Genres", "Budget", "Revenue", "Rating"]) }
        var rest = (b.production?.lines ?? []).enumerated().map { i, l in Line(label: l.label, value: .made(l.words, page: i == 0 ? b.production?.page : nil)) }
        if !b.talks.isEmpty { rest.append(Line(label: trKey("Discussed on"), value: .talks(b.talks))) }
        put(rest, before: ["Rating"])
        return out
    }
}

extension TmdbBrowse {
    /// For a list that has only the title's number.
    public func poster(of v: Adaptation.Version) async -> String? {
        (try? await get("\(v.isMovie ? "movie" : "tv")/\(v.tmdb)"))?.content("poster_path").map { tmdbImage($0, "w154") }
    }
}
