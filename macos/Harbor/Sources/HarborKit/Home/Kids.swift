import Foundation

// A kid profile, held to what the Mac holds it to: only the Kids shelves, no search or
// settings, a plainer title page, a daily watching limit and a parent PIN to leave.

/// The hash in a profile's vault (vault-section.ts `parentPin`); nil when none, or removed.
public func parentPinOf(_ vault: JSON?) -> String? { SharedPin.of(vault, "parentPin")?.hash }

/// Whether going from `from` to `to` leaves a child's profile that a grown-up's PIN holds (profile-lock.ts).
public func needsParentPin(from: Profile?, to: Profile, held: Bool) -> Bool {
    held && from?.kid == true && from?.syncId != to.syncId
}

/// One day's watching by a kid profile, kept on the device as the Mac keeps its own (curfew.ts).
public struct CurfewRecord: Hashable, Sendable {
    public var day: String
    public var seconds: Int
    public var unlocked: Bool

    public init(day: String, seconds: Int, unlocked: Bool) { self.day = day; self.seconds = seconds; self.unlocked = unlocked }

    public func write() -> String { "\(day)|\(seconds)|\(unlocked)" }

    public static func read(_ stored: String?, today: String) -> CurfewRecord {
        let parts = stored?.split(on: "|")
        guard let parts, parts.count == 3, parts[0] == today else { return CurfewRecord(day: today, seconds: 0, unlocked: false) }
        return CurfewRecord(day: today, seconds: parts[1].toInt ?? 0, unlocked: parts[2] == "true")
    }
}

public func curfewReached(_ limitMinutes: Int?, _ r: CurfewRecord) -> Bool {
    guard let limitMinutes, limitMinutes > 0, !r.unlocked else { return false }
    return r.seconds >= (limitMinutes &* 60).wrappedToInt32
}

private let unsafeCinemetaGenres: Set<String> = ["action", "biography", "crime", "history", "horror", "romance", "thriller", "war"]

/// kids-filter.ts `dropUnsafeCinemetaKids`, for a profile without a TMDB key.
public func kidCinemeta(_ metas: [Meta], yearNow: Int) -> [Meta] {
    metas.filter { m in
        let year = m.releaseInfo?.take(4).toInt
        return (year == nil || year! <= yearNow)
            && !m.genres.contains { unsafeCinemetaGenres.contains($0.trimmed.lowercased()) }
            && (m.genres.contains("Family") || (m.genres.contains("Animation") && m.genres.contains("Comedy")))
    }
}

/// The Mac drops what isn't out yet and what TMDB marks adult from every kids' list.
public func kidSafeTmdb(_ result: JSON.Object, today: String) -> Bool {
    if result["adult"]?.content == "true" { return false }
    guard let out = result["release_date"]?.content ?? result["first_air_date"]?.content else { return true }
    return !today.isBefore(out.take(10))
}

/// A kids' row as TMDB's discover takes it (kids-specs.ts).
public struct KidRow: Hashable, Sendable {
    public let title: String
    public let kind: String
    public let query: String
}

/// Up to this age only what is rated for everyone; from it on, what a parent may want to look at too.
private let youngUntil = 6

private func young(_ age: Int?) -> Bool { age.map { $0 <= youngUntil } ?? false }

/// Below this age an animated film has to be a family film too: PG alone lets in thrillers.
private let familyOnlyUntil = 10

private func animated(_ age: Int?) -> String { age.map { $0 < familyOnlyUntil } ?? false ? "16,10751" : "16" }

private func kidMovie(_ age: Int?) -> String { "&certification_country=US&certification.lte=\(young(age) ? "G" : "PG")&include_adult=false" }
private let noScares = "&without_genres=27,53"

private func movies(_ age: Int?, _ title: String, _ genres: String, _ votes: Int, without: String = noScares) -> KidRow {
    KidRow(title: title, kind: "movie", query: "&with_genres=\(genres)&vote_count.gte=\(votes)&sort_by=popularity.desc\(without)\(kidMovie(age))")
}

private func shows(_ title: String, _ genres: String) -> KidRow {
    KidRow(title: title, kind: "tv", query: "&with_genres=\(genres)&sort_by=popularity.desc\(noScares)&include_adult=false")
}

/// For the youngest no Family TV: TMDB rates no shows, and that genre runs to teenagers'.
public func kidRows(_ age: Int?) -> [KidRow] {
    var rows = [
        movies(age, "Trending for Kids", "10751,16", 200),
        movies(age, "Animated Movies", animated(age), 150),
        movies(age, young(age) ? "Family Movies" : "G and PG Picks", "10751", 100, without: "&without_genres=16,27,53"),
        shows("Kids TV", "10762"),
    ]
    if !young(age) { rows.append(shows("Family TV Nights", "10751")) }
    rows += [
        movies(age, "Adventures", "12,10751", 120),
        movies(age, "Sing-Along and Musicals", "10402,10751", 50),
    ]
    return rows
}

/// The three lists the Mac's Kids hero is drawn from.
public func kidHeroLists(_ age: Int?) -> [String] {
    [
        "&with_genres=10751&vote_average.gte=7.0&vote_count.gte=800&sort_by=vote_average.desc\(noScares)\(kidMovie(age))",
        "&with_genres=\(animated(age))&vote_count.gte=500&sort_by=popularity.desc\(noScares)\(kidMovie(age))",
        "&with_genres=10751&vote_count.gte=400&sort_by=popularity.desc\(noScares)\(kidMovie(age))",
    ]
}

/// As the Mac's Kids page: a title shows once, and a row left with under four is not shown.
public func kidShelves(_ rows: [Row], shown: Set<String>) -> [Row] {
    var seen = shown
    return rows.map { r in Row(r.title, r.items.filter { seen.insert($0.id).inserted }) }.filter { $0.items.count >= 4 }
}
