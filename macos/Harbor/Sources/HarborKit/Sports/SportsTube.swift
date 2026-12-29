import Foundation

/// A film about somebody or about a tournament on YouTube, from a league's own channel where it has one
/// (youtube-videos.ts, athlete-youtube.ts).
enum TubePages {
    struct Channel: Sendable, Equatable { var id: String, name: String }
    /// The number each official channel publishes about itself.
    static let channels: [String: Channel] = [
        "UFC": .init(id: "UCvgfXK4nTYKudb0rFR6noLA", name: "UFC"), "PFL": .init(id: "UCPrONRG9hO1f-OrxW-WH-xg", name: "PFL MMA"),
        "ONE": .init(id: "UCiormkBf3jm6mfb7k0yPbKA", name: "ONE Championship"), "BOXING": .init(id: "UCurvRE5fGcdUgCYWgh-BDsg", name: "DAZN Boxing"),
        "NBA": .init(id: "UCWJ2lWNubArHWmf3FIHbfcQ", name: "NBA"), "WNBA": .init(id: "UCO9a_ryN_l7DIDS-VIt-zmw", name: "WNBA"),
        "NFL": .init(id: "UCDVYQ4Zhbm3S2dlz7P1GBDg", name: "NFL"), "MLB": .init(id: "UCoLrcjPV5PbUrUyXq5mjc_A", name: "MLB"),
        "NHL": .init(id: "UCqFMzb-4AUf6WAIbl132QKA", name: "NHL"), "F1": .init(id: "UCB_qr75-ydFVKSF9Dmo6izg", name: "FORMULA 1"),
        "NASCAR": .init(id: "UCuN9hYw2RpoAW8rZ3VK3isA", name: "NASCAR"), "INDY": .init(id: "UCy1F61QvUUQXAXi2Voa_fUw", name: "INDYCAR"),
        "EPL": .init(id: "UCG5qGWdu8nIRZqJ_GgDwQ-w", name: "Premier League"), "UCL": .init(id: "UCyGa1YEx9ST66rYrJTGIKOw", name: "UEFA"),
        "LALIGA": .init(id: "UCTv-XvfzLX3i4IGWAm4sbmA", name: "LALIGA"), "SERIEA": .init(id: "UCBJeMCIeLQos7wacox4hmLQ", name: "Serie A"),
        "TENNIS": .init(id: "UCbcxFkd6B9xUU54InHv4Tig", name: "Tennis TV"), "TENNIS_WTA": .init(id: "UCaBIVVpHjq6j3tSyxwTE-8Q", name: "WTA"),
        "DOTA2": .init(id: "UCTQKT5QqO3h7y32G8VzuySQ", name: "Dota 2"), "LOL": .init(id: "UCvqRdlKsE5Q8mf8YXbdIJLw", name: "LoL Esports"),
        "VALORANT": .init(id: "UCA1d3HFGFUmkKr2JIUA5Vlw", name: "VALORANT Champions Tour"), "CS2": .init(id: "UCPq2ETz4aAGo2Z-8JisDPIA", name: "ESL Counter-Strike"),
        "BLAST": .init(id: "UC9k--dE_UE0Faxzgb_DDkYQ", name: "BLAST Premier"), "RLCS": .init(id: "UCBjQwd62OJgixzW49TKGERg", name: "Rocket League"),
    ]
    private static let aliases = ["LCK": "LOL", "LEC": "LOL", "LPL": "LOL", "LCS": "LOL", "ROCKETLEAGUE": "RLCS", "INDYCAR": "INDY", "NXS": "NASCAR", "NCTS": "NASCAR", "BELL": "PFL", "BELLATOR": "PFL", "ATP": "TENNIS", "WTA": "TENNIS_WTA"]
    static func channels(_ league: String) -> [Channel] {
        let tag = JS.trim(league).uppercased(), key = aliases[tag] ?? tag
        return [channels[key], key == "CS2" ? channels["BLAST"] : nil].compactMap { $0 }
    }

    static let videoId = JSRegex("^[a-zA-Z0-9_-]{11}$")

    /// The JSON an ordinary page of YouTube carries.
    static func data(_ html: String) -> JSON? {
        guard html.utf8.count < 4_000_000 else { return nil }
        for mark in ["var ytInitialData = ", "var ytInitialData=", "window[\"ytInitialData\"] = "] {
            guard let at = html.range(of: mark) else { continue }
            let u = Array(html[at.upperBound...].utf8)
            guard u.first == 0x7B else { continue }
            var depth = 0, quoted = false, escaped = false
            for (i, c) in u.enumerated() {
                if quoted { if escaped { escaped = false } else if c == 0x5C { escaped = true } else if c == 0x22 { quoted = false } }
                else if c == 0x22 { quoted = true } else if c == 0x7B { depth += 1 }
                else if c == 0x7D { depth -= 1; if depth == 0 { return try? JSON(parsing: Data(u[0...i])) } }
            }
        }
        return nil
    }

