import Foundation

/// A show whose new episodes are saved by themselves (lib/auto-download.ts), kept as the released app keeps it.
public struct AutoSeries: Codable, Hashable, Sendable, Identifiable {
    public struct Stop: Codable, Hashable, Sendable {
        public enum Kind: String, Codable, Sendable { case off, seasonEnd, count }
        public var kind: Kind
        /// So many more episodes, counted from how many there were when that was chosen.
        public var value: Int?
        public var from: Int?

        public init(_ kind: Kind, value: Int? = nil, from: Int? = nil) { self.kind = kind; self.value = value; self.from = from }
        public static let off = Stop(.off), seasonEnd = Stop(.seasonEnd)
        public static func after(_ n: Int) -> Stop { Stop(.count, value: n) }
        public func same(as o: Stop) -> Bool { kind == o.kind && (kind != .count || value == o.value) }
    }

    /// Beside the list of downloads.
    public static let file = "auto-downloads.json"

    public var id: String
    public var title: String
    public var poster: String?
    public var type = "series"
    public var addedAt: Int
    public var allowP2p = false
    public var maxHeight: Int?
    public var stop = Stop.off
    public var lastCheckedAt: Int?
    public var lastGrabbed: String?
    public var grabbedCount = 0
    public var grabbedKeys: [String] = []
    public var nextAirDate: Int?
    public var imdbId: String?
    public var lastError: String?

    public init(id: String, title: String, poster: String? = nil, type: String = "series", addedAt: Int) {
        self.id = id; self.title = title; self.poster = poster; self.type = type; self.addedAt = addedAt
        imdbId = id.hasPrefix("tt") ? id : nil
    }

    public init(from d: any Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        func get<T: Decodable>(_ k: CodingKeys, _ t: T.Type = T.self) -> T? { (try? c.decodeIfPresent(T.self, forKey: k)) ?? nil }
        id = try c.decode(String.self, forKey: .id)
        title = get(.title) ?? ""; poster = get(.poster); type = get(.type) ?? "series"; addedAt = get(.addedAt) ?? nowMs()
        allowP2p = get(.allowP2p) ?? false; maxHeight = get(.maxHeight); stop = get(.stop) ?? .off
        lastCheckedAt = get(.lastCheckedAt); lastGrabbed = get(.lastGrabbed); grabbedCount = get(.grabbedCount) ?? 0
        grabbedKeys = get(.grabbedKeys) ?? []; nextAirDate = get(.nextAirDate); imdbId = get(.imdbId); lastError = get(.lastError)
    }

    /// How many more it may take; nil for as many as come.
    public var left: Int? {
        guard stop.kind == .count, let value = stop.value else { return nil }
        return max(0, value - (grabbedCount - (stop.from ?? grabbedCount)))
    }

    public static func key(_ id: String, _ season: Int, _ episode: Int) -> String { "\(id):S\(season)E\(episode)" }
    public func key(_ v: Video) -> String { Self.key(id, v.season, v.episode) }

    /// The episodes to save now: out since the show was added, and not taken before (episodes.ts).
    public func due(_ videos: [Video], now: Int, has: (Video) -> Bool) -> [Video] {
        var aired = videos.filter { v in v.season >= 1 && Self.out(v).map { $0 <= now && $0 >= addedAt } == true }
        if stop.kind == .seasonEnd, let last = aired.map(\.season).max() { aired = aired.filter { $0.season == last } }
        let taken = Set(grabbedKeys)
        var seen = Set<String>(), out: [Video] = []
        for v in aired.stableSorted(by: { ($0.season, $0.episode) < ($1.season, $1.episode) }) {
            if let left, out.count >= left { break }
            guard !taken.contains(key(v)), !has(v), seen.insert(key(v)).inserted else { continue }
            out.append(v)
        }
        return out
    }

    public static func nextAir(_ videos: [Video], now: Int) -> Int? {
        videos.filter { $0.season >= 1 }.compactMap(out).filter { $0 > now }.min()
    }

    private static func out(_ v: Video) -> Int? { v.released.flatMap(ISODate.instantMs) }

    public mutating func took(_ v: Video) {
        let key = key(v)
        guard !grabbedKeys.contains(key) else { return }
        grabbedKeys.append(key)
        grabbedCount += 1
        lastGrabbed = "S\(v.season)E\(v.episode)"
    }
}

/// What the list says of a show (auto-download-controls.tsx).
public enum AutoText {
    public static let qualities: [(height: Int?, name: String)] = [
        (nil, trKey("any quality")), (2160, trKey("up to 4K")), (1080, trKey("up to 1080p")), (720, trKey("up to 720p"))]
    public static let stops: [AutoSeries.Stop] = [.off, .seasonEnd, .after(1), .after(3), .after(5), .after(10)]

    public static func quality(_ h: Int?) -> String { tr(qualities.first { $0.height == h }?.name ?? "any quality") }
    public static func peers(_ on: Bool) -> String { on ? tr("allow P2P downloads") : tr("cached only") }

