import Foundation

/// A subtitle a provider answered with, and everything it said about it (SubResult in subtitles/types.ts).
public struct OnlineSubtitle: Hashable, Sendable, Identifiable {
    public enum Source: String, Sendable, CaseIterable {
        case addon, opensubtitles, wyzie, podnapisi, gestdown, subdl, subsource

        /// Add-ons come first, as the viewer chose them; the others are level.
        var priority: Int { self == .addon ? 3 : 2 }

        public var label: String {
            switch self {
            case .addon: "Addon"
            case .opensubtitles: "OpenSubtitles"
            case .wyzie: "Wyzie"
            case .podnapisi: "Podnapisi"
            case .gestdown: "Gestdown"
            case .subdl: "SubDL"
            case .subsource: "SubSource"
            }
        }
    }

    /// How sure a provider is that it is for this very film.
    public struct Match: Hashable, Sendable {
        public enum Sure: String, Sendable {
            case unknown, low, medium, high, exact
            var rank: Int { switch self { case .unknown: 1; case .low: 2; case .medium: 3; case .high: 4; case .exact: 5 } }
        }
        public var score: Double?
        public var sure: Sure?
        public var by: [String]?
        public var reasons: [String]?
        public var degraded: Bool?

        var level: Double {
            guard let score, score.isFinite else { return 0 }
            return max(0, min(1, score > 1 ? score / 100 : score))
        }
    }

    public struct Rating: Hashable, Sendable {
        public var score: Double?, good: Double?, bad: Double?, total: Double?
        var fields: Int { [score, good, bad, total].count { $0 != nil } }
    }

    public var id: String
    public var url: String
    public var lang: String
    public var source: Source
    public var langName: String?
    public var title: String?
    public var displayTitle: String?
    public var label: String?
    public var format: String?
    public var encoding: String?
    public var fps: Double?
    public var hearingImpaired: Bool?
    public var forced: Bool?
    public var foreignOnly: Bool?
    public var machineTranslated: Bool?
    public var fromTrusted: Bool?
    public var release: String?
    public var downloads: Double?
    public var author: String?
    public var uploadedAt: String?
    public var rating: Rating?
    public var productionType: String?
    public var releaseType: String?
    public var archive: Bool?
    public var rawFilename: String?
    public var fileSize: Double?
    public var checksum: String?
    public var season: Double?
    public var episode: Double?
    public var langConfirmed: Bool?
    public var episodeConfirmed: Bool?
    public var idConfirmed: Bool?
    public var match: Match?
    /// Fetching it takes the viewer's key.
    public var needsKey: Bool?
    public var upstream: String?
    /// The provider found it by the film file itself.
    public var exactFile: Bool?
    /// From an add-on on the viewer's own network, which may be fetched there.
    public var localTrusted: Bool?

    init(id: String, url: String, lang: String, source: Source) { self.id = id; self.url = url; self.lang = lang; self.source = source }

    public var from: String {
        guard source == .addon else { return source.label }
        if let upstream, let title, !title.isEmpty, upstream != title { return "\(upstream) · \(title)" }
        return upstream ?? title ?? source.label
    }

    /// Its release, where it has one worth showing (releaseOf in provider-label.ts).
    public var releaseName: String? {
        func meaningful(_ s: String?) -> String? {
            let t = JS.trim(s ?? "")
            return t.length > 3 && t.contains(/[A-Za-z0-9]{2}/) ? t : nil
        }
        return meaningful(release) ?? (source == .addon ? nil : meaningful(title))
    }

    /// As the player's list holds it.
    public var found: FoundSubtitle {
        var o: [(String, JSON)] = [("url", .string(url)), ("lang", .string(lang)), ("id", .string(id)),
                                   ("hearing_impaired", .bool(hearingImpaired ?? false)), ("forced", .bool((forced ?? false) || (foreignOnly ?? false)))]
        if let r = releaseName { o.append(("m", .string(r))) }
        if let format { o.append(("SubFormat", .string(format))) }
        return FoundSubtitle(JSON.Object(o), from: from, openSubtitles: source == .opensubtitles)!
    }