    private static func words(_ v: JSON?) -> String { v?["simpleText"]?.string ?? (v?["runs"]?.array ?? []).compactMap { $0["text"]?.string }.joined() }

    /// `parseAthleteYoutubePage`: in the order YouTube found them, only what names the person, nothing live.
    static func athlete(_ html: String, _ name: String, channel: Channel?) -> [AthleteClip] {
        let needle = AthletePages.plain(name)
        guard needle.length >= 4, let j = data(html) else { return [] }
        if let channel, j["metadata"]?["channelMetadataRenderer"]?["externalId"]?.string != channel.id { return [] }
        var out: [AthleteClip] = [], seen = Set<String>(), stack = [j["contents"]].compactMap { $0 }, visited = 0
        while let node = stack.popLast(), visited < 20_000, out.count < 12 {
            visited += 1
            if case .array(let a) = node { stack += a.reversed(); continue }
            guard let o = node.object else { continue }
            if let v = o["videoRenderer"] ?? o["gridVideoRenderer"], let id = v["videoId"]?.string, videoId.test(id), !seen.contains(id) {
                let title = words(v["title"]).take(300), by = v["ownerText"] ?? v["shortBylineText"] ?? v["longBylineText"]
                let owner = by?["runs"]?.array?.lazy.compactMap { $0["navigationEndpoint"]?["browseEndpoint"]?["browseId"]?.string }.first
                let marks = "\(v["badges"]?.text ?? "")\(JSON.array([v["badges"] ?? .null, v["thumbnailOverlays"] ?? .null]).serialized)"
                let live = v["upcomingEventData"] != nil || v["isLiveNow"]?.bool == true || ["\"LIVE\"", "\"UPCOMING\"", "\"BADGE_STYLE_TYPE_LIVE_NOW\""].contains { marks.contains($0) }
                if !live, " \(AthletePages.plain(title)) ".contains(" \(needle) "), channel == nil || owner == channel?.id {
                    seen.insert(id)
                    out.append(clip(id, title, by: channel?.name ?? words(by).take(100).nilIfEmpty ?? "YouTube", duration: words(v["lengthText"]).take(15).nilIfEmpty))
                }
            }
            if o["adSlotRenderer"] == nil, o["promotedSparklesWebRenderer"] == nil { stack += o.map(\.value).reversed() }
        }
        return out
    }

    static func clip(_ id: String, _ title: String, by: String, duration: String? = nil, published: String? = nil) -> AthleteClip {
        AthleteClip(id: "youtube:\(id)", title: title, image: "https://i.ytimg.com/vi/\(id)/hqdefault.jpg", url: "https://www.youtube.com/watch?v=\(id)", duration: duration, published: published, publisher: by, tube: id)
    }

