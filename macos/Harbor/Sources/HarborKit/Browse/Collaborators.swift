import Foundation

/// Someone a person has worked with more than once (collaborator-rank.ts).
public struct Collaborator: Hashable, Sendable, Identifiable {
    public enum Role: String, Sendable { case director = "Director", writer = "Writer" }

    public var id: Int
    public var name: String
    public var photo: String?
    /// How many of the titles looked at they share.
    public var titles: Int
    /// Nil for a fellow actor.
    public var role: Role?
    var popularity: Double
}

/// A title's people, as far as this asks (tmdb-title-credits.ts).
struct TitlePeople: Sendable {
    struct Member: Sendable {
        var id: Int
        var name: String
        var photo: String?
        var popularity = 0.0
        var order: Int?
        var job: String?
    }

    /// "movie:603"
    var key: String
    var cast: [Member]
    var crew: [Member]

    init(key: String, cast: [Member], crew: [Member] = []) { self.key = key; self.cast = cast; self.crew = crew }

    /// `english` holds the names of those whose own TMDB writes in another script.
    init(key: String, _ o: JSON.Object, english: [Int: String] = [:]) {
        func member(_ e: JSON) -> Member? {
            guard let m = e.object, let id = m.int("id"), let name = m.content("name") else { return nil }
            return Member(
                id: id, name: Self.isForeign(m) ? english[id] ?? name : name, photo: m.content("profile_path").map { tmdbImage($0, "w185") },
                popularity: m.double("popularity") ?? 0, order: m.int("order"), job: m.content("job"))
        }
        self.key = key
        cast = Array((o.array("cast") ?? []).compactMap(member).stableSorted { $0.order ?? .max < $1.order ?? .max }.prefix(24))
        crew = Array((o.array("crew") ?? []).filter { ["Directing", "Writing"].contains($0["department"].content) }.compactMap(member).prefix(12))
    }

    /// TMDB gives a name as its owner writes it where it has no translation. One in Latin letters
    /// reads the same in English, so only another script is worth asking again for.
    static func isForeign(_ o: JSON.Object) -> Bool {
        guard let name = o.content("name"), let original = o.content("original_name") else { return false }
        return name.sameUnits(original) && name.unicodeScalars.contains { $0.properties.isAlphabetic && $0.value > 0x24F }
    }
}

extension Collaborator {
    static let billed = 15, atLeast = 2, fewest = 3, most = 18
    private static let crewCounted = 10

    private struct Tally {
        var member: TitlePeople.Member
        var titles = Set<String>()
        var acted = false
        var directed = 0, wrote = 0

        var role: Role? { acted || directed + wrote == 0 ? nil : directed >= wrote ? .director : .writer }
    }

    /// Those who share two titles or more, the most first; at the same count cast before crew,
    /// and then the better known.
    static func ranked(_ titles: [TitlePeople], with person: Int) -> [Collaborator] {
        var tallies: [Int: Tally] = [:], order: [Int] = [], counted = Set<String>()
        func count(_ m: TitlePeople.Member, _ change: (inout Tally) -> Void) {
            if tallies[m.id] == nil { order.append(m.id) }
            var t = tallies[m.id] ?? Tally(member: m)
            t.member.photo = t.member.photo ?? m.photo
            t.member.popularity = max(t.member.popularity, m.popularity)
            change(&t)
            tallies[m.id] = t
        }
        for title in titles where counted.insert(title.key).inserted {
            var seen = Set<Int>()
            for m in title.cast.stableSorted(by: { $0.order ?? .max < $1.order ?? .max }).filter({ $0.id != person && seen.insert($0.id).inserted }).prefix(billed) {
                count(m) { $0.titles.insert(title.key); $0.acted = true }
            }
            let crew = title.crew.filter { $0.id != person && ["Director", "Writer", "Screenplay", "Story", "Teleplay"].contains($0.job) }
            for m in crew.prefix(crewCounted) {
                count(m) { $0.titles.insert(title.key); if m.job == "Director" { $0.directed += 1 } else { $0.wrote += 1 } }
            }
        }
        let all = order.compactMap { tallies[$0] }.filter { $0.titles.count >= atLeast }.map {
            Collaborator(id: $0.member.id, name: $0.member.name, photo: $0.member.photo, titles: $0.titles.count, role: $0.role, popularity: $0.member.popularity)
        }
        return Array(all.stableSorted { a, b in
            if a.titles != b.titles { return a.titles > b.titles }
            if (a.role == nil) != (b.role == nil) { return a.role == nil }
            if a.popularity != b.popularity { return a.popularity > b.popularity }
            return a.name.compare(b.name, locale: .current) == .orderedAscending
        }.prefix(most))
    }
}
