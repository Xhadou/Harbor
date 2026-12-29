/// TMDB's genres by the names the Mac shows (feed/tags.ts), in its order.
public enum Genres {
    public static let movie: [(name: String, id: Int)] = [
        ("Action", 28), ("Adventure", 12), ("Animation", 16), ("Comedy", 35), ("Crime", 80), ("Documentary", 99), ("Drama", 18),
        ("Family", 10751), ("Fantasy", 14), ("History", 36), ("Horror", 27), ("Music", 10402), ("Mystery", 9648), ("Romance", 10749),
        ("Sci-Fi", 878), ("Thriller", 53), ("War", 10752), ("Western", 37),
    ]
    public static let tv: [(name: String, id: Int)] = [
        ("Action & Adventure", 10759), ("Animation", 16), ("Comedy", 35), ("Crime", 80), ("Documentary", 99), ("Drama", 18),
        ("Mystery", 9648), ("Sci-Fi & Fantasy", 10765), ("War", 10768),
    ]

    /// A film's genre as TMDB files the shows of that kind; the genres it has none for are absent.
    static let movieToTv: [Int: Int] = [
        28: 10759, 12: 10759, 878: 10765, 14: 10765, 10752: 10768, 16: 16, 35: 35, 80: 80, 99: 99, 18: 18, 10751: 10751, 9648: 9648, 37: 37,
    ]

    private static let movieNames = Dictionary(uniqueKeysWithValues: movie.map { ($0.id, $0.name) })
    private static let tvNames = Dictionary(uniqueKeysWithValues: tv.map { ($0.id, $0.name) })

    static func names(_ ids: [Int], _ kind: String) -> [String] { ids.compactMap { kind == "movie" ? movieNames[$0] : tvNames[$0] } }
    /// The film genre of that name; "Science Fiction" is TMDB's own word for one.
    public static func movieId(_ name: String) -> Int? { movie.first { $0.name == name }?.id ?? (name == "Science Fiction" ? 878 : nil) }
    public static func tvId(_ name: String) -> Int? { tv.first { $0.name == name }?.id ?? movieId(name).flatMap { movieToTv[$0] } }

    /// The same genre as films or shows call it, else Drama (genre-filter-model.tsx `remapGenre`).
    public static func name(_ name: String, as kind: String) -> String {
        let there = kind == "movie" ? movieNames : tvNames
        let id = kind == "movie" ? movieId(name) ?? tvId(name).map { [10759: 28, 10765: 878, 10768: 10752][$0] ?? $0 } : tvId(name)
        return id.flatMap { there[$0] } ?? "Drama"
    }

    struct Decade: Sendable { let label: String, from: String, to: String }
    static let decades = [
        Decade(label: "70s", from: "1970-01-01", to: "1979-12-31"), Decade(label: "80s", from: "1980-01-01", to: "1989-12-31"),
        Decade(label: "90s", from: "1990-01-01", to: "1999-12-31"), Decade(label: "2000s", from: "2000-01-01", to: "2009-12-31"),
        Decade(label: "2010s", from: "2010-01-01", to: "2019-12-31"),
    ]

    struct Language: Sendable { let code: String, label: String, adjective: String, country: String? }
    /// "French" is France's.
    public static func country(of adjective: String) -> String? { languages.first { $0.adjective == adjective }?.country }

    static let languages = [
        Language(code: "fr", label: "French Cinema", adjective: "French", country: "FR"),
        Language(code: "ja", label: "Japanese Cinema", adjective: "Japanese", country: "JP"),
        Language(code: "ko", label: "Korean Cinema", adjective: "Korean", country: "KR"),
        Language(code: "es", label: "Spanish-Language", adjective: "Spanish-Language", country: nil),
        Language(code: "it", label: "Italian Cinema", adjective: "Italian", country: "IT"),
        Language(code: "de", label: "German Cinema", adjective: "German", country: "DE"),
        Language(code: "sv", label: "Swedish Cinema", adjective: "Swedish", country: "SE"),
        Language(code: "da", label: "Danish Cinema", adjective: "Danish", country: "DK"),
        Language(code: "zh", label: "Chinese Cinema", adjective: "Chinese", country: "CN"),
        Language(code: "hi", label: "Indian Cinema", adjective: "Indian", country: "IN"),
        Language(code: "pt", label: "Portuguese-Language", adjective: "Portuguese-Language", country: nil),
        Language(code: "ru", label: "Russian Cinema", adjective: "Russian", country: "RU"),
    ]
}