    // MARK: Order

    var text: String { "\(release ?? "") \(title ?? "") \(url)" }

    /// What the provider said that another copy of the same subtitle may lack.
    var richness: Int {
        let texts = [langName, title, displayTitle, label, format, encoding, release, author, uploadedAt, productionType, releaseType, rawFilename, checksum, upstream]
        let numbers = [fps, downloads, fileSize, season, episode]
        let flags = [hearingImpaired, forced, foreignOnly, machineTranslated, fromTrusted, archive, langConfirmed, episodeConfirmed, idConfirmed, exactFile, localTrusted]
        var n = 1 + texts.count { $0?.isEmpty == false } + numbers.count { $0 != nil } + flags.count { $0 != nil } + (rating == nil ? 0 : 4)
        if match != nil { n += 5 }
        if needsKey == true { n += 2 }
        return n
    }

    /// The fields this copy lacks, from another.
    mutating func fill(from o: OnlineSubtitle) {
        func f<T>(_ k: WritableKeyPath<Self, T?>) { if self[keyPath: k] == nil { self[keyPath: k] = o[keyPath: k] } }
        f(\.langName); f(\.title); f(\.displayTitle); f(\.label); f(\.format); f(\.encoding); f(\.fps); f(\.hearingImpaired); f(\.forced)
        f(\.foreignOnly); f(\.machineTranslated); f(\.fromTrusted); f(\.release); f(\.downloads); f(\.author); f(\.uploadedAt); f(\.rating)
        f(\.productionType); f(\.releaseType); f(\.archive); f(\.rawFilename); f(\.fileSize); f(\.checksum); f(\.season); f(\.episode)
        f(\.langConfirmed); f(\.episodeConfirmed); f(\.idConfirmed); f(\.match); f(\.needsKey); f(\.upstream); f(\.exactFile); f(\.localTrusted)
    }
}

/// The order online subtitles are listed in (deduplicateAndRankSubtitleResults in subtitles/search.ts).
public enum SubtitleOrder {
    /// How one fits the film being watched.
    struct Fit {
        var score = 0, confidence = 2, rank = 1, exact = false

        init(_ s: OnlineSubtitle, _ film: ReleaseTags?) {
            guard let film else { return }
            let f = film.fit(s.text)
            exact = s.exactFile == true
            score = f.score + (exact ? 200 : 0) - (s.hearingImpaired == true ? 25 : 0)
            confidence = exact ? 5 : [ReleaseTags.Fit.Confidence.high: 4, .medium: 3, .low: 2, .wrong: 0][f.confidence]!
            rank = f.sourceRank
        }
    }

    private struct Entry { var s: OnlineSubtitle; var fit: Fit; var lang: Int }

    /// Below zero when `a` goes first.
    private static func compare(_ a: Entry, _ b: Entry) -> Int {
        if a.fit.exact != b.fit.exact { return a.fit.exact ? -1 : 1 }
        for (x, y) in [(a.fit.confidence, b.fit.confidence), (a.fit.rank, b.fit.rank), (a.fit.score, b.fit.score)] where x != y { return y - x }
        let d = (b.s.downloads ?? 0) - (a.s.downloads ?? 0)
        if d != 0 { return d < 0 ? -1 : 1 }
        return (a.s.title ?? "").compare(b.s.title ?? "", options: [], range: nil, locale: Locale(identifier: "en_US")).rawValue
    }

