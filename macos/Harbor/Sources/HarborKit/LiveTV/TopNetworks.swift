import Foundation

/// A network people look for by name, and how its channels are written.
public struct Network: Sendable, Identifiable {
    public let id: String
    public let name: String
    let match: JSRegex
    let not: JSRegex?
    init(_ id: String, _ name: String, _ match: String, not: String? = nil) {
        self.id = id; self.name = name; self.match = JSRegex(match, "i"); self.not = not.map { JSRegex($0, "i") }
    }
}

public struct NetworkRow: Sendable, Identifiable {
    public let id: String
    public let title: String
    public let networks: [Network]
    init(_ id: String, _ title: String, _ networks: [Network]) { self.id = id; self.title = title; self.networks = networks }
}

/// The best known networks of a region, found among a playlist's channels (top-networks.ts).
public enum TopNetworks {
    public static func rows(region: String) -> [NetworkRow] {
        switch region.uppercased() {
        case "US", "USA": us
        case "BR", "BRA": br
        case "GB", "UK": uk
        default: []
        }
    }

    /// The channels whose group names the region; all of them for a region without rows.
    public static func inRegion(_ channels: [LiveChannel], _ region: String) -> [LiveChannel] {
        let words: [String] = switch region.uppercased() {
        case "US", "USA": ["US", "USA", "AMERICAN"]
        case "BR", "BRA": ["BR", "BRA", "BRASIL", "BRAZIL"]
        case "GB", "UK": ["UK", "GB", "BRITAIN", "BRITISH", "ENGLAND"]
        default: []
        }
        if words.isEmpty { return channels }
        let re = JSRegex("\\b(?:\(words.joined(separator: "|")))\\b")
        var known: [String: Bool] = [:]
        return channels.filter { ch in
            guard let g = ch.group.given else { return false }
            if let k = known[g] { return k }
            let hit = re.test(g.uppercased())
            known[g] = hit
            return hit
        }
    }

    /// The best channel of each network; none stands for two.
    public static func resolve(_ channels: [LiveChannel], _ networks: [Network]) -> [(network: Network, channel: LiveChannel)] {
        let texts = channels.map { JSHaystack("\($0.name) \($0.group ?? "")") }
        var scores: [Int: Score] = [:]
        var claimed = Set<String>()
        var out: [(Network, LiveChannel)] = []
        for n in networks {
            var best: (index: Int, score: Double)?
            for i in channels.indices {
                guard n.match.test(texts[i]), !(n.not?.test(texts[i]) ?? false), !claimed.contains(channels[i].id) else { continue }
                let s = scores[i] ?? Score(channels[i].name)
                scores[i] = s
                let score = s.base + (n.match.test(s.name) ? 30 : 0)
                if score > best?.score ?? -.infinity { best = (i, score) }
            }
            guard let best else { continue }
            claimed.insert(channels[best.index].id)
            out.append((n, channels[best.index]))
        }
        return out
    }

    /// The channel of every network of the rows, no channel twice.
    public static func famous(_ rows: [NetworkRow], among: [LiveChannel]) -> [LiveChannel] { resolve(among, rows.flatMap(\.networks)).map(\.channel) }

    /// `channels` with the famous ones first.
    public static func promoted(_ channels: [LiveChannel], first famous: [LiveChannel]) -> [LiveChannel] {
        if famous.isEmpty { return channels }
        let ids = Set(famous.map(\.id))
        return famous + channels.filter { !ids.contains($0.id) }
    }

    public static func promoted(_ channels: [LiveChannel], _ rows: [NetworkRow], among: [LiveChannel]) -> [LiveChannel] {
        promoted(channels, first: famous(rows, among: among))
    }

