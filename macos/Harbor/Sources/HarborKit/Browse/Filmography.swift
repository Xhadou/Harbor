import Foundation

/// One title a person worked on, and as what (tmdb-people.ts `PersonCredit`).
public struct PersonCredit: Hashable, Sendable, Identifiable {
    public var title: BrowseTitle
    public var character: String?
    public var job: String?
    public var department: String?
    /// How many episodes they were in; a film has none.
    public var episodes: Int?
    /// Their place in the cast, 0 first.
    public var order: Int?

    public var meta: Meta { title.meta }
    public var id: String { "\(media):\(job ?? "")" }
    /// What stands under the card.
    public var role: String? { character ?? job }

    var media: String { "\(title.kind):\(title.number)" }
    var isShow: Bool { title.kind == "tv" }

    /// `english` stands in for a name TMDB had no translation of.
    init?(_ e: JSON, options: BrowseOptions, english: String? = nil) {
        guard let o = e.object, let kind = o.content("media_type"), kind == "movie" || kind == "tv",
              let t = BrowseTitle(e, kind: kind, options: options, english: english) else { return nil }
        title = t
        character = o.content("character"); job = o.content("job"); department = o.content("department")
        episodes = o.int("episode_count"); order = o.int("order")
    }

    /// person-utils.ts `isCameoOrGuest`.
    var isCameo: Bool { Tmdb.cameo(character ?? "", tv: isShow, episodes: episodes ?? 0) }

    /// person-utils.ts `notableScore`: how well known the title is, and how much of it was theirs.
    var notable: Double {
        let votes = Double(title.votes), lead = order.map { $0 < 5 } ?? false
        guard isShow else { return votes * (lead ? 1.25 : 1) }
        let eps = Double(episodes ?? 0)
        return eps < 3 ? votes * 0.25 : votes * min(4.5, 1 + log2(eps / 2)) * (lead ? 1.4 : 1)
    }

    /// Fewer votes than this say nothing about how good a title is.
    public static let filmVotes = 200, showVotes = 100
    var voteFloor: Int { isShow ? Self.showVotes : Self.filmVotes }
    var proven: Bool { title.score > 0 && title.votes >= voteFloor }

    /// The score, drawn towards `prior` the fewer the votes are.
    func weighted(_ prior: Double) -> Double {
        let m = Double(voteFloor), v = Double(max(0, title.votes))
        return v / (v + m) * title.score + m / (v + m) * prior
    }
}

public enum FilmographySort: String, CaseIterable, Sendable {
    case popularity, rating, newest

    public var label: String {
        switch self {
        case .popularity: "Popularity"
        case .rating: "Rating"
        case .newest: "Newest"
        }
    }
}

/// The rows of a person's work, in the page's order (filmography-groups.ts).
public enum FilmographyGroup: String, CaseIterable, Sendable {
    case movies, shows, directing, writing, producing, cinematography, editing, productionDesign, costume, otherCrew

    public var title: String {
        switch self {
        case .movies: "Movies"
        case .shows: "TV Shows"
        case .directing: "Directing"
        case .writing: "Writing"
        case .producing: "Producing"
        case .cinematography: "Cinematography"
        case .editing: "Editing"
        case .productionDesign: "Production Design"
        case .costume: "Costume Design"
        case .otherCrew: "Other Work"
        }
    }

    /// The jobs a crew row holds; empty for the acting rows and for what is left over.
    var jobs: Set<String> {
        switch self {
        case .directing: ["Director"]
        case .writing: ["Writer", "Screenplay", "Story", "Teleplay", "Author", "Novel", "Original Story"]
        case .producing: ["Producer", "Executive Producer"]
        case .cinematography: ["Director of Photography", "Cinematography", "Cinematographer"]
        case .editing: ["Editor", "Editing", "Supervising Editor"]
        case .productionDesign: ["Production Design", "Production Designer"]
        case .costume: ["Costume Design", "Costume Designer"]
        case .movies, .shows, .otherCrew: []
        }
    }

    /// The row that is the craft of someone TMDB knows for this department.
    static func craft(_ department: String) -> FilmographyGroup? {
        switch department {
        case "Directing": .directing
        case "Writing": .writing
        case "Production": .producing
        case "Camera": .cinematography
        case "Editing": .editing
        case "Art": .productionDesign
        case "Costume & Make-Up": .costume
        default: nil
        }
    }
}

