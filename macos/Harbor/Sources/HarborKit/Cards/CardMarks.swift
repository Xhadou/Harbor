import Foundation

/// What a poster may carry, as the profile's settings have it (cards-tab.tsx). A row of wide cards
/// has its own set, `tvCardOptions`, laid over the shared one.
public struct CardRules: Equatable, Sendable {
    public enum Award: String, Sendable { case tabs, badge, none }
    public enum TabPlace: String, Sendable { case above, below, top }
    public enum Side: String, Sendable { case left, right }
    public enum Corner: String, Sendable { case topStart, topEnd, bottomStart, bottomEnd }

    public var status = true
    public var award = Award.badge
    public var tab = TabPlace.above
    /// The Top 10 ribbon's side; nil without one.
    public var ribbon: Side?
    public var bookmark: Corner? = .topEnd
    public var watched = true
    public var dub = true
    public var onDisk = true
    public var scores: [CardScore.Source] = [.imdb]
    /// An anime's score is IMDb's rather than MyAnimeList's.
    public var animeByImdb = false
    public var animeScore = true
    /// Where the scores stand on the picture, how many of them, and whether many are drawn smaller.
    public var scoresOnTop = false
    public var most = 3
    public var shrinks = true
    /// Cards without words say more than one score.
    public var bare = false

    public init() {}

    public init(_ settings: JSON.Object?, wide: Bool = false) {
        var s = settings ?? [:]
        if wide, let own = settings?.object("tvCardOptions") { for (k, v) in own { s[k] = v } }
        func on(_ key: String, _ fallback: Bool) -> Bool { s[key]?.bool ?? fallback }
        status = on("showCardBadges", true)
        award = s["cardAwardDisplay"]?.string.flatMap(Award.init) ?? .badge
        tab = s["awardTabPosition"]?.string.flatMap(TabPlace.init) ?? .above
        ribbon = on("top10Ribbon", false) ? s["top10RibbonSide"]?.string.flatMap(Side.init) ?? .right : nil
        bookmark = s["watchlistBadge"]?.string.map { Corner(rawValue: $0) } ?? .topEnd
        watched = on("showWatchedBadge", true)
        dub = on("showDubBadge", true)
        onDisk = on("showLocalLibraryBadge", true)
        scores = CardScore.Source.allCases.filter { $0.field.map { on($0, Self.shown.contains($0)) } ?? false }
        animeByImdb = s["animeCardRating"]?.string == "imdb"
        animeScore = on("showMalBadge", true)
        scoresOnTop = s["badgePlacement"]?.string == "top"
        // A wide card has room for all of them.
        most = wide ? 10 : min(10, max(1, s["cardBadgeLimit"]?.looseInt ?? 3))
        shrinks = on("scaleScoreStack", true)
        bare = settings?["hidePosterTitles"]?.bool ?? false
    }

    private static let shown: Set<String> = ["showImdbBadge", "showRtBadge", "showSimklBadge"]

    /// Whether a score comes from one of the services asked for many titles at once.
    public var wantsMdbList: Bool { !Set(scores).isDisjoint(with: [.audience, .metacritic, .letterboxd, .mdblist, .trakt, .simkl]) }
    public var wantsOmdb: Bool { scores.contains(.rt) }
}

/// Something that is true of a title now (card-badges.ts).
public enum CardStatus: Hashable, Sendable {
    case new, inCinema
    /// Back on screens, and the year it first was.
    case rerun(String?)

    /// A film out for more than nine months that is in cinemas again is a rerun.
    public static func of(type: String, releaseInfo: String?, released: String?, inCinema: Bool, now: Date) -> CardStatus? {
        if type == "movie", inCinema {
            if let day = released.flatMap({ ReleaseDay.date($0) }), now.timeIntervalSince(day) / (86_400 * 30.44) > 9 { return .rerun(releaseInfo) }
            return .inCinema
        }
        return releaseInfo == String(Calendar.current.component(.year, from: now)) ? .new : nil
    }
}

private enum ReleaseDay {
    static func date(_ s: String) -> Date? {
        let p = s.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        var c = DateComponents(year: p[0], month: p[1], day: p[2])
        c.timeZone = .gmt
        return Calendar(identifier: .gregorian).date(from: c)
    }
}

/// The one badge a poster carries of those it could (card-one-badge.ts): what is true now, else
/// what it won, else that a dub exists.
public enum CardBadge: Hashable, Sendable {
    case status(CardStatus), award(CardAward), dub

    public static func one(status: CardStatus?, award: CardAward?, dub: Bool, rules: CardRules) -> CardBadge? {
        if rules.status, let status { return .status(status) }
        if rules.award == .badge, let award { return .award(award) }
        return rules.dub && dub ? .dub : nil
    }
}

