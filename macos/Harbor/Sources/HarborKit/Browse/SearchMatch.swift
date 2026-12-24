import Foundation

// What search does with its answers (search.ts, search-top-match.ts, search-query.ts,
// search-context.tsx): the best match, the merged lists, and what the words themselves ask for.

public struct PersonHit: Hashable, Sendable, Identifiable {
    /// TMDB's.
    public let id: Int
    public let name: String
    public let photo: String?
    /// Two titles, or what they do ("Directing").
    public let knownFor: String
    public let popularity: Double

    init?(_ j: JSON) {
        guard let o = j.object, let id = o.int("id"), let name = o.content("name")?.nilIfBlank else { return nil }
        self.id = id; self.name = name
        photo = o.content("profile_path").map { "https://image.tmdb.org/t/p/w185\($0)" }
        let known = (o.array("known_for") ?? []).compactMap { $0["title"]?.content ?? $0["name"]?.content }.prefix(2).joined(separator: ", ")
        knownFor = known.nilIfBlank ?? o.content("known_for_department") ?? "Cast"
        popularity = o.double("popularity") ?? 0
    }
}

public struct AnimeHit: Hashable, Sendable, Identifiable {
    public var meta: Meta
    /// "TV", "MOVIE", "MUSIC"; the sources spell them their own way.
    public var format: String?
    var mal: Int?
    public var id: String { meta.id }
}

/// What a title-less search asks for: "1999", "Horror", "comedy shows".
public struct SearchIntent: Hashable, Sendable {
    /// Opens with `Browsing.titles(by:kind:)`.
    public let filter: TitleFilter
    /// "movie" or "tv"
    public let kind: String
    public let label: String

    static func of(_ query: String) -> SearchIntent? {
        let q = query.trimmed.lowercased()
        if q.utf8.count == 4, q.hasPrefix("19") || q.hasPrefix("20"), q.utf8.allSatisfy({ (48...57).contains($0) }), let year = Int(q) {
            return SearchIntent(filter: .year(year), kind: "movie", label: "Movies from \(year)")
        }
        for (kind, list, word) in [("movie", Genres.movie, "movies"), ("tv", Genres.tv, "shows")] {
            if let g = list.first(where: { q == $0.name.lowercased() || q == "\($0.name.lowercased()) \(word)" }) {
                return SearchIntent(filter: .genre(id: g.id, name: g.name), kind: kind, label: "\(g.name) \(word)")
            }
        }
        return nil
    }
}

/// search-query.ts: the same search, however it was typed.
func searchKey(_ query: String) -> String {
    query.precomposedStringWithCompatibilityMapping.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
}

/// Letters and digits alone: "Bleach: Thousand-Year Blood War" is "bleach thousand year blood war".
func titleKey(_ name: String) -> String {
    name.precomposedStringWithCompatibilityMapping.lowercased().replacingOccurrences(of: "[^\\p{L}\\p{N}]+", with: " ", options: .regularExpression).trimmed
}

func sameSearchTitle(_ name: String?, _ query: String) -> Bool { name.map { titleKey($0) == titleKey(query) } ?? false }

private func firstYear(_ s: String?) -> Int? {
    s.flatMap { s in s.range(of: "[0-9]{4}", options: .regularExpression).flatMap { Int(s[$0]) } }
}

/// The anime the words name: by its whole title, by how it begins (then the franchise's oldest),
/// or the only one that holds them.
func animeTopMatch(_ anime: [AnimeHit], _ query: String) -> AnimeHit? {
    let wanted = titleKey(query)
    if wanted.isEmpty { return nil }
    if let exact = anime.first(where: { titleKey($0.meta.name) == wanted }) { return exact }
    let begins = wanted.count >= 4 ? anime.filter { titleKey($0.meta.name).hasPrefix(wanted) } : []
    if let oldest = begins.stableSorted(by: { $0.year < $1.year }).first { return oldest }
    let holds = wanted.contains(" ") ? anime.filter { titleKey($0.meta.name).contains(wanted) } : []
    return holds.count == 1 ? holds[0] : nil
}

private extension AnimeHit {
    var year: Int { firstYear(meta.releaseInfo) ?? .max }
    var isMusic: Bool { format?.trimmed.lowercased() == "music" }
    /// A music video, a special or a short: rarely what a bare title asks for.
    var isMinor: Bool { format.map { !["tv", "movie"].contains($0.trimmed.lowercased()) } ?? false }
}

/// Whether a title from the general lists is one of these anime, so only the anime entry is
/// shown. The name isn't enough: "Dune" (2021) isn't the music video "DUNE". Years one apart
/// agree, and a missing one agrees with any.
func isAnimeTwin(_ m: Meta, _ anime: [AnimeHit]) -> Bool {
    let key = titleKey(m.name)
    if key.isEmpty { return false }
    let year = firstYear(m.releaseInfo)
    return anime.contains { a in
        guard titleKey(a.meta.name) == key, !a.isMusic else { return false }
        guard let year, let its = firstYear(a.meta.releaseInfo) else { return true }
        return abs(year - its) <= 1
    }
}

