import Foundation

/// Who a page is drawn for. A kid profile only ever gets the Kids page's shelves, and whatever
/// else reaches it goes through `KidsGate`.
public enum Viewer: Hashable, Sendable {
    case everyone
    case kid(age: Int)

    /// The Mac's age for a kid profile that says none (profiles.tsx DEFAULT_KID).
    public static let defaultKidAge = 7

    /// No profile at all is held to the kids' rules, never to the grown-ups'.
    public init(_ profile: Profile?) {
        guard let profile else { self = .kid(age: Self.defaultKidAge); return }
        self = profile.kid ? .kid(age: profile.age ?? Self.defaultKidAge) : .everyone
    }

    public var kidAge: Int? { if case .kid(let age) = self { age } else { nil } }
    public var isKid: Bool { kidAge != nil }
}

/// What a title is rated, as far as the kids' rules ask.
struct KidFacts: Hashable, Sendable {
    var kind: String
    var adult: Bool
    var released: String?
    var genres: [Int]
    /// The US rating: "PG", "TV-Y7"; nil when it has none.
    var rating: String?
}

/// The Kids shelves' rules (kids-specs.ts, Kids.swift) asked of one title: a film rated in the US
/// for this age, out already, neither horror nor thriller, and for the younger ones not an
/// animated film that isn't a family one. A show has to be rated for children, or be one of
/// TMDB's kids' shows when it isn't rated at all. What isn't known doesn't pass.
func suits(_ f: KidFacts, age: Int, today: String) -> Bool {
    if f.adult || f.genres.contains(27) || f.genres.contains(53) { return false }
    guard let out = f.released, !today.isBefore(out.take(10)) else { return false }
    let small = age <= 6
    if f.kind == "movie" {
        guard let r = f.rating, (small ? ["G"] : ["G", "PG"]).contains(r) else { return false }
        return !(age < 10 && f.genres.contains(16) && !f.genres.contains(10751))
    }
    guard let r = f.rating, r != "NR" else { return f.genres.contains(10762) }
    return (small ? ["TV-Y", "TV-G"] : ["TV-Y", "TV-G", "TV-Y7", "TV-Y7-FV", "TV-PG"]).contains(r)
}

/// Keeps a kid profile's pages to what its age may see, whatever the titles came from: the
/// library, a collection, the calendar. Each title's US rating is asked of TMDB once; one that
/// can't be found out, or a profile without a key, is left out.
public actor KidsGate {
    private let tmdb: TmdbBrowse
    public nonisolated let viewer: Viewer
    private var known: [String: KidFacts?] = [:]

    public init(tmdb: TmdbBrowse, viewer: Viewer) { self.tmdb = tmdb; self.viewer = viewer }

    /// The titles this viewer may see, in their order. A grown-up's pass untouched.
    public func allowed(_ metas: [Meta]) async -> [Meta] { await filter(metas) { ($0.id, $0.type) } }

    public func allowed(_ items: [LibItem]) async -> [LibItem] { await filter(items) { ($0.id, $0.type) } }

    public func allows(id: String, type: String) async -> Bool { (try? await knows(id: id, type: type)) ?? false }

    /// As `allows`, and throws where TMDB couldn't be asked.
    public func knows(id: String, type: String) async throws -> Bool {
        guard let age = viewer.kidAge else { return true }
        return try await facts(id, type).map { suits($0, age: age, today: tmdb.clock.utcDate()) } ?? false
    }

    /// The items whose title may be seen; `title` gives its id and type.
    public func filter<T: Sendable>(_ items: [T], _ title: @Sendable (T) -> (String, String)) async -> [T] {
        guard let age = viewer.kidAge else { return items }
        let today = tmdb.clock.utcDate()
        let ids = items.map(title)
        let facts = await withTaskGroup(of: (Int, KidFacts?).self) { group in
            for (i, t) in ids.enumerated() { group.addTask { (i, try? await self.facts(t.0, t.1)) } }
            var out = [KidFacts?](repeating: nil, count: items.count)
            for await (i, f) in group { out[i] = f }
            return out
        }
        return zip(items, facts).filter { _, f in f.map { suits($0, age: age, today: today) } ?? false }.map(\.0)
    }

    /// Nil when TMDB doesn't know it; throws when it couldn't be asked, so it is asked again.
    private func facts(_ id: String, _ type: String) async throws -> KidFacts? {
        let kind = type == "movie" ? "movie" : "tv"
        let cacheKey = "\(kind):\(id)"
        if let hit = known[cacheKey] { return hit }
        let found = try await ask(id, kind)
        known[cacheKey] = .some(found)
        return found
    }

    private func ask(_ id: String, _ kind: String) async throws -> KidFacts? {
        var number: String?
        if let t = Tmdb.tmdbId(id) { number = t.kind == kind ? t.id : nil } else if id.startsWith("tmdb:"), Int(id.dropFirst(5)) != nil { number = String(id.dropFirst(5)) } else if id.startsWith("tt") {
            number = try await tmdb.get("find/\(id.substringBefore(":"))", ["external_source": "imdb_id"])["\(kind)_results"]?[0]?["id"]?.text
        }
        guard let number else { return nil }
        let ratings = kind == "movie" ? "release_dates" : "content_ratings"
        do {
            let o = try await tmdb.get("\(kind)/\(number)", ["append_to_response": ratings])
            return KidFacts(
                kind: kind, adult: o.bool("adult") ?? false, released: o.content(kind == "movie" ? "release_date" : "first_air_date"),
                genres: (o.array("genres") ?? []).compactMap { $0["id"].looseInt }, rating: Tmdb.rating(o.object(ratings), kind, "US"))
        } catch BrowseFailure.refused(404) { return nil }
    }
}