/// The prize named on a card (card-award.tsx).
public struct CardAward: Hashable, Sendable, Codable {
    public var type: String
    public var wins: Int
    /// "2 Oscars"; an anime prize by its short name.
    public var label: String

    public init(type: String, wins: Int, label: String) { self.type = type; self.wins = wins; self.label = label }

    private static let nouns = [
        "oscar": "Oscar", "emmy": "Emmy", "golden_globe": "Globe", "bafta": "BAFTA", "bafta_tv": "BAFTA", "sag": "SAG", "critics_choice": "Critics", "cannes": "Cannes",
        "venice": "Venice", "berlin": "Berlin", "annie": "Annie", "spirit": "Spirit", "saturn": "Saturn", "cesar": "Cesar", "goya": "Goya", "blue_dragon": "Blue Dragon",
        "baeksang": "Baeksang", "bifa": "BIFA",
    ]
    private static let anime = ["crunchyroll": "Crunchyroll", "taaf": "TAAF", "jmaf": "JMAF", "r_anime": "r/anime", "animation_kobe": "Kobe"]
    /// wikidata.ts `awardSummary`.
    private static let order = [
        "oscar", "emmy", "bafta", "bafta_tv", "golden_globe", "sag", "cannes", "venice", "berlin", "critics_choice", "spirit", "annie", "saturn", "cesar", "goya", "blue_dragon", "baeksang", "bifa",
    ]

    public static func classic(_ type: String, wins: Int) -> CardAward {
        let noun = nouns[type] ?? "Award"
        return CardAward(type: type, wins: wins, label: wins > 1 ? "\(wins) \(noun.hasSuffix("s") ? noun : noun + "s")" : noun)
    }

    /// The most renowned prize it won. `entries` is by prize.
    public static func best(_ entries: [String: [TitleAward.Entry]]) -> CardAward? {
        for t in order { if let n = entries[t]?.count(where: \.won), n > 0 { return classic(t, wins: n) } }
        return nil
    }

    public static func best(anime won: [TitleAward]) -> CardAward? {
        guard let first = won.first(where: { $0.wins > 0 }) else { return nil }
        let n = first.wins
        return CardAward(type: first.id, wins: n, label: first.id == "crunchyroll" ? "\(n) \(n == 1 ? "Award" : "Awards")" : anime[first.id] ?? first.prize.shorthand)
    }
}

/// A score said under a poster (card-badge-caption.ts).
public struct CardScore: Hashable, Sendable, Codable {
    /// In the order the first of them is taken (use-card-score-state.ts).
    public enum Source: String, Sendable, Codable, CaseIterable {
        case mal, imdb, tmdb, simkl, rt, audience, metacritic, letterboxd, mdblist, trakt
        var field: String? {
            switch self {
            case .mal: nil
            case .imdb: "showImdbBadge"
            case .tmdb: "showTmdbBadge"
            case .simkl: "showSimklBadge"
            case .rt: "showRtBadge"
            case .audience: "showPopcornBadge"
            case .metacritic: "showMetacriticBadge"
            case .letterboxd: "showLetterboxdBadge"
            case .mdblist: "showMdblistBadge"
            case .trakt: "showTraktBadge"
            }
        }
    }
    public var source: Source
    public var value: Double

    public init(_ source: Source, _ value: Double) { self.source = source; self.value = value }

    public var caption: String {
        let whole = String(Int(value.rounded()))
        return switch source {
        case .mal: "MAL \(one(value))"
        case .imdb: "IMDb \(one(value))"
        case .tmdb: "TMDB \(one(value))"
        case .simkl: "Simkl \(whole)"
        case .rt: "Rotten Tomatoes \(whole)%"
        case .audience: "Audience \(whole)%"
        case .metacritic: "Metacritic \(whole)"
        // Kept out of ten; shown out of five, as Letterboxd does.
        case .letterboxd: "Letterboxd \(one(value / 2))"
        case .mdblist: "MDBList \(whole)"
        case .trakt: "Trakt \(whole)%"
        }
    }

    /// The number alone, beside the service's mark.
    public var number: String {
        switch source {
        case .mal, .imdb, .tmdb: one(value)
        case .letterboxd: one(value / 2)
        case .rt, .audience, .trakt: "\(Int(value.rounded()))%"
        case .simkl, .metacritic, .mdblist: "\(Int(value.rounded()))"
        }
    }

    private func one(_ v: Double) -> String { String(format: "%.1f", v) }