    /// How likely a channel is the network itself: not a regional feed, a backup or an event.
    private struct Score {
        let name: JSHaystack
        let base: Double
        private static let rules: [(JSRegex, Double)] = [
            (JSRegex(#"\("#), -25), (JSRegex(#"\s[A-Z]{2}\s"#), -12), (JSRegex(#"\b(HD|FHD|UHD|4K)\b"#, "i"), 5), (JSRegex("east|west", "i"), 3), (JSRegex(#"24\/7"#, "i"), -8),
            (JSRegex(#"\b(NEW YORK|NYC)\b"#, "i"), 22), (JSRegex(#"\bNATIONAL\b"#, "i"), 30), (JSRegex(#"\b(LOS ANGELES|LA)\b"#, "i"), 12), (JSRegex(#"\blive\s+now\b"#, "i"), -30),
            (JSRegex(#"\b(raw|backup|feed|mirror|secondary)\b"#, "i"), -25), (JSRegex(#"\balt\b|\baltern"#, "i"), -20), (JSRegex(#"\bstream\s*\d+\b|\bs\d+\b"#, "i"), -15),
            (JSRegex(#"\b(test|tmp|temp)\b"#, "i"), -30),
        ]
        init(_ s: String) {
            let h = JSHaystack(s)
            name = h
            base = Self.rules.reduce(100) { $0 + ($1.0.test(h) ? $1.1 : 0) } - Double(h.count) * 0.05
        }
    }

    static let us: [NetworkRow] = [
        NetworkRow("us-broadcast", "Broadcast networks", [
            Network("abc", "ABC", #"(?:^|[^a-z0-9])abc(?:$|[^a-z0-9])"#, not: #"family|news\s|abcn\b|spark"#),
            Network("cbs", "CBS", #"(?:^|[^a-z0-9])cbs(?:$|[^a-z0-9])"#, not: #"sports|news\s|cbsn\b|justice"#),
            Network("nbc", "NBC", #"(?:^|[^a-z0-9])nbc(?:$|[^a-z0-9])"#, not: #"msnbc|cnbc|sports|news\s"#),
            Network("fox", "FOX", #"(?:^|[^a-z0-9])fox(?:$|[^a-z0-9])"#, not: #"fox\s+news|fox\s+sports|fox\s+business|news\s"#),
            Network("cw", "The CW", #"\bcw\b"#, not: #"cwseed|news\s"#),
            Network("pbs", "PBS", #"\bpbs\b"#, not: #"kids|news\s"#),
            Network("my-network", "MyNetwork", #"mynetwork"#),
            Network("telemundo", "Telemundo", #"telemundo"#),
            Network("univision", "Univision", #"univision"#, not: #"tudn"#),
            Network("estrella", "Estrella TV", #"estrella"#),
        ]),
        NetworkRow("us-news", "News", [
            Network("cnn", "CNN", #"\bcnn\b"#, not: #"cnn\s+espanol"#),
            Network("fox-news", "FOX News", #"fox\s+news"#),
            Network("msnbc", "MSNBC", #"msnbc"#),
            Network("cnbc", "CNBC", #"\bcnbc\b"#, not: #"world"#),
            Network("fox-business", "FOX Business", #"fox\s+business"#),
            Network("newsmax", "Newsmax", #"newsmax"#),
            Network("oan", "OAN", #"\boan\b|one\s+america\s+news"#),
            Network("newsnation", "NewsNation", #"newsnation"#),
            Network("bbc-america", "BBC America", #"bbc\s+america"#),
            Network("bbc-world", "BBC World", #"bbc\s+world"#),
            Network("bloomberg", "Bloomberg", #"bloomberg"#),
            Network("weather", "Weather Channel", #"weather\s+channel"#),
            Network("c-span", "C-SPAN", #"\bc[\s-]?span\b"#),
        ]),
        NetworkRow("us-sports", "Sports", [
            Network("espn", "ESPN", #"\bespn\b"#, not: #"espn2|espnu|espn\s+news|espn\s+deportes|espn\+|espn\s+plus"#),
            Network("espn2", "ESPN2", #"\bespn2\b"#),
            Network("espn-u", "ESPNU", #"\bespnu\b"#),
            Network("espn-news", "ESPN News", #"espn\s+news"#),
            Network("espn-deportes", "ESPN Deportes", #"espn\s+deportes"#),
            Network("espn-plus", "ESPN+", #"espn\+|espn\s+plus"#),
            Network("fs1", "FOX Sports 1", #"fox\s+sports\s+1|\bfs1\b"#),
            Network("fs2", "FOX Sports 2", #"fox\s+sports\s+2|\bfs2\b"#),
            Network("nbc-sports", "NBC Sports", #"nbc\s+sports"#),
            Network("cbs-sports", "CBS Sports", #"cbs\s+sports"#),
            Network("nfl-network", "NFL Network", #"\bnfl\s+network\b"#),
            Network("nfl-redzone", "NFL RedZone", #"redzone"#),
            Network("nba-tv", "NBA TV", #"\bnba\s+tv\b"#),
            Network("mlb", "MLB Network", #"\bmlb\s+network\b"#),
            Network("nhl", "NHL Network", #"\bnhl\s+network\b"#),
            Network("tennis", "Tennis Channel", #"tennis\s+channel"#),
            Network("golf", "Golf Channel", #"golf\s+channel"#),
            Network("btn", "Big Ten Network", #"big\s+ten\s+network|\bbtn\+?\b"#),
            Network("sec", "SEC Network", #"sec\s+network"#),
            Network("acc", "ACC Network", #"acc\s+network"#),
            Network("olympic", "Olympic Channel", #"olympic\s+channel"#),
            Network("tudn", "TUDN", #"\btudn\b"#),
        ]),
        NetworkRow("us-premium", "Premium movies", [
            Network("hbo", "HBO", #"\bhbo\b"#, not: #"max|latino|hits"#),
            Network("max", "Max", #"hbo\s+max|\bmax\b"#, not: #"cinemax|maxim"#),
            Network("showtime", "Showtime", #"showtime"#),
            Network("starz", "Starz", #"starz"#, not: #"encore"#),
            Network("cinemax", "Cinemax", #"cinemax"#),
            Network("epix", "MGM+", #"\bepix\b|mgm\+|mgm\s+plus"#),
            Network("paramount-plus", "Paramount+", #"paramount\+|paramount\s+plus"#),
            Network("peacock", "Peacock", #"peacock"#),
            Network("apple-tv-plus", "Apple TV+", #"apple\s+tv\+|apple\s+tv\s+plus"#),
            Network("disney-plus", "Disney+", #"disney\+|disney\s+plus"#, not: #"channel|jr|xd"#),
            Network("netflix", "Netflix", #"netflix"#),
            Network("tcm", "Turner Classic Movies", #"turner\s+classic|\btcm\b"#),
        ]),
        NetworkRow("us-entertainment", "Entertainment", [
            Network("amc", "AMC", #"\bamc\b"#, not: #"\+|plus"#),
            Network("fx", "FX", #"\bfx\b"#, not: #"fxx|fxm|fox"#),
            Network("fxx", "FXX", #"\bfxx\b"#),
            Network("fxm", "FXM", #"\bfxm\b"#),
            Network("usa", "USA Network", #"usa\s+network"#),
            Network("tnt", "TNT", #"\btnt\b"#, not: #"sports"#),
            Network("tbs", "TBS", #"\btbs\b"#),
            Network("bravo", "Bravo", #"\bbravo\b"#),
            Network("e", "E!", #"\be!\s|^e!$|\be!\stv"#),
            Network("syfy", "SyFy", #"sy[\s-]?fy"#),
            Network("comedy-central", "Comedy Central", #"comedy\s+central"#),
            Network("paramount-network", "Paramount Network", #"paramount\s+network"#),
            Network("ifc", "IFC", #"\bifc\b"#),
            Network("sundance", "Sundance", #"sundance"#),
            Network("pop-tv", "Pop TV", #"\bpop\s+tv\b"#),
            Network("we-tv", "WE tv", #"\bwe\s+tv\b"#),
            Network("ovation", "Ovation", #"ovation"#),
            Network("reelz", "Reelz", #"reelz"#),
        ]),
        NetworkRow("us-lifestyle", "Lifestyle & Reality", [
            Network("hgtv", "HGTV", #"\bhgtv\b"#),
            Network("food", "Food Network", #"food\s+network"#),
            Network("tlc", "TLC", #"\btlc\b"#),
            Network("lifetime", "Lifetime", #"\blifetime\b"#, not: #"movies"#),
            Network("lifetime-movies", "Lifetime Movies", #"lifetime\s+movies"#),
            Network("own", "OWN", #"\bown\b"#),
            Network("ae", "A&E", #"\ba[\s&]+e\b|a\s*&\s*e"#),
            Network("investigation", "Investigation Discovery", #"investigation\s+discovery|\bid\b\s+channel"#),
            Network("hallmark", "Hallmark", #"hallmark"#, not: #"movies|drama"#),
            Network("hallmark-movies", "Hallmark Movies", #"hallmark\s+movies"#),
            Network("diy", "DIY", #"\bdiy\b"#),
            Network("magnolia", "Magnolia", #"magnolia"#),
            Network("fyi", "FYI", #"\bfyi\b"#),
        ]),
        NetworkRow("us-documentary", "Documentary & Discovery", [
            Network("discovery", "Discovery", #"discovery"#, not: #"science|family|investigation|history"#),
            Network("history", "History", #"\bhistory\b"#, not: #"military|vault"#),
            Network("history2", "History 2", #"history\s+2|h2\b"#),
            Network("natgeo", "Nat Geo", #"nat\s*geo|national\s+geographic"#, not: #"wild|mundo"#),
            Network("natgeo-wild", "Nat Geo Wild", #"nat\s*geo\s+wild"#),
            Network("smithsonian", "Smithsonian", #"smithsonian"#),
            Network("science", "Science Channel", #"science\s+channel"#),
            Network("animal-planet", "Animal Planet", #"animal\s+planet"#),
            Network("travel", "Travel Channel", #"travel\s+channel"#),
            Network("destination", "Destination America", #"destination\s+america"#),
            Network("motortrend", "MotorTrend", #"motor\s*trend"#),
        ]),
        NetworkRow("us-kids", "Kids & Family", [
            Network("disney", "Disney Channel", #"disney\s+channel"#),
            Network("disney-jr", "Disney Jr", #"disney\s+jr"#),
            Network("disney-xd", "Disney XD", #"disney\s+xd"#),
            Network("nickelodeon", "Nickelodeon", #"nickelodeon"#, not: #"jr|nicktoons"#),
            Network("nick-jr", "Nick Jr", #"nick\s+jr"#),
            Network("nicktoons", "Nicktoons", #"nicktoons"#),
            Network("cartoon-network", "Cartoon Network", #"cartoon\s+network"#),
            Network("boomerang", "Boomerang", #"boomerang"#),
            Network("pbs-kids", "PBS Kids", #"pbs\s+kids"#),
            Network("universal-kids", "Universal Kids", #"universal\s+kids"#),
            Network("cartoonito", "Cartoonito", #"cartoonito"#),
            Network("baby-tv", "Baby TV", #"baby\s*tv"#),
        ]),
        NetworkRow("us-music", "Music", [
            Network("mtv", "MTV", #"\bmtv\b"#, not: #"mtv2|live|classic"#),
            Network("mtv2", "MTV2", #"\bmtv2\b"#),
            Network("mtv-classic", "MTV Classic", #"mtv\s+classic"#),
            Network("mtv-live", "MTV Live", #"mtv\s+live"#),
            Network("vh1", "VH1", #"\bvh1\b"#),
            Network("bet", "BET", #"\bbet\b"#, not: #"her"#),
            Network("bet-her", "BET Her", #"bet\s+her"#),
            Network("cmt", "CMT", #"\bcmt\b"#),
            Network("revolt", "Revolt", #"revolt"#),
            Network("axs", "AXS TV", #"\baxs\s+tv\b"#),
        ]),
    ]
    static let br: [NetworkRow] = [
        NetworkRow("br-broadcast", "Rede aberta", [
            Network("globo", "Globo", #"\bglobo\b"#, not: #"news|esporte"#),
            Network("globonews", "GloboNews", #"globo\s*news"#),
            Network("sbt", "SBT", #"\bsbt\b"#),
            Network("record", "Record", #"\brecord\b"#, not: #"news"#),
            Network("record-news", "Record News", #"record\s+news"#),
            Network("band", "Band", #"\bband\b"#, not: #"sports|news"#),
            Network("redetv", "RedeTV!", #"redetv"#),
            Network("cnn-brasil", "CNN Brasil", #"cnn\s+brasil"#),
        ]),
        NetworkRow("br-sports", "Esportes", [
            Network("sportv", "SporTV", #"sportv"#),
            Network("espn-br", "ESPN Brasil", #"espn\s+brasil"#),
            Network("premiere", "Premiere", #"premiere"#),
            Network("combate", "Combate", #"combate"#),
            Network("esporte-interativo", "Esporte Interativo", #"esporte\s+interativo"#),
        ]),
    ]
    static let uk: [NetworkRow] = [
        NetworkRow("uk-broadcast", "Broadcast", [
            Network("bbc-one", "BBC One", #"bbc\s+one"#),
            Network("bbc-two", "BBC Two", #"bbc\s+two"#),
            Network("bbc-three", "BBC Three", #"bbc\s+three"#),
            Network("bbc-four", "BBC Four", #"bbc\s+four"#),
            Network("itv", "ITV", #"\bitv\b"#),
            Network("channel-4", "Channel 4", #"channel\s+4"#),
            Network("channel-5", "Channel 5", #"channel\s+5"#),
            Network("sky-news", "Sky News", #"sky\s+news"#),
        ]),
        NetworkRow("uk-sports", "Sports", [
            Network("sky-sports", "Sky Sports", #"sky\s+sports"#),
            Network("bt-sport", "BT Sport", #"\bbt\s+sport\b"#),
            Network("tnt-sports-uk", "TNT Sports", #"tnt\s+sports"#),
            Network("eurosport", "Eurosport", #"eurosport"#),
        ]),
    ]
}
