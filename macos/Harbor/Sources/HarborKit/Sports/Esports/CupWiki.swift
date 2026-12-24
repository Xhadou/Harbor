import Foundation

/// A tournament as its wiki tells it (esports-liquipedia.ts): where, by whom, for how much, and round by round.
public struct CupFacts: Codable, Hashable, Sendable {
    public struct Prize: Codable, Hashable, Sendable {
        public var place: String
        public var rank: Int?
        public var usd: Double?
        public var teams: [String]
    }
    public struct Side: Codable, Hashable, Sendable { public var name: String?, score: String; public var winner: Bool }
    public struct Map: Codable, Hashable, Sendable { public var name: String?, scores: [Int]? }
    public struct Match: Codable, Hashable, Sendable, Identifiable {
        public var id: String
        public var sides: [Side]
        public var maps: [Map]
        /// Somebody is named in it.
        var known: Bool { sides.contains { $0.name != nil } }
    }
    public struct Round: Codable, Hashable, Sendable { public var number: Int; public var matches: [Match] }

    public var name: String?
    public var hosts: [String] = []
    public var city: String?, country: String?
    public var venue: String?, venueUrl: String?
    public var usd: Double?
    /// The page that says the prize, where it isn't on this one.
    var usdPage: String?
    public var maps: [String] = []
    public var teams: Int?
    public var format: String?
    public var prizes: [Prize] = []
    /// Each tree of matches, only those somebody is named in.
    public var trees: [[Round]] = []
    /// The page has trees, but their matches are kept elsewhere.
    public var listOnly = false
    /// Where all of it was read. The licence asks that the source be named wherever it is shown.
    public var page = ""
    public static let credit = "Liquipedia (CC BY-SA 3.0)"

    public var place: String? { [city, country].compactMap { $0 }.joined(separator: ", ").nilIfEmpty }
}

/// What a page of the wiki is made of.
enum WikiText {
    struct Template { var name: String; var params: [String: String]; var order: [String]; var args: [String]; var raw: String }