    private static let entry = JSRegex(#"<entry\b[^>]*>([\s\S]*?)<\/entry>"#, "g")
    private static func tag(_ xml: String, _ name: String) -> String {
        guard let a = xml.range(of: "<\(name)"), let open = xml[a.upperBound...].firstIndex(of: ">"), let b = xml.range(of: "</\(name)>", range: open..<xml.endIndex) else { return "" }
        var s = JS.trim(String(xml[xml.index(after: open)..<b.lowerBound]))
        for (k, v) in [("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&apos;", "'"), ("&#39;", "'"), ("&amp;", "&")] { s = s.replacingOccurrences(of: k, with: v) }
        return s
    }

    /// `parseSportsYoutubeFeed`: a channel's last films.
    static func feed(_ xml: String, _ channel: Channel) -> [AthleteClip] {
        guard xml.utf8.count < 600_000, xml.contains("<feed"), !xml.contains("<!DOCTYPE"), !xml.contains("<!ENTITY") else { return [] }
        let h = JSHaystack(xml)
        return entry.allMatches(h).prefix(30).compactMap { m in
            guard let e = m.range(1).map({ h.string($0) }) else { return nil }
            let id = tag(e, "yt:videoId"), title = tag(e, "title").take(300), at = tag(e, "published")
            guard videoId.test(id), tag(e, "yt:channelId") == channel.id, !title.isEmpty, JS.parseDate(at, timeZone: .gmt) != nil else { return nil }
            return clip(id, title, by: channel.name, published: at)
        }
    }

    private static let year = JSRegex(#"\b20\d{2}\b"#, "g"), old = JSRegex(#"\b(throwback|rewind|classic|archive|on this day)\b"#)
    private static let pair = JSRegex(#"\b(?:versus|vs?)\b"#), common: Set<String> = ["the", "and", "live", "match", "final", "season", "round", "stage", "group", "week"]

    /// Whether a film is of this tournament: of the last weeks and near its days, naming it, or two of those who play in it against each other.
    static func isOf(_ title: String, published: String?, cup: Esports.Cup, now: Int) -> Bool {
        let day = 86_400_000, words = AthletePages.plain(title)
        guard let at = published.flatMap({ JS.parseDate($0, timeZone: .gmt) }).map({ Int($0) }), at <= now + 300_000, at >= now - 14 * day, !old.test(words) else { return false }
        if let s = cup.startMs, at < s - 30 * day { return false }
        if let e = cup.endMs ?? cup.startMs, at > e + 3 * day { return false }
        let h = JSHaystack(title), years = Set(year.allMatches(h).compactMap { $0.range(0).map { h.string($0) } }), mine = AthletePages.plain(cup.name)
        let own = Set(mine.split(separator: " ").map(String.init).filter { $0.count == 4 && $0.hasPrefix("20") })
        if !years.isEmpty, let s = cup.startMs, years.isDisjoint(with: own.union([String(Calendar(identifier: .gregorian).component(.year, from: Date(timeIntervalSince1970: Double(s) / 1000)))])) { return false }
        // Its name, but for the year: "IEM Katowice", "The International".
        let telling = mine.split(separator: " ").map(String.init).filter { !own.contains($0) }
        if telling.filter({ !common.contains($0) }).count >= 2, " \(words) ".contains(" \(telling.joined(separator: " ")) ") { return true }
        guard pair.test(words) else { return false }
        return cup.teams.map { AthletePages.plain($0.name) }.count { $0.length >= 3 && " \(words) ".contains(" \($0) ") } >= 2
    }
}

/// Asks YouTube the way a browser would, without a key, and keeps what it said for a while.
public actor SportsTube {
    private let http: SportsHTTP
    private let now: @Sendable () -> Int
    private var people: [String: (until: Int, list: [AthleteClip])] = [:], feeds: [String: (until: Int, list: [AthleteClip])] = [:]
    init(_ http: SportsHTTP, now: @escaping @Sendable () -> Int) { self.http = http; self.now = now }
    public init(_ feed: SportsFeed) { self.init(feed.http, now: feed.days.now) }

    /// nil when it couldn't be asked.
    public func clips(_ name: String, league: String) async -> [AthleteClip]? {
        guard AthletePages.plain(name).length >= 4 else { return [] }
        let key = "\(league):\(AthletePages.plain(name))", e = JS.encodeURIComponent
        if let hit = people[key], hit.until > now() { return hit.list }
        var list: [AthleteClip] = []
        if let c = TubePages.channels(league).first, let page = try? await http.text("https://www.youtube.com/channel/\(c.id)/search?query=\(e("\(name.take(100)) highlights"))&hl=en", seconds: 7) {
            list = TubePages.athlete(page, name, channel: c)
        }
        if list.isEmpty {
            guard !Task.isCancelled, let page = try? await http.text("https://www.youtube.com/results?search_query=\(e("\(name.take(100)) \(league.take(40)) highlights"))&hl=en&sp=EgIQAQ%3D%3D", seconds: 7) else { return nil }
            list = TubePages.athlete(page, name, channel: nil)
        }
        if !list.isEmpty { people[key] = (now() + 1_800_000, list) }
        if people.count > 48, let old = people.min(by: { $0.value.until < $1.value.until })?.key { people[old] = nil }
        return list
    }

    /// What the title's own channel has of a tournament.
    public func clips(of cup: Esports.Cup) async -> [AthleteClip] {
        var all: [AthleteClip] = []
        for c in TubePages.channels(cup.title.league) {
            if let hit = feeds[c.id], hit.until > now() { all += hit.list; continue }
            let list = (try? await http.text("https://www.youtube.com/feeds/videos.xml?channel_id=\(c.id)", seconds: 7)).map { TubePages.feed($0, c) } ?? []
            feeds[c.id] = (now() + (list.isEmpty ? 60_000 : 600_000), list)
            all += list
        }
        let at = now()
        return Array(all.filter { TubePages.isOf($0.title, published: $0.published, cup: cup, now: at) }.sorted { ($0.published ?? "") > ($1.published ?? "") }.prefix(8))
    }
}

extension AthleteClip {
    /// YouTube's first, newest first, each once.
    public static func together(_ a: [AthleteClip], _ b: [AthleteClip]) -> [AthleteClip] {
        var seen = Set<String>()
        func at(_ c: AthleteClip) -> Double { c.published.flatMap { JS.parseDate($0, timeZone: .gmt) } ?? 0 }
        let all = (a + b).filter { seen.insert($0.id).inserted }.enumerated()
        return all.sorted { ($0.element.tube == nil ? 1 : 0, -at($0.element), $0.offset) < ($1.element.tube == nil ? 1 : 0, -at($1.element), $1.offset) }.prefix(12).map(\.element)
    }
}