    /// As many of those shown as the card may carry, the first of them first.
    public static func several(_ found: [CardScore], rules: CardRules, anime: Bool) -> [CardScore] {
        if anime { return first(found, rules: rules, anime: true).map { [$0] } ?? [] }
        return Array(rules.scores.compactMap { s in found.first { $0.source == s } }.prefix(rules.most))
    }

    /// How much smaller a row of `n` scores is drawn (card-score-stack.tsx).
    public static func shrink(_ n: Int) -> Double { n <= 3 ? 1 : n == 4 ? 0.88 : n == 5 ? 0.78 : 0.7 }

    /// The first there is of those shown.
    public static func first(_ found: [CardScore], rules: CardRules, anime: Bool) -> CardScore? {
        if anime {
            guard rules.animeScore else { return nil }
            return (rules.animeByImdb ? found.first { $0.source == .imdb } : nil) ?? found.first { $0.source == .mal }
        }
        return rules.scores.lazy.compactMap { s in found.first { $0.source == s } }.first
    }
}

/// MDBList's scores of many titles in one request (mdblist-batch.ts).
public enum MdbListScores {
    public static let batch = 100

    public static func ask(_ http: HTTPClient, ids: [String], movie: Bool, key: String) async -> [String: [CardScore]]? {
        let body = JSON.object(["ids": .array(ids.map { .string($0) })])
        guard let r = try? await http.send(HTTPRequest("POST", "https://api.mdblist.com/imdb/\(movie ? "movie" : "show")/?apikey=\(formEncoded([("k", key)]).dropFirst(2))",
                                                       headers: ["Content-Type": "application/json"], body: body.data)), r.ok else { return nil }
        return read(r.json)
    }

    static func read(_ answer: JSON?) -> [String: [CardScore]] {
        var out: [String: [CardScore]] = [:]
        for o in (answer?.array ?? []).compactMap(\.object) {
            let ids = o.object("ids")
            guard let id = [ids?.content("imdb"), ids?.content("imdbid"), o.content("imdbid"), o.content("imdb_id")].compactMap({ $0 }).first(where: { $0.hasPrefix("tt") }) else { continue }
            let rows = (o["ratings"]?.array ?? []).compactMap(\.object)
            func rating(_ names: String...) -> Double? {
                names.lazy.compactMap { n in rows.first { $0["source"]?.string == n }?["value"]?.double.flatMap { $0 > 0 ? $0 : nil } }.first
            }
            var found: [CardScore] = []
            if let v = rating("simkl") { found.append(.init(.simkl, v > 10 ? v / 10 : v)) }
            if let v = rating("tomatoesaudience", "audience", "popcorn") { found.append(.init(.audience, v)) }
            if let v = rating("metacritic") { found.append(.init(.metacritic, v)) }
            if let v = rating("letterboxd") { found.append(.init(.letterboxd, v)) }
            if let v = rating("trakt") { found.append(.init(.trakt, v)) }
            if let v = ["score_average", "scoreaverage", "score"].lazy.compactMap({ o[$0]?.double.flatMap { $0 > 0 ? $0 : nil } }).first { found.append(.init(.mdblist, v)) }
            out[id] = found
        }
        return out
    }
}

/// The anime with a dub that is out or coming (anime-dub-sub.ts), by MyAnimeList's and AniList's numbers.
public struct DubList: Sendable {
    public static let address = "https://raw.githubusercontent.com/RockinChaos/AniSchedule/master/raw/v2/dub-schedule.json"
    public var mal: Set<Int> = [], aniList: Set<Int> = []

    public init(_ answer: JSON?) {
        for o in (answer?.array ?? []).compactMap(\.object) {
            if let m = o["idMal"]?.looseInt { mal.insert(m) }
            if let a = o["id"]?.looseInt { aniList.insert(a) }
        }
    }

    public func has(mal m: Int?, aniList a: Int?) -> Bool { m.map(mal.contains) == true || a.map(aniList.contains) == true }
}

/// How large and how round the profile wants its posters (poster-card-section.tsx).
public struct PosterShape: Equatable, Sendable {
    public var scale = 1.0
    public var radius = 12.0
    public init() {}
    public init(_ settings: JSON.Object?) {
        scale = min(max(settings?["posterScale"]?.looseDouble ?? 1, 0.8), 1.5)
        radius = min(max(settings?["posterRadius"]?.looseDouble ?? 12, 0), 40)
    }
    public static let sizes: [(value: Double, name: String)] = [(0.8, "Compact"), (0.9, "Dense"), (1, "Standard"), (1.15, "Balanced"), (1.3, "Comfort"), (1.5, "Large")]
}