    public static func stop(_ s: AutoSeries.Stop) -> String {
        switch s.kind {
        case .off: tr("until I stop")
        case .seasonEnd: tr("until the season ends")
        case .count: s.value == 1 ? tr("for 1 more episode") : tr("for {count} more episodes", ["count": s.value ?? 0])
        }
    }

    public static func check(_ at: Int?, now: Int) -> String {
        guard let at else { return tr("checks periodically") }
        let d = at - now
        if d <= 60_000 { return tr("checks any moment") }
        if d < 3_600_000 { return tr("checks in {count}m", ["count": d / 60_000]) }
        if d < 86_400_000 { return tr("checks in {count}h", ["count": d / 3_600_000]) }
        return tr("checks in {count}d", ["count": d / 86_400_000])
    }

    public static func air(_ at: Int?, now: Int) -> String? {
        guard let at, at > now else { return nil }
        let d = at - now
        if d < 86_400_000 { return tr("next airs in {count}h", ["count": max(1, d / 3_600_000)]) }
        let days = d / 86_400_000
        return days <= 21 ? tr("next airs in {count}d", ["count": days]) : tr("next airs in {count}w", ["count": days / 7])
    }

    /// What it did, how the last look went, when the next episode is out, when it looks again.
    public static func line(_ s: AutoSeries, checksAt: Int?, now: Int) -> [String] {
        let done = s.left == 0, some = s.grabbedCount > 0
        let error = s.lastError.map { tr($0) }
        return [some ? tr("{count} grabbed", ["count": s.grabbedCount]) : error ?? (s.lastCheckedAt == nil ? tr("first check pending") : tr("up to date")),
                some ? s.lastGrabbed.map { tr("last {episode}", ["episode": $0]) } : nil,
                some ? error : nil,
                done ? nil : air(s.nextAirDate, now: now),
                done ? tr("limit reached") : check(checksAt, now: now)].compactMap(\.self)
    }
}

/// Which sources a download that nobody picks may use, in the order to try them (auto-download/resolve.ts).
public enum BestDownload {
    /// `links`: also what an addon links to by itself, where that is a file.
    public static func candidates(_ ranked: [ScoredStream], services: [DebridSlug], maxHeight: Int? = nil, peers: Bool, links: Bool = false) -> [ScoredStream] {
        let fit = ranked.filter { s in
            let name = s.parsed.stream.behaviorHints?.filename ?? s.parsed.stream.behaviorHints?.fileName ?? ""
            return maxHeight.map { height(s.parsed.resolution) <= $0 } ?? true
                && name.range(of: #"\bsample\b"#, options: [.regularExpression, .caseInsensitive]) == nil
                && s.parsed.size.map { $0 >= 10 * 1024 * 1024 } ?? true
        }.stableSorted { $0.score > $1.score }
        let held = fit.filter { SourceRoute.isHeld($0.parsed, by: services) || links && isFile($0.parsed.stream) }.prefix(8)
        guard peers else { return Array(held) }
        return Array(held) + fit.filter { TorrentSource($0.parsed.stream) != nil && !SourceRoute.isHeld($0.parsed, by: services) }.prefix(4)
    }

    private static func isFile(_ s: AddonStream) -> Bool {
        guard TorrentSource(s) == nil, let url = s.url.flatMap({ URL(string: $0) }), ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return false }
        return !DownloadName.isInPieces(url)
    }

    private static func height(_ r: Resolution) -> Int {
        switch r {
        case .k4: 2160
        case .p1080: 1080
        case .p720: 720
        default: 480
        }
    }

    public static func label(_ s: ParsedStream) -> String {
        let quality = [s.resolution.rawValue, s.hdrFormat?.rawValue, s.source == .other ? nil : s.source.rawValue].compactMap(\.self).joined(separator: " ")
        return quality.isEmpty ? s.stream.addonName : "\(quality) · \(s.stream.addonName)"
    }
}

extension Browsing {
    /// The shows of this name, TMDB's and Cinemeta's by turns, eight at most (auto-download-add.tsx).
    public func shows(named words: String) async -> [Meta] {
        async let mine = tmdb.hasKey ? try? matches(words, movie: false) : nil
        async let theirs = try? cinemeta.search("series", words)
        let one = (await mine ?? []).map { m in Meta(id: "tmdb:tv:\(m.id)", type: "series", name: m.name, poster: m.poster, releaseInfo: m.year.map(String.init)) }
        return Self.found(one, await theirs ?? [])
    }

    static func found(_ a: [Meta], _ b: [Meta]) -> [Meta] {
        var seen = Set<String>()
        return Array(byTurns(a, b).filter { m in
            let name = "\(m.name.trimmed.lowercased())|\((m.releaseInfo ?? "").prefix(4))"
            guard !seen.contains(m.id), !seen.contains(name) else { return false }
            seen.formUnion([m.id, name])
            return true
        }.prefix(8))
    }
}