    private static func copies(_ a: Entry, _ b: Entry) -> Int {
        func flag(_ x: Bool, _ y: Bool) -> Int { x == y ? 0 : x ? -1 : 1 }
        for r in [flag(a.fit.exact || a.s.exactFile == true, b.fit.exact || b.s.exactFile == true), flag(a.s.needsKey == true, b.s.needsKey == true),
                  (b.s.match?.sure?.rank ?? 0) - (a.s.match?.sure?.rank ?? 0)] where r != 0 { return r }
        let p = (b.s.match?.level ?? 0) - (a.s.match?.level ?? 0)
        if p != 0 { return p < 0 ? -1 : 1 }
        for r in [compare(a, b), b.s.richness - a.s.richness, b.s.source.priority - a.s.source.priority] where r != 0 { return r }
        func key(_ s: OnlineSubtitle) -> String {
            [s.source.rawValue, s.id, s.upstream ?? "", s.release ?? "", s.rawFilename ?? "", s.match?.sure?.rawValue ?? "", JS.string(s.match?.level ?? 0)]
                .joined(separator: "|").lowercased()
        }
        let x = key(a.s), y = key(b.s)
        return x.isBefore(y) ? -1 : y.isBefore(x) ? 1 : 0
    }

    private static func sorted(_ list: [Entry], _ by: (Entry, Entry) -> Int) -> [Entry] {
        list.enumerated().sorted { let r = by($0.element, $1.element); return r != 0 ? r < 0 : $0.offset < $1.offset }.map(\.element)
    }

    /// One of each, the best of the viewer's languages first, then every source in turn so that none
    /// buries the others.
    public static func list(_ all: [OnlineSubtitle], langs: [String], film: ReleaseTags?, standIn: Bool = false) -> [OnlineSubtitle] {
        var order: [String] = [], groups: [String: [Entry]] = [:]
        for s in all where s.localTrusted == true || standIn || SubtitleAddress.isSafe(s.url) {
            let key = "\(SubLang.normalize(s.lang))|\(s.url)|\(s.title ?? "")|\(s.format ?? "")"
            if groups[key] == nil { order.append(key) }
            groups[key, default: []].append(Entry(s: s, fit: Fit(s, film), lang: SubLang.score(s.lang, langs)))
        }
        let list = order.map { key -> Entry in
            let group = sorted(groups[key]!, copies)
            var one = group[0]
            for o in group.dropFirst() { one.s.fill(from: o.s) }
            let matches = group.compactMap(\.s.match)
            if var m = matches.first {
                m.reasons = Set(matches.flatMap { $0.reasons ?? [] }).sorted { $0.isBefore($1) }
                m.by = Set(matches.flatMap { $0.by ?? [] }).sorted { $0.isBefore($1) }
                one.s.match = m
            }
            one.fit = Fit(one.s, film)
            return one
        }
        func byLanguage(_ a: Entry, _ b: Entry) -> Int { a.lang != b.lang ? b.lang - a.lang : compare(a, b) }

        var sources: [OnlineSubtitle.Source] = [], buckets: [OnlineSubtitle.Source: [Entry]] = [:]
        for e in list {
            if buckets[e.s.source] == nil { sources.append(e.s.source) }
            buckets[e.s.source, default: []].append(e)
        }
        for (k, v) in buckets { buckets[k] = sorted(v, byLanguage) }
        sources = sources.enumerated().sorted { $0.element.priority != $1.element.priority ? $0.element.priority > $1.element.priority : $0.offset < $1.offset }.map(\.element)

        let wanted = list.filter { $0.lang > 0 }
        var out: [OnlineSubtitle] = [], seen = Set<OnlineSubtitle>()
        if let best = sorted(wanted.isEmpty ? list : wanted, byLanguage).first { out.append(best.s); seen.insert(best.s) }
        for all in [false, true] {
            var depth = 0, more = true
            while more {
                more = false
                for s in sources {
                    guard let b = buckets[s], depth < b.count else { continue }
                    more = true
                    if all || b[depth].lang > 0, seen.insert(b[depth].s).inserted { out.append(b[depth].s) }
                }
                depth += 1
            }
        }
        return out
    }
}