/// A person's work, sorted and cut as the page's bar asks.
public struct Filmography: Hashable, Sendable {
    public struct Section: Hashable, Sendable, Identifiable {
        public var group: FilmographyGroup
        public var credits: [PersonCredit]
        public var id: FilmographyGroup { group }
    }

    /// The rows that hold something.
    public var sections: [Section]
    /// How many credits there are, and how many of them clear the rating asked for.
    public var total: Int
    public var shown: Int

    public subscript(group: FilmographyGroup) -> [PersonCredit] { sections.first { $0.group == group }?.credits ?? [] }

    private static let otherOver = 4, otherMost = 24
    private static let credited = FilmographyGroup.allCases.reduce(into: Set<String>()) { $0.formUnion($1.jobs) }

    init(cast: [PersonCredit], crew: [PersonCredit], sort: FilmographySort, minRating: Double) {
        var sections: [Section] = [], total = 0, shown = 0
        for group in FilmographyGroup.allCases {
            let all: [PersonCredit]
            switch group {
            case .movies: all = cast.filter { !$0.isShow }
            case .shows: all = cast.filter(\.isShow)
            case .otherCrew:
                let rest = crew.filter { !Self.credited.contains($0.job ?? "") }.distinct(\.id)
                all = rest.count > Self.otherOver ? Array(rest.prefix(Self.otherMost)) : []
            default: all = crew.filter { group.jobs.contains($0.job ?? "") }.distinct(\.id)
            }
            let kept = all.rated(atLeast: minRating).sorted(sort)
            total += all.count
            shown += kept.count
            if !kept.isEmpty { sections.append(Section(group: group, credits: kept)) }
        }
        self.sections = sections; self.total = total; self.shown = shown
    }
}

/// filmography-rank.ts and person-utils.ts.
extension Array where Element == PersonCredit {
    /// Each once, the more popular entry standing in the first one's place.
    func distinct(_ key: (PersonCredit) -> String) -> [PersonCredit] {
        var place: [String: Int] = [:], out: [PersonCredit] = []
        for c in self {
            if let i = place[key(c)] {
                if out[i].title.popularity < c.title.popularity { out[i] = c }
            } else {
                place[key(c)] = out.count
                out.append(c)
            }
        }
        return out
    }

    /// The average score, each title counting by its votes.
    var ratingPrior: Double {
        let rated = filter { $0.title.score > 0 && $0.title.votes > 0 }
        let votes = rated.reduce(0) { $0 + Double($1.title.votes) }
        return votes == 0 ? 0 : rated.reduce(0) { $0 + $1.title.score * Double($1.title.votes) } / votes
    }

    /// The best rated, of those with votes enough to tell.
    func best(_ limit: Int) -> [PersonCredit] {
        let known = filter(\.proven), prior = known.ratingPrior
        return Array(known.map { ($0, $0.weighted(prior)) }.stableSorted { a, b in
            if a.1 != b.1 { return a.1 > b.1 }
            if a.0.title.votes != b.0.title.votes { return a.0.title.votes > b.0.title.votes }
            return a.0.meta.name.compare(b.0.meta.name, locale: .current) == .orderedAscending
        }.map(\.0).prefix(limit))
    }

    func sorted(_ sort: FilmographySort) -> [PersonCredit] {
        switch sort {
        case .popularity: return stableSorted { $0.title.popularity > $1.title.popularity }
        case .newest:
            func year(_ c: PersonCredit) -> Int { c.title.releaseDate?.take(4).toInt ?? 0 }
            return stableSorted { a, b in year(a) != year(b) ? year(a) > year(b) : a.title.popularity > b.title.popularity }
        case .rating:
            let prior = filter(\.proven).ratingPrior
            func score(_ c: PersonCredit) -> Double { c.proven ? c.weighted(prior) : c.title.score }
            return stableSorted { a, b in
                if a.proven != b.proven { return a.proven }
                return score(a) != score(b) ? score(a) > score(b) : a.title.popularity > b.title.popularity
            }
        }
    }

    func rated(atLeast min: Double) -> [PersonCredit] { min <= 0 ? self : filter { $0.proven && $0.title.score >= min } }
}
