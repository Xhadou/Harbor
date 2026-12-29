import Foundation

/// When a title comes out, or came out (movie-release-dates.ts, helpers.ts `isTitleUpcoming`).
public struct ReleaseDates: Hashable, Sendable {
    public struct Release: Hashable, Sendable {
        public enum Kind: String, Hashable, Sendable { case cinema, digital }
        public var kind: Kind
        /// "2026-12-24"
        public var date: String
        /// "US"
        public var country: String
    }

    /// A film's release or a show's first episode.
    public var date: String?
    var status: String?
    /// A film's first day in the cinema and at home, in the viewer's country or else anywhere.
    public var releases: [Release] = []

    init(_ raw: JSON.Object, kind: String, region: String) {
        date = raw.content(kind == "movie" ? "release_date" : "first_air_date")
        status = raw.content("status")
        guard kind == "movie" else { return }
        let all = (raw["release_dates"]?["results"]?.array ?? []).flatMap { c -> [(type: Int, date: String, country: String)] in
            guard let country = c["iso_3166_1"]?.content else { return [] }
            return (c["release_dates"]?.array ?? []).compactMap { r in
                guard let type = r["type"]?.looseInt, let at = r["release_date"]?.content?.take(10), Self.day(at) != nil else { return nil }
                return (type, at, country)
            }
        }
        for (kind, types) in [(Release.Kind.cinema, [2, 3]), (.digital, [4])] {
            let of = all.filter { types.contains($0.type) }, here = of.filter { $0.country == region.uppercased() }
            if let first = (here.isEmpty ? of : here).min(by: { ($0.date, $0.country) < ($1.date, $1.country) }) {
                releases.append(Release(kind: kind, date: first.date, country: first.country))
            }
        }
    }

    private static let calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = .gmt; return c }()

    /// Midnight UTC of that day, for counting: UTC has no summer time.
    private static func day(_ s: String) -> Date? {
        let p = s.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard p.count == 3, let d = calendar.date(from: DateComponents(year: p[0], month: p[1], day: p[2])) else { return nil }
        let back = calendar.dateComponents([.year, .month, .day], from: d)
        return back.year == p[0] && back.month == p[1] && back.day == p[2] ? d : nil
    }

    /// Days from `today` ("2026-12-23") to `date`: 1 is tomorrow.
    public static func days(to date: String?, today: String) -> Int? {
        guard let date, let a = day(today), let b = day(date) else { return nil }
        return calendar.dateComponents([.day], from: a, to: b).day
    }

    public func isUpcoming(today: String) -> Bool {
        if let n = Self.days(to: date, today: today) { return n > 0 }
        let s = (status ?? "").lowercased()
        return ["upcoming", "unreleased", "tba"].contains(where: s.contains) || s == "planned" || s == "rumored"
    }

    /// Without TMDB only the year is known.
    public static func isUpcoming(year: String?, today: String) -> Bool {
        guard let year = year.flatMap({ Int($0.prefix(4)) }), let now = Int(today.prefix(4)) else { return false }
        return year > now
    }

    /// Both days while one of them is still to come.
    public func ahead(today: String) -> [Release] {
        releases.contains { (Self.days(to: $0.date, today: today) ?? 0) > 0 } ? releases : []
    }
}

/// A list that has the title, said beside its year: "Spine 12", "Film Registry 1989", "Golden Shell 2004".
public struct Accolade: Hashable, Sendable, Identifiable {
    public var list: String
    /// In English: "Spine {n}", which holds the number, or words that stand before it.
    public var badge: String
    public var number: Int
    public var id: String { list }
}

extension BundledLists {
    /// accolade-badges.tsx: its spine, the year it entered the registry, and its last three prizes.
    public func accolades(imdb: String) -> [Accolade] {
        guard imdb.hasPrefix("tt") else { return [] }
        let all = lists()
        var out: [Accolade] = []
        if let l = all.first(where: { $0.ordering == .spine }), let n = l.spine(imdb) { out.append(Accolade(list: l.id, badge: "Spine {n}", number: n)) }
        if let l = all.first(where: \.isRegistry), let y = registry().years[imdb] { out.append(Accolade(list: l.id, badge: "Film Registry", number: y)) }
        // A list whose file holds the rest of its titles isn't searched, as in the released app.
        let prizes = all.filter { $0.head.count >= $0.count }.flatMap { l -> [Accolade] in
            guard let badge = l.badge else { return [] }
            return l.head.compactMap { i in i.imdb == imdb ? i.awardYear.map { Accolade(list: l.id, badge: badge, number: $0) } : nil }
        }
        return out + prizes.stableSorted { $0.number > $1.number }.prefix(3)
    }
}