    /// ICU's patterns: a page can be a hundred kilobytes.
    private struct Pattern: @unchecked Sendable {
        let re: NSRegularExpression
        init(_ p: String, _ o: NSRegularExpression.Options = []) { re = try! NSRegularExpression(pattern: p, options: o) }
        func sub(_ s: String, _ with: String) -> String { re.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: with) }
        func first(_ s: String) -> [String?]? {
            re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)).map { m in (0..<m.numberOfRanges).map { Range(m.range(at: $0), in: s).map { String(s[$0]) } } }
        }
    }
    private static let noise = Pattern(#"<!--[\s\S]*?-->|<ref\b[^>]*/>|<ref\b[^>]*>[\s\S]*?</ref>|</?nowiki\s*/?>"#, .caseInsensitive)
    private static let gaps = Pattern(#"[_\s]+"#), spaces = Pattern(#"\s+"#)
    private static let named = Pattern(#"\[\[[^\[\]|]+\|([^\[\]]*)\]\]"#), linked = Pattern(#"\[\[([^\[\]|]+)\]\]"#)
    private static let outside = Pattern(#"\[(?:https?:)?//[^\s\]]+[ \t]+([^\]]*)\]"#), bare = Pattern(#"\[((?:https?:)?//[^\s\]]+)\]"#)
    private static let breaks = Pattern(#"<br\s*/?>"#, .caseInsensitive), tags = Pattern("</?[a-z][^>]*>", .caseInsensitive), bold = Pattern("'''?")
    private static let inner = Pattern(#"\{\{([^{}]*)\}\}"#), address = Pattern(#"\[((?:https?:)?//[^\s\]]+)(?:[ \t]+([^\]]*))?\]"#)
    private static let figure = Pattern(#"\d[\d,. ']*"#), cents = Pattern(#"\.\d{1,2}$"#), lead = Pattern(#"^(\d+)"#)
    private static let elsewhere = Pattern(#"\{\{\s*:\s*([^|}]+?)\s*\}\}"#), slot = Pattern(#"^r(\d+)[a-z]*(\d+)$"#), round = Pattern(#"^r(\d+)$"#)
    private static let ours = Pattern(#"^(?:o\d+)?t1(?:ct|t)$"#), theirs = Pattern(#"^(?:o\d+)?t2(?:ct|t)$"#)

    static func quiet(_ s: String) -> String { noise.sub(s, "") }
    private static func plainName(_ s: String) -> String { gaps.sub(s, " ").trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }

    /// A pipe inside {{...}} or [[...]] belongs to that, not to what is around it.
    static func split(_ body: String) -> [String] {
        let u = Array(body.utf8)
        var out: [String] = [], depth = 0, start = 0, i = 0
        while i < u.count {
            let c = u[i], n = i + 1 < u.count ? u[i + 1] : 0
            if (c == 0x7B || c == 0x5B) && n == c { depth += 1; i += 1 }
            else if (c == 0x7D || c == 0x5D) && n == c { depth = max(0, depth - 1); i += 1 }
            else if c == 0x7C, depth == 0 { out.append(String(decoding: u[start..<i], as: UTF8.self)); start = i + 1 }
            i += 1
        }
        out.append(String(decoding: u[start...], as: UTF8.self))
        return out
    }

    private static func parse(_ raw: String) -> Template {
        var parts = split(String(raw.dropFirst(2).dropLast(2)))
        var t = Template(name: plainName(parts.removeFirst()), params: [:], order: [], args: [], raw: raw)
        for p in parts {
            let trimmed = { (s: Substring) in s.trimmingCharacters(in: .whitespacesAndNewlines) }
            if let eq = p.firstIndex(of: "="), eq > p.startIndex {
                let key = spaces.sub(trimmed(p[..<eq]), " ").lowercased()
                if !key.isEmpty, !key.contains(where: { "{}[]|".contains($0) }) {
                    if t.params[key] == nil { t.order.append(key) }
                    t.params[key] = trimmed(p[p.index(after: eq)...])
                    continue
                }
            }
            t.args.append(trimmed(p[...]))
        }
        return t
    }

    /// Every template with one of these names, however deep, the outer ones first.
    static func templates(_ src: String, _ names: [String]) -> [Template] {
        let u = Array(src.utf8)
        var out: [Template] = [], i = 0
        while i + 1 < u.count {
            guard u[i] == 0x7B, u[i + 1] == 0x7B else { i += 1; continue }
            let head = gaps.sub(String(decoding: u[(i + 2)..<min(u.count, i + 50)], as: UTF8.self), " ").lowercased()
            guard names.contains(where: { n in head.hasPrefix(n) && (head.dropFirst(n.count).first.map { "|} \n".contains($0) } ?? true) }) else { i += 2; continue }
            var depth = 0, j = i, end: Int?
            while j + 1 < u.count {
                let c = u[j]
                if (c == 0x7B || c == 0x7D) && u[j + 1] == c {
                    j += 1
                    depth += c == 0x7B ? 1 : -1
                    if depth == 0 { end = j + 1; break }
                }
                j += 1
            }
            guard let end else { break }
            out.append(parse(String(decoding: u[i..<end], as: UTF8.self)))
            i += 2
        }
        return out
    }

    static func clean(_ value: String?) -> String {
        guard let value, !value.isEmpty else { return "" }
        var s = quiet(value)
        for _ in 0..<4 where s.contains("{{") {
            var out = "", from = s.startIndex
            for m in inner.re.matches(in: s, range: NSRange(s.startIndex..., in: s)) {
                guard let r = Range(m.range, in: s), let g = Range(m.range(at: 1), in: s) else { continue }
                let parts = split(String(s[g]))
                out += s[from..<r.lowerBound]
                out += plainName(parts[0]) == "!" ? "|" : (parts.dropFirst().last { !$0.contains("=") } ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                from = r.upperBound
            }
            s = out + s[from...]
        }
        s = bold.sub(tags.sub(breaks.sub(bare.sub(outside.sub(linked.sub(named.sub(s, "$1"), "$1"), "$1"), "$1"), " "), ""), "")
        return spaces.sub(s, " ").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// "2,881,791", "$1,000,000.00" and "2.881.791" mean the same.
    static func money(_ raw: String?) -> Double? {
        guard let raw, let m = figure.first(inner.sub(quiet(raw), ""))?[0] else { return nil }
        let digits = String(m.filter { $0.isASCII && ($0.isNumber || $0 == ".") })
        guard let v = Double(cents.first(digits) != nil ? digits : digits.replacingOccurrences(of: ".", with: "")), v > 0 else { return nil }
        return v
    }

    /// The box at the top of a tournament's page; nil for a page without one.
    static func facts(_ text: String) -> CupFacts? {
        let src = quiet(text)
        guard let box = templates(src, ["infobox league"]).first else { return nil }
        let p = box.params
        func pick(_ keys: String...) -> String? { keys.lazy.compactMap { clean(p[$0]).nilIfEmpty }.first }
        var out = CupFacts()
        out.name = pick("name", "shortname")
        for k in ["organizer", "organiser"] { for n in 0...6 { let v = clean(p[n == 0 ? k : "\(k)\(n)"]); if !v.isEmpty, !out.hosts.contains(v) { out.hosts.append(v) } } }
        out.maps = (1...9).compactMap { clean(p["map\($0)"]).nilIfEmpty }
        out.city = pick("city", "city1"); out.country = pick("country", "country1"); out.format = pick("format")
        out.teams = Int(clean(p["team_number"]))
        let venue = (p["venue"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if let m = address.first(venue) {
            out.venue = clean(m[2] ?? "").nilIfEmpty
            out.venueUrl = m[1].map { $0.hasPrefix("//") ? "https:\($0)" : $0 }.flatMap { ESPNParse.httpsURL($0)?.text }
        } else { out.venue = clean(venue).nilIfEmpty }
        let usd = p["prizepoolusd"] ?? ""
        out.usdPage = elsewhere.first(usd)?[1]
        if out.usdPage == nil { out.usd = money(usd) }
        out.prizes = prizes(src)
        (out.trees, out.listOnly) = trees(src)
        return out
    }

    private static let sides = ["teamopponent", "soloopponent", "literalopponent"]
    private static func sideName(_ t: Template) -> String { clean([t.args.first, t.params["team"], t.params["p1"], t.params["name"]].lazy.compactMap { $0?.nilIfEmpty }.first) }

    /// Who won how much, place by place.
    static func prizes(_ src: String) -> [CupFacts.Prize] {
        let pools = templates(src, ["teamprizepool", "soloprizepool"]).map(\.raw)
        return (pools.isEmpty ? [src] : pools).flatMap { templates($0, ["slot", "prize pool slot"]) }.compactMap { s in
            let place = clean(s.params["place"] ?? s.args.first), usd = money(s.params["usdprize"])
            let teams = templates(s.raw, sides).map(sideName).filter { !$0.isEmpty }
            guard !place.isEmpty, usd != nil || !teams.isEmpty else { return nil }
            return .init(place: place, rank: lead.first(place)?[1].flatMap { Int($0) }, usd: usd, teams: teams)
        }
    }

    /// The trees somebody is named in, and whether there are only ones nobody is.
    static func trees(_ src: String) -> ([[CupFacts.Round]], Bool) {
        let found = templates(src, ["bracket"])
        let named: [[CupFacts.Round]] = found.compactMap { t in
            var rounds: [Int: [(order: Int, match: CupFacts.Match)]] = [:], seen = 0
            for key in t.order {
                let m = slot.first(key) ?? round.first(key)
                guard let m, let n = m[1].flatMap({ Int($0) }), let match = templates(t.params[key]!, ["match"]).first else { continue }
                seen += 1
                rounds[n, default: []].append((m.count > 2 ? m[2].flatMap { Int($0) } ?? seen : seen, self.match(key, match)))
            }
            let all = rounds.keys.sorted().map { n in CupFacts.Round(number: n, matches: rounds[n]!.sorted { $0.order < $1.order }.map(\.match).filter(\.known)) }.filter { !$0.matches.isEmpty }
            return all.isEmpty ? nil : all
        }
        return (named, named.isEmpty && !found.isEmpty)
    }

    private static func match(_ key: String, _ t: Template) -> CupFacts.Match {
        let p = t.params
        func number(_ s: String?) -> Int? { s.flatMap { Int($0.trimmingCharacters(in: .whitespacesAndNewlines)) } }
        let both = [1, 2].map { n -> CupFacts.Side in
            guard let s = templates(p["opponent\(n)"] ?? "", sides).first else { return .init(name: nil, score: "", winner: false) }
            return .init(name: sideName(s).nilIfEmpty, score: clean(s.params["score"]), winner: s.params["win"] == "1")
        }
        let maps = (1...9).compactMap { n -> CupFacts.Map? in
            guard let m = templates(p["map\(n)"] ?? "", ["map"]).first else { return nil }
            var scores: [Int]?
            if let a = number(m.params["score1"]), let b = number(m.params["score2"]) { scores = [a, b] } else {
                // Counter-Strike's are written half by half.
                let h = [ours, theirs].map { side in m.params.filter { side.first($0.key) != nil }.reduce(0) { $0 + (number($1.value) ?? 0) } }
                if h[0] + h[1] > 0 { scores = h }
            }
            return .init(name: clean(m.params["map"]?.nilIfEmpty ?? m.args.first).nilIfEmpty, scores: scores)
        }
        return .init(id: key, sides: both, maps: maps)
    }
}

extension Esports.Title {
    /// The wiki of its own.
    var wiki: String {
        switch self {
        case .cs2: "counterstrike"
        case .dota2: "dota2"
        case .valorant: "valorant"
        case .lol: "leagueoflegends"
        case .rocketleague: "rocketleague"
        }
    }
}

extension Esports.Cup {
    /// What its page may be called: a name can't be looked up without a key, so it is guessed.
    var pages: [String] {
        let year = JSRegex(#"\b(20\d{2})\b"#).firstMatch(name).flatMap { m in m.range(1).map { JSHaystack(name).string($0) } }
        var out: [String] = []
        if title == .dota2, series == "The International" { out.append("The International/\(year ?? "")") }
        out.append(name)
        var seen = Set<String>()
        return out.map(JS.trim).filter { $0.length > 2 && !$0.hasSuffix("/") && seen.insert($0).inserted }
    }
}

/// Reads the wiki the way it asks to be read: one page every two seconds, silence for a while after a
/// refusal, and nothing twice that is still good.
public actor CupWiki {
    private struct Kept: Codable, Sendable { var at: Int, text: String }
    private let http: any HTTPClient
    private let folder: URL?
    private let now: @Sendable () -> Int
    private let gap: Int
    private var next = 0
    private var last: Task<Void, Never>?
    private var missing = Set<String>()
    private var asking: [String: Task<String?, Never>] = [:]
    private static let agent = "HarborEsports/1.0 (https://github.com/Xhadou/Harbor)", most = 96, large = 4_000_000

    public init(_ http: any HTTPClient, folder: URL?, gap: Int = 2000, now: @escaping @Sendable () -> Int = { nowMs() }) { self.http = http; self.folder = folder; self.gap = gap; self.now = now }

    /// nil when no page of the cup's name is found.
    public func facts(_ cup: Esports.Cup) async -> CupFacts? {
        let wiki = cup.title.wiki, good = switch cup.state { case .live: 15 * 60_000; case .post: 30 * 86_400_000; default: 6 * 3_600_000 }
        for page in cup.pages where !missing.contains("\(wiki)/\(page)") {
            guard let text = await text(wiki, page, good) else { if Task.isCancelled { return nil }; continue }
            guard var f = WikiText.facts(text) else { missing.insert("\(wiki)/\(page)"); continue }
            f.page = Self.address(wiki, page)
            if let p = f.usdPage, let t = await self.text(wiki, p, good) { f.usd = WikiText.money(t) }
            // Only two of the wikis keep their matches on the page.
            if ![.cs2, .rocketleague].contains(cup.title) { f.trees = []; f.listOnly = true }
            return f
        }
        return nil
    }

    static func address(_ wiki: String, _ page: String) -> String {
        "https://liquipedia.net/\(wiki)/" + page.split(separator: "/").map { JS.encodeURIComponent($0.replacingOccurrences(of: " ", with: "_")) }.joined(separator: "/")
    }

    private func text(_ wiki: String, _ page: String, _ good: Int) async -> String? {
        let key = "\(wiki)/\(page)"
        if let t = asking[key] { return await t.value }
        let t = Task { await read(wiki, page, key, good) }
        asking[key] = t
        defer { asking[key] = nil }
        return await t.value
    }

    private func read(_ wiki: String, _ page: String, _ key: String, _ good: Int) async -> String? {
        let file = folder?.appending(path: JS.encodeURIComponent(key) + ".json"), had = file.flatMap { try? JSONDecoder().decode(Kept.self, from: Data(contentsOf: $0)) }
        if let had, now() - had.at < good { return had.text }
        await turn()
        let url = "https://liquipedia.net/\(wiki)/api.php?format=json&formatversion=2&action=query&prop=revisions&rvprop=content&rvslots=main&titles=\(JS.encodeURIComponent(page))"
        guard let r = try? await http.send(HTTPRequest("GET", url, headers: ["User-Agent": Self.agent, "Api-User-Agent": Self.agent, "Accept": "application/json"])) else { return had?.text }
        // A refusal repeated grows into a ban.
        if [403, 429, 503].contains(r.status) { next = max(next, now() + 120_000) }
        guard r.ok, r.body.count < Self.large, let j = r.json, j["error"] == nil else { return had?.text }
        guard let text = j["query"]?["pages"]?.array?.first?["revisions"]?.array?.first?["slots"]?["main"]?["content"]?.string, !text.isEmpty else {
            missing.insert(key)
            return had?.text
        }
        if let folder, let file, let d = try? JSONEncoder().encode(Kept(at: now(), text: text)) {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? d.write(to: file, options: .atomic)
            tidy(folder)
        }
        return text
    }

    /// One after another, each a little after the one before.
    private func turn() async {
        let before = last
        let mine = Task { await before?.value; await rest() }
        last = mine
        await mine.value
    }
    private func rest() async {
        // Counted from when it is really asked, and a refusal that comes meanwhile is waited for too.
        while next > now(), !Task.isCancelled { try? await Task.sleep(for: .milliseconds(next - now())) }
        next = now() + gap
    }

    private func tidy(_ folder: URL) {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey]
        guard let all = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys)), all.count > Self.most else { return }
        let dated = all.map { ($0, (try? $0.resourceValues(forKeys: keys))?.contentModificationDate ?? .distantPast) }.sorted { $0.1 < $1.1 }
        for (u, _) in dated.prefix(all.count - Self.most) { try? FileManager.default.removeItem(at: u) }
    }
}

extension CupFacts {
    /// A map it is played on, with its drawing where the tables have one (eventMapArt).
    public struct Ground: Hashable, Sendable, Identifiable {
        public var name: String, map: SportsData.EsportsMap?
        public var id: String { name }
    }

    /// Riot's own names of Valorant's maps.
    private static let codenames = ["bonsai": "Split", "canyon": "Fracture", "duality": "Bind", "foxtrot": "Breeze", "port": "Icebox", "triad": "Haven"]

    public func grounds(_ title: Esports.Title, _ data: SportsData = .current) -> [Ground] {
        func key(_ s: String) -> String { String(s.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }) }
        var seen = Set<String>()
        return maps.compactMap { raw in
            let name = title == .valorant ? Self.codenames[key(raw)] ?? raw : raw, k = key(name)
            let map = data.esportsMaps[title.rawValue]?.first { key($0.name) == k || key($0.id) == k }
            guard !k.isEmpty, seen.insert(map?.id ?? k).inserted else { return nil }
            return Ground(name: map?.name ?? name, map: map)
        }
    }
}
