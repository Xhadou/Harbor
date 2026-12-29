import Foundation
import HarborKit

/// The names HarborKit gives rows and lists, in the person's language. They come as English text,
/// so every one that has a translation is named here for `scripts/native-strings.mjs` to find.
enum RowNames {
    static func shown(_ name: String) -> String {
        let whole = tr2(name)
        if whole != name || Words.current.language == "en" { return whole }
        for (head, tail, key) in patterns where name.hasPrefix(head) && name.hasSuffix(tail) && name.count > head.count + tail.count {
            let inner = String(name.dropFirst(head.count).dropLast(tail.count))
            let word = GenreNames.shown(inner)
            return Words.current.text(key, ["name": word, "genre": word, "decade": word, "service": word])
        }
        let two = name.components(separatedBy: " + ")
        if two.count == 2 { return tr("{genreA} + {genreB}", ["genreA": GenreNames.shown(two[0]), "genreB": GenreNames.shown(two[1])]) }
        if name.hasSuffix(" Films"), let code = Genres.country(of: String(name.dropLast(6))), let land = Locale(identifier: Words.current.language).localizedString(forRegionCode: code) {
            return tr("{country} Films", ["country": land])
        }
        return name
    }

    /// "Clint Eastwood's Westerns", of a genre's page.
    static func person(_ r: BrowseRow) -> String? {
        guard r.key.hasPrefix(GenrePerson.row) else { return nil }
        let name = String(r.key.dropFirst(GenrePerson.row.count))
        return tr("{name}'s {sub}", ["name": name, "sub": tr2(String(r.title.dropFirst(name.count + 3)))])
    }

    /// The longest first: "Top Rated Comedy Series" is not "Top" something.
    private static let patterns: [(String, String, String)] = [
        ("Top Rated ", " Series", trKey("Top Rated {genre} Series")), ("Top Rated ", " Movies", trKey("Top Rated Movies: {name}")), ("Top Rated ", "", trKey("Top Rated {genre}")),
        ("Popular ", " Movies", trKey("Popular Movies: {name}")), ("Popular ", " Series", trKey("Popular Series: {name}")),
        ("New in ", "", trKey("New in {genre}")), ("New ", " Series", trKey("New {genre} Series")), ("New ", " Movies", trKey("New Movies: {name}")),
        ("Hidden Gems from the ", "", trKey("Hidden Gems from the {decade}")), ("Hidden ", " Gems", trKey("Hidden Gems: {name}")), ("Best of the ", "", trKey("Best of the {decade}")),
        ("More from ", "", trKey("More from {name}")), ("Starring ", "", trKey("Starring {name}")), ("Quietly great, ", "", trKey("Quietly great, {decade}")),
        ("A Short Tonight: ", " Under 90", trKey("A Short Tonight: {genre} Under 90")), ("On ", ", picked for you", trKey("On {service}, picked for you")),
        ("Trending in ", "", trKey("Trending in {name}")), ("Top ", "", trKey("Top {name}")),
    ]

    private static func tr2(_ s: String) -> String { Words.current.text(s) }

    static let keys = [
        trKey("Trending This Week"), trKey("In Theaters Now"), trKey("Critics' Picks"), trKey("All-Time Greats"), trKey("Hidden Gems"), trKey("Quick Watches Under 90"),
        trKey("Coming to Theaters"), trKey("Defining the 2010s"), trKey("Essential 90s"), trKey("80s Classics"), trKey("70s Auteurs"), trKey("Japanese Cinema"), trKey("Korean Cinema"),
        trKey("French Cinema"), trKey("Documentary Spotlight"), trKey("In Black and White"), trKey("On Tonight"), trKey("Premiered This Month"), trKey("From HBO"),
        trKey("Netflix Originals"), trKey("Disney+ Originals"), trKey("Limited Series & Miniseries"), trKey("Prestige Drama"), trKey("Comedy Series"),
        trKey("Crime & Mystery"), trKey("Documentary Series"), trKey("All-Time Great Series"), trKey("Iconic Long-Runners"), trKey("K-Drama"), trKey("British Television"),
        trKey("Top 10 Movies Today"), trKey("Top 10 Series Today"), trKey("Top Movies"), trKey("Top Series"), trKey("Award Winning"), trKey("Top Rated"),
        trKey("Highly Rated, Quietly Loved"), trKey("Cult Classics"), trKey("Animated, For Grown-Ups"), trKey("Trending on AniList"), trKey("Top 100 on AniList"),
        trKey("Airing Now"), trKey("Top Airing on MAL"), trKey("Upcoming Season"), trKey("Top Series on MAL"), trKey("Top Movies on MAL"), trKey("Most Popular on MAL"),
        trKey("Top Rated on MAL"), trKey("Hidden Gems on MAL"), trKey("2020s Hits"), trKey("2010s Classics"), trKey("2000s Era"), trKey("Foundation Years (90s)"),
        trKey("Horror & Supernatural"), trKey("Slice of Life"), trKey("Mecha"), trKey("Psychological"), trKey("What people are watching"), trKey("Critically acclaimed TV"),
        trKey("Fresh on TV"), trKey("Best Picture winners"), trKey("Critically acclaimed, all time"), trKey("High score, low fanfare"), trKey("Beloved, slightly forgotten"),
        trKey("Beyond the kids' shelf"), trKey("Top rated abroad"), trKey("From the region"), trKey("Animated Movies"), trKey("Family Movies"),
        trKey("More from a Favorite Director"), trKey("Starring a Favorite"), trKey("A name you keep watching"), trKey("An actor you keep watching"),
        trKey("More stories like these"), trKey("Themes you keep returning to"), trKey("Recently Released"), trKey("Last 90 days"),
        trKey("Documentaries Worth Your Night"), trKey("Highly rated, real life"),
        trKey("Spotlight"), trKey("Hidden gems"), trKey("Most popular"), trKey("Highest rated"), trKey("Recent releases"), trKey("Currently airing"),
    ]
}

enum GenreNames {
    static func shown(_ name: String) -> String { Words.current.text(name) }
    static let keys = [
        trKey("Action"), trKey("Adventure"), trKey("Animation"), trKey("Comedy"), trKey("Crime"), trKey("Documentary"), trKey("Drama"), trKey("Family"), trKey("Fantasy"),
        trKey("History"), trKey("Horror"), trKey("Music"), trKey("Mystery"), trKey("Romance"), trKey("Sci-Fi"), trKey("Thriller"), trKey("War"), trKey("Western"),
        trKey("Action & Adventure"), trKey("Sci-Fi & Fantasy"),
    ]
}
