import Foundation

/// A long season in a grid comes fifty at a time (episode-pager.tsx).
public enum EpisodePages {
    public static let size = 50
    public static func count(_ total: Int) -> Int { max(1, (total + size - 1) / size) }
    public static func range(_ page: Int, of total: Int) -> Range<Int> {
        let start = min(max(page, 0), count(total) - 1) * size
        return start..<min(start + size, total)
    }
    /// The page an episode stands on, by its place in the list.
    public static func page(at index: Int?) -> Int { max(0, (index ?? 0) / size) }
    /// The first, the last and those beside the one that is open, from 0; nil is a gap.
    public static func window(_ page: Int, _ count: Int) -> [Int?] {
        var out: [Int?] = [], last = -1
        for p in Set([0, count - 1, page - 1, page, page + 1]).filter({ (0..<max(count, 1)).contains($0) }).sorted() {
            if p - last > 1 { out.append(nil) }
            out.append(p)
            last = p
        }
        return out
    }
}

/// What a season's own days say about it (helpers.ts, tvdb-order-panel.tsx).
public enum SeasonDays {
    /// It began within the month, or the show's latest episode is of it and no older than a week.
    public static func isNew(_ season: Int, in videos: [Video], _ clock: BrowseClock) -> Bool {
        func out(_ d: String?, _ days: Int) -> Bool { EpisodeDates.away(d, clock).map { (-days...0).contains($0) } ?? false }
        if out(videos.filter { $0.season == season }.compactMap(\.released).min(), 30) { return true }
        let last = videos.filter { $0.season > 0 && (EpisodeDates.away($0.released, clock) ?? 1) <= 0 }.max { ($0.released ?? "") < ($1.released ?? "") }
        return last?.season == season && out(last?.released, 7)
    }

    /// Its last day is this month or still to come.
    public static func isRunning(until: String?, _ clock: BrowseClock) -> Bool { until.map { $0.prefix(7) >= clock.today.prefix(7) } ?? false }
}

/// The episodes an anime's fans can skip, as animefillerlist.com has them (anime-fillers.ts).
public actor AnimeFillers {
    private struct Kept: Codable { var at: Int; var fillers: [Int]; var ok: Bool }
    private let http: HTTPClient
    private let store: Store
    private let clock: @Sendable () -> Int
    private var asking: [String: Task<Set<Int>, Never>] = [:]

    public init(http: HTTPClient, kept: Store, clock: @escaping @Sendable () -> Int = { nowMs() }) { self.http = http; store = kept; self.clock = clock }

    /// By their number through the whole show. Two weeks for an answer, a day for none.
    public func of(_ names: [String], year: Int?) async -> Set<Int> {
        let slugs = Self.slugs(names, year: year)
        guard let key = slugs.first else { return [] }
        if let k = store.string(key).flatMap({ try? JSONDecoder().decode(Kept.self, from: Data($0.utf8)) }), clock() - k.at < (k.ok ? 14 : 1) * dayLength { return Set(k.fillers) }
        if let on = asking[key] { return await on.value }
        let task = Task { () -> Set<Int> in
            var found: Set<Int> = [], ok = false
            for s in slugs {
                guard let r = try? await http.send(HTTPRequest("GET", "https://www.animefillerlist.com/shows/\(s)", headers: ["User-Agent": "Mozilla/5.0 (Macintosh) Harbor"])), r.ok else { continue }
                found = Self.read(r.text); ok = true
                break
            }
            if let d = try? JSONEncoder().encode(Kept(at: clock(), fillers: found.sorted(), ok: ok)) { store.set(String(decoding: d, as: UTF8.self), for: key) }
            return found
        }
        asking[key] = task
        defer { asking[key] = nil }
        return await task.value
    }

    static func slugs(_ names: [String], year: Int?) -> [String] {
        var out: [String] = []
        for n in names {
            let base = n.lowercased().replacing(/['’.:,!?]/, with: "").replacing(/[^a-z0-9]+/, with: "-").replacing(/^-+|-+$/, with: "")
            guard !base.isEmpty else { continue }
            for s in (year.map { ["\(base)-\($0)"] } ?? []) + ["\(base)-tv", base] where !out.contains(s) { out.append(s) }
        }
        return Array(out.prefix(12))
    }

    static func read(_ html: String) -> Set<Int> {
        guard let m = html.firstMatch(of: /<div class="filler"><span class="Label">Filler Episodes:<\/span><span class="Episodes">([\s\S]*?)<\/span>/) else { return [] }
        var out: Set<Int> = []
        for part in m.1.replacing(/<[^>]+>/, with: "").replacing("&nbsp;", with: " ").split(separator: ",") {
            let ends = part.split(separator: "-", omittingEmptySubsequences: false).map { Int($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
            if ends.count == 2, let a = ends[0], let b = ends[1], a <= b, b - a < 5000 { out.formUnion(a...b) } else if ends.count == 1, let n = ends[0] { out.insert(n) }
        }
        return out.filter { $0 > 0 }
    }
}
