import Foundation

/// Where a person's facts lead (person-meta-links.tsx): IMDb's lists of who else was born then, or there.
extension PersonPage {
    public var sameDay: URL? {
        let p = (born ?? "").split(separator: "-").compactMap { Int($0) }
        guard p.count == 3, (1...12).contains(p[1]), (1...31).contains(p[2]) else { return nil }
        return URL(string: "https://www.imdb.com/search/name/?birth_monthday=\(p[1])-\(p[2])")
    }

    public var samePlace: URL? {
        place?.nilIfBlank.flatMap { URL(string: "https://www.imdb.com/search/name/?birth_place=\($0.formURLEncoded)") }
    }

    /// Pictures from what they are known for, for the top of the People page.
    public var stills: [String] {
        var seen = Set<String>()
        return Array(knownFor.compactMap(\.meta.background).filter { seen.insert($0).inserted }.prefix(5))
    }
}

extension PersonCredit {
    /// TMDB's score, where it has one.
    public var listed: Double? { title.score > 0 ? title.score : nil }
}

extension PeopleBand {
    /// Those a list has, for the way to them; one alone is no use (people-tier-band.tsx `presentBands`).
    public static func present(_ people: [RankedPerson]) -> [(band: PeopleBand, first: Int)] {
        let all = allCases.compactMap { b in people.first { PeopleBand(rank: $0.rank) == b }.map { (b, $0.id) } }
        return all.count < 2 ? [] : all
    }
}
