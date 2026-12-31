import Foundation

/// The films and series a playlist holds beside its channels (vod.ts, vod-title.ts, vod-classify.ts).
public enum VodKind: String, Sendable {
    case live, movie, series

    private static let videoFile = JSRegex(#"\.(mkv|mp4|avi|m4v|mov|flv|wmv|mpg|mpeg|webm)(\?|$)"#, "i")
    private static let liveFile = JSRegex(#"\.(ts|m3u8)(\?|$)"#, "i")
    private static let movieGroup = JSRegex(#"\b(vod|movie|movies|film|films|cinema|pel[ií]culas?|filme)\b"#, "i")
    private static let seriesGroup = JSRegex(#"\b(serie|series|s[ée]ries|tv ?show|tv ?shows|staffel|temporada)\b"#, "i")
    private static let onDemand = JSRegex(#"\/(movie|series)\/"#, "i")

    private static func declared(_ ch: LiveChannel) -> String { (ch.attrs["tvg-type"].given ?? ch.attrs["type"].given ?? "").lowercased() }

    /// What Live TV shows: everything not said to be a film or a series.
    public static func isLive(_ ch: LiveChannel) -> Bool {
        let d = declared(ch)
        return d != "movie" && d != "series" && !onDemand.test(ch.url)
    }

    public init(_ ch: LiveChannel) {
        switch Self.declared(ch) {
        case "movie": self = .movie; return
        case "series": self = .series; return
        default: break
        }
        let url = ch.url.lowercased()
        if url.utf8Contains("/series/") { self = .series; return }
        if url.utf8Contains("/movie/") { self = .movie; return }
        if url.utf8Contains("/live/") { self = .live; return }
        let address = JSHaystack(ch.url), group = JSHaystack(ch.group ?? "")
        let live = Self.liveFile.test(address), video = !live && Self.videoFile.test(address)
        let series = Self.seriesGroup.test(group)
        if !(video && !series), VodTitle.episode(ch.name) != nil { self = .series; return }
        if live { self = .live; return }
        self = series ? .series : Self.movieGroup.test(group) || video ? .movie : .live
    }
}

public enum VodTitle {
    private static let year = JSRegex(#"\b(19\d{2}|20\d{2})\b"#)
    private static let seasonEpisode = JSRegex(#"\bS(\d{1,2})\s*[._\-\s]?\s*E(\d{1,3})\b"#, "i")
    private static let cross = JSRegex(#"\b(\d{1,2})x(\d{1,3})\b"#)
    private static let noise = JSRegex(#"\b(2160p|1080p|720p|480p|4k|uhd|fhd|hd|sd|hevc|x265|x264|h\.?264|h\.?265|web-?dl|web-?rip|bluray|blu-?ray|bdrip|hdrip|dvdrip|hdtv|multi|dual|multi-?sub|subbed|dubbed|imax|remux|10bit|aac|ac3|eac3|dts|ddp?5\.?1|hdr10?|dolby|atmos|vision)\b"#, "gi")
    private static let bracket = JSRegex(#"[\[(][^\])]*[\])]"#, "g")
    private static let prefix = JSRegex(#"^\s*(?:[A-Z]{2,4}|[\u{1F1E6}-\u{1F1FF}]{2})\s*[|\-:]\s*"#, "u")
    private static let tagged = JSRegex(#"^(.{1,14}?)\s+[|\-:]\s+(.+)$"#)
    private static let tagOnly = JSRegex(#"^[^a-zÀ-￿]{1,14}$"#)
    private static let episodeWord = JSRegex(#"\s*[-|:]?\s*\b(?:episode|ep|part|pt)\b\s*\.?\s*\d{1,3}\s*$"#, "i")
    private static let lastDelimiter = JSRegex(#"^(.*\S)\s+[-|:]\s+\S.*$"#)
    private static let dots = JSRegex("[._]+", "g"), spaces = JSRegex(#"\s{2,}"#, "g"), tail = JSRegex(#"[\-|:]+\s*$"#), head = JSRegex(#"^[\-|:]+\s*"#)

    public static func episode(_ name: String) -> (season: Int, episode: Int)? {
        let h = JSHaystack(name)
        guard let m = seasonEpisode.firstMatch(h) ?? cross.firstMatch(h) else { return nil }
        return (Int(h.string(m.range(1)!))!, Int(h.string(m.range(2)!))!)
    }

    public static func year(_ name: String) -> Int? {
        let h = JSHaystack(name)
        return year.firstMatch(h).flatMap { Int(h.string($0.range(1)!)) }
    }

    /// Providers stack tags before a title: "AR-MA - Title", "AR - EN - Title".
    private static func withoutTags(_ s: String) -> String {
        var s = JS.trim(s)
        for _ in 0..<4 {
            let next = prefix.replacingFirst(in: s, with: "")
            if next != s { s = next; continue }
            let h = JSHaystack(s)
            guard let m = tagged.firstMatch(h), tagOnly.test(JS.trim(h.string(m.range(1)!))) else { break }
            s = JS.trim(h.string(m.range(2)!))
        }
        return s
    }

    public static func clean(_ name: String) -> String {
        func blank(_ re: JSRegex, _ s: String) -> String { re.replacing(in: s) { _, _ in " " } }
        var s = blank(bracket, withoutTags(name))
        for re in [seasonEpisode, cross, year] { s = re.replacingFirst(in: s, with: " ") }
        s = JS.trim(blank(spaces, blank(dots, blank(noise, s))))
        s = JS.trim(tail.replacingFirst(in: s, with: ""))
        s = JS.trim(head.replacingFirst(in: s, with: ""))
        return s.given ?? JS.trim(name)
    }

    /// The show an episode's line is of.
    public static func show(_ name: String) -> String {
        let h = JSHaystack(name)
        if let cut = seasonEpisode.firstMatch(h) ?? cross.firstMatch(h) { return clean(h.string(0..<cut.start)) }
        let stripped = JS.trim(episodeWord.replacingFirst(in: name, with: ""))
        if !stripped.isEmpty, stripped != JS.trim(name) { return clean(stripped) }
        let t = JSHaystack(withoutTags(name))
        if let m = lastDelimiter.firstMatch(t), case let left = t.string(m.range(1)!), !JS.trim(left).isEmpty, !tagOnly.test(JS.trim(left)) { return clean(left) }
        return clean(name)
    }
}

public struct VodFilm: Sendable, Hashable, Identifiable {
    public var id: String
    public var title: String
    public var year: Int?
    public var logo: String?
    public var group: String?
    public var url: String
    public var headers: [String: String]
    public var art: String? { logo.flatMap { LiveAddress.isWeb($0) ? $0 : nil } }
}

public struct VodEpisode: Sendable, Hashable, Identifiable {
    public var season: Int
    public var episode: Int
    public var title: String
    public var url: String
    public var logo: String?
    public var durationSec: Double?
    public var plot: String?
    public var headers: [String: String] = [:]
    public var id: String { "\(season):\(episode):\(url)" }
    public var art: String? { logo.flatMap { LiveAddress.isWeb($0) ? $0 : nil } }
}

public struct VodSeries: Sendable, Hashable, Identifiable {
    public var id: String
    public var title: String
    public var logo: String?
    public var group: String?
    public var episodes: [VodEpisode]
    /// Set when its episodes are asked for from the provider when it is opened.
    public var xtreamId: String?
    public var seasons: [Int] { Array(Set(episodes.map(\.season))).sorted() }
    public var art: String? { logo.flatMap { LiveAddress.isWeb($0) ? $0 : nil } }
}

public struct VodLibrary: Sendable {
    public var films: [VodFilm] = []
    public var series: [VodSeries] = []
    public init() {}

    fileprivate static func norm(_ s: String) -> String {
        var out: [UInt8] = []
        for b in JS.lowercased(s).utf8 {
            if (b >= 0x61 && b <= 0x7A) || (b >= 0x30 && b <= 0x39) { out.append(b) } else if out.last != 0x2D { out.append(0x2D) }
        }
        var u = out[...]
        if u.first == 0x2D { u = u.dropFirst() }
        if u.last == 0x2D { u = u.dropLast() }
        return String(decoding: u, as: UTF8.self)
    }

    public init(_ channels: [LiveChannel], playlistId: String) {
        var made = Building(playlistId: playlistId)
        made.add(channels)
        self = made.library
    }

    /// A library that is still coming in: what there is of it can be shown at any time.
    struct Building {
        let playlistId: String
        private var films: [VodFilm] = [], series: [VodSeries] = []
        private var seen = Set<String>(), at: [String: Int] = [:]
        /// The order of the titles as far as it was worked out: places in `films` and `series`.
        private var filmOrder: [Int] = [], seriesOrder: [Int] = []

        init(playlistId: String) { self.playlistId = playlistId }

        mutating func add(_ channels: [LiveChannel]) {
            for ch in channels {
                switch VodKind(ch) {
                case .live: continue
                case .movie:
                    let title = VodTitle.clean(ch.name), year = VodTitle.year(ch.name)
                    guard seen.insert("\(VodLibrary.norm(title))|\(year ?? 0)").inserted else { continue }
                    films.append(VodFilm(id: "vod:\(ch.id)", title: title, year: year, logo: ch.logo, group: ch.group, url: ch.url, headers: ch.headers))
                case .series:
                    let show = VodTitle.show(ch.name).given ?? VodTitle.clean(ch.name), xtream = ch.attrs["xtream-series-id"].map(JS.trim).given
                    let key = xtream.map { "xtream:\($0)" } ?? VodLibrary.norm(show)
                    let i = at[key] ?? series.count
                    if at[key] == nil {
                        at[key] = i
                        series.append(VodSeries(id: "vod:series:\(playlistId):\(xtream ?? VodLibrary.norm(show))", title: show, logo: ch.logo, group: ch.group, episodes: [], xtreamId: xtream))
                    }
                    if series[i].logo.given == nil, ch.logo.given != nil { series[i].logo = ch.logo }
                    if xtream != nil { continue }
                    let se = VodTitle.episode(ch.name)
                    series[i].episodes.append(VodEpisode(season: se?.season ?? 1, episode: se?.episode ?? 0, title: VodTitle.clean(ch.name), url: ch.url, logo: ch.logo, headers: ch.headers))
                }
            }
        }

        /// Only what came since the last time is sorted, and put in among the rest: a large library
        /// is asked for again and again while it arrives, and no title changes once it is in.
        private static func order(_ order: inout [Int], upTo count: Int, title: (Int) -> String) {
            guard count > order.count else { return }
            let new = Array(order.count..<count).stableSorted { JS.localeBefore(title($0), title($1)) }
            var out: [Int] = []
            out.reserveCapacity(count)
            var from = 0
            for n in new {
                // The first of those already there that comes after it; equals came first and stay first.
                var low = from, high = order.count
                while low < high {
                    let mid = (low + high) / 2
                    if JS.localeBefore(title(n), title(order[mid])) { high = mid } else { low = mid + 1 }
                }
                out += order[from..<low]
                out.append(n)
                from = low
            }
            out += order[from...]
            order = out
        }

        var library: VodLibrary { mutating get {
            var out = VodLibrary(), series = series
            let films = films
            Self.order(&filmOrder, upTo: films.count) { films[$0].title }
            Self.order(&seriesOrder, upTo: series.count) { series[$0].title }
            for i in series.indices {
                // Lines without a number get one in the order of their addresses.
                let none = series[i].episodes.indices.filter { series[i].episodes[$0].episode == 0 }.stableSorted { JS.localeBefore(series[i].episodes[$0].url, series[i].episodes[$1].url) }
                for (n, e) in none.enumerated() { series[i].episodes[e].episode = n + 1 }
                series[i].episodes = series[i].episodes.stableSorted { ($0.season, $0.episode) < ($1.season, $1.episode) }
            }
            out.films = filmOrder.map { films[$0] }
            out.series = seriesOrder.map { series[$0] }
            return out
        } }
    }
}