/// The first result: TMDB's or an addon's (`configured`), unless an anime has the very title
/// asked for. A music video or a special gives way to the film or show of its name.
func chooseTopMatch(configured: Meta?, anime: [AnimeHit], query: String, movies: [Meta], shows: [Meta]) -> Meta? {
    guard let hit = animeTopMatch(anime, query), !sameSearchTitle(configured?.name, query) else { return configured }
    if hit.isMinor, let namesake = (movies + shows).first(where: { sameSearchTitle($0.name, query) }) { return configured ?? namesake }
    return hit.meta
}

/// The first addon, in their order, with a title: the one that is what was typed, or begins with it.
func addonTopMatch(_ perAddon: [[Meta]], _ query: String) -> Meta? {
    let wanted = searchKey(query)
    func score(_ m: Meta) -> Int { let n = searchKey(m.name); return n == wanted ? 2 : n.hasPrefix(wanted) ? 1 : 0 }
    for metas in perAddon {
        let fit = metas.filter { !$0.name.isEmpty && ["movie", "series", "anime"].contains($0.type) && $0.members == nil }
        if let best = fit.stableSorted(by: { score($0) > score($1) }).first { return best }
    }
    return nil
}

/// The first list, then what the second adds to it.
func mergeMetas(_ first: [Meta], _ more: [Meta], most: Int = 20) -> [Meta] {
    var seen = Set(first.map(\.id))
    return Array((first + more.filter { !$0.id.isEmpty && seen.insert($0.id).inserted }).prefix(most))
}

/// One title under two ids shows once; two of one name stay when their years say they differ.
func dedupeByTitle(_ list: [Meta]) -> [Meta] {
    var seen: [String: [Meta]] = [:]
    return list.filter { m in
        let key = m.name.lowercased().replacingOccurrences(of: "[^a-z0-9]+", with: " ", options: .regularExpression).trimmed
        if key.isEmpty { return true }
        let year = m.releaseInfo?.take(4) ?? ""
        if seen[key]?.contains(where: { let its = $0.releaseInfo?.take(4) ?? ""; return year.isEmpty || its.isEmpty || year == its }) == true { return false }
        seen[key, default: []].append(m)
        return true
    }
}

/// Close enough to be a slip of the keys: one holds the other, or a fifth of the letters differ.
func nameClose(_ name: String, to query: String) -> Bool {
    let n = Array(name.lowercased().trimmed.utf16), q = Array(query.lowercased().trimmed.utf16)
    if n.isEmpty || q.isEmpty { return false }
    if name.lowercased().trimmed.contains(query.lowercased().trimmed) || query.lowercased().trimmed.contains(name.lowercased().trimmed) { return true }
    var row = Array(0...q.count)
    for i in 1...n.count {
        var corner = row[0]
        row[0] = i
        for j in 1...q.count {
            let change = corner + (n[i - 1] == q[j - 1] ? 0 : 1)
            corner = row[j]
            row[j] = min(row[j] + 1, row[j - 1] + 1, change)
        }
    }
    return row[q.count] <= max(1, Int((Double(q.count) * 0.2 + 0.5).rounded(.down)))
}

/// A profile's last eight searches, newest first, on this Mac (`harbor.search.recent.<profile>`,
/// the Mac app's own key and shape).
public struct RecentSearches: Sendable {
    private let store: Store
    private let key: String
    static let most = 8

    public init(_ store: Store, profile: String) { self.store = store; key = "harbor.search.recent.\(profile)" }

    public var list: [String] {
        Array((store.string(key).flatMap { try? JSON(parsing: $0) }?.array ?? []).compactMap { if case .string(let s) = $0 { s } else { nil } }.filter(Self.keeps).prefix(Self.most))
    }

    /// A link pasted into the box is never kept.
    public func add(_ query: String) {
        let q = query.trimmed
        if !q.isEmpty, Self.keeps(q) { save([q] + list.filter { $0.lowercased() != q.lowercased() }) }
    }

    public func remove(_ query: String) { save(list.filter { $0 != query }) }
    public func clear() { store.remove(key) }
    private func save(_ l: [String]) { store.set(JSON.array(l.prefix(Self.most).map(JSON.string)).serialized, for: key) }

    /// torrent/magnet.ts: neither a magnet, a torrent's hash, nor a video's address.
    static func keeps(_ q: String) -> Bool {
        func like(_ pattern: String, _ s: String) -> Bool { s.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil }
        let v = q.trimmed
        if like("^magnet:", v) || like("^[0-9a-f]{40}$", v) || like("^[a-z2-7]{32}$", v) { return false }
        return !(like("^https?://", v) && like("\\.(mp4|m4v|mkv|webm|mov|avi|ts|m3u8|mpd|flv|wmv|mpg|mpeg|m2ts)$", v.substringBefore("#").substringBefore("?")))
    }
}
