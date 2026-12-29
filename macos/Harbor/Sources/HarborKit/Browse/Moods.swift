/// Movies' rows for the hour and the season (feed/moods.ts): "Tonight · Neo-Noir".
struct Mood: Hashable, Sendable {
    let id: String
    let title: String
    let params: [String: String]

    private init(_ id: String, _ title: String, genres: [Int] = [], score: String, votes: Int, by: String, _ more: [String: String] = [:]) {
        self.id = id; self.title = title
        var p = ["vote_average.gte": score, "vote_count.gte": String(votes), "sort_by": by]
        if !genres.isEmpty { p["with_genres"] = genres.map(String.init).joined(separator: ",") }
        params = p.merging(more) { $1 }
    }

    private init(_ m: Mood, titled: String) { id = "mood-" + m.id; title = titled; params = m.params }

    private static let popular = "popularity.desc", rated = "vote_average.desc"

    private static let pool = [
        Mood("comfort", "Comfort Watch", genres: [10751, 35, 16], score: "7.2", votes: 1200, by: popular),
        Mood("mind-benders", "Mind Benders", genres: [878, 9648, 53], score: "7.4", votes: 1500, by: rated),
        Mood("after-dark", "After Dark", genres: [27], score: "6.6", votes: 400, by: popular),
        Mood("date-night", "Date Night", genres: [10749, 35], score: "7.0", votes: 700, by: rated),
        Mood("adrenaline", "Adrenaline Rush", genres: [28, 53], score: "6.9", votes: 1200, by: popular),
        Mood("tearjerker", "Bring the Tissues", genres: [18, 10749], score: "7.6", votes: 1200, by: rated),
        Mood("feel-good", "Feel-Good Hits", genres: [35, 10751], score: "7.0", votes: 1000, by: popular),
        Mood("laugh", "Laugh Out Loud", genres: [35], score: "6.8", votes: 1200, by: popular),
        Mood("heist", "Heists & Cons", genres: [80, 53], score: "7.0", votes: 800, by: rated),
        Mood("space", "Into the Stars", genres: [878], score: "7.0", votes: 1500, by: rated),
        Mood("fantasy", "Sword & Sorcery", genres: [14, 12], score: "7.0", votes: 1200, by: popular),
        Mood("true-crime", "True Crime Files", genres: [80, 99], score: "7.2", votes: 150, by: rated),
        Mood("slow-burn", "Slow-Burn Dramas", genres: [18], score: "7.7", votes: 1500, by: rated),
        Mood("neo-noir", "Neo-Noir", genres: [80, 9648], score: "7.3", votes: 700, by: rated),
        Mood("coming-of-age", "Coming of Age", genres: [18, 35], score: "7.3", votes: 600, by: rated),
        Mood("epic-adventure", "Epic Adventures", genres: [12, 28], score: "7.2", votes: 1500, by: popular),
        Mood("war-stories", "War Stories", genres: [10752, 18], score: "7.4", votes: 800, by: rated),
        Mood("westerns", "Saddle Up", genres: [37], score: "7.0", votes: 300, by: rated),
        Mood("animation-night", "Animation Night", genres: [16], score: "7.4", votes: 800, by: rated),
        Mood("musicals", "Turn It Up", genres: [10402], score: "7.0", votes: 200, by: rated),
        Mood("history-buff", "History Buff", genres: [36, 18], score: "7.4", votes: 600, by: rated),
        Mood("mystery-box", "Whodunit", genres: [9648, 53], score: "7.2", votes: 800, by: rated),
        Mood("visually-stunning", "Eye Candy", genres: [12, 14, 878], score: "7.3", votes: 2000, by: popular),
        Mood("cult-classics", "Cult Classics", score: "7.5", votes: 600, by: "vote_count.desc", ["primary_release_date.lte": "2005-12-31"]),
    ]

    private static let sessions: [(label: String, first: [String])] = [
        ("This Morning", ["feel-good", "comfort", "laugh", "animation-night", "coming-of-age"]),
        ("This Afternoon", ["epic-adventure", "fantasy", "space", "westerns", "history-buff"]),
        ("Tonight", ["date-night", "neo-noir", "heist", "slow-burn", "mystery-box", "visually-stunning"]),
        ("Late Night", ["after-dark", "mind-benders", "true-crime", "adrenaline", "war-stories"]),
    ]

    /// The season's own row, and the mood it stands in for. Months count from 1.
    private static func seasonal(year: Int, month m: Int, day d: Int) -> (Mood, instead: String)? {
        if (m == 12 && d >= 27) || (m == 1 && d <= 4) {
            return (Mood("new-year", "New Year, New Stories", genres: [35, 12], score: "7.0", votes: 1500, by: popular), "feel-good")
        }
        if m == 2 && d <= 15 { return (Mood("valentine", "Be My Valentine", genres: [10749], score: "7.0", votes: 800, by: rated), "date-night") }
        if m == 10 { return (Mood("spooky", "Spooky Season", genres: [27], score: "6.4", votes: 300, by: popular), "after-dark") }
        if m == 12 { return (Mood("holiday", "Holiday Warmth", genres: [10751, 35], score: "6.8", votes: 600, by: popular), "comfort") }
        if (6...8).contains(m) { return (Mood("summer", "Summer Blockbusters", genres: [28, 12, 878], score: "6.8", votes: 3000, by: popular), "epic-adventure") }
        if m == 1 || (m == 2 && d >= 16) || (m == 3 && d <= 20) {
            return (Mood("awards", "Awards Contenders", score: "7.3", votes: 800, by: rated, ["primary_release_date.gte": "\(year - 2)-01-01"]), "slow-burn")
        }
        if m == 9 || m == 11 { return (Mood("autumn", "Cozy Autumn Nights", genres: [18, 9648], score: "7.4", votes: 800, by: rated), "slow-burn") }
        return (Mood("spring", "Spring Awakening", genres: [35, 12, 10751], score: "7.0", votes: 800, by: popular), "feel-good")
    }

    private static func turned<T>(_ list: [T], by n: Int) -> [T] {
        let k = n % list.count
        return Array(list[k...] + list[..<k])
    }

    static func rows(_ clock: BrowseClock, count: Int = 6) -> [Mood] {
        let w = clock.wall()
        let session = w.hour < 11 ? 0 : w.hour < 17 ? 1 : w.hour < 22 ? 2 : 3
        let seed = clock.dailySeed
        var out: [Mood] = []
        var used = Set<String>()
        if let (season, instead) = seasonal(year: w.year, month: w.month, day: w.day) {
            out.append(Mood(season, titled: season.title))
            used = [season.id, instead]
        }
        for id in turned(sessions[session].first, by: seed) + turned(pool.map(\.id), by: seed + session * 31) where out.count < count {
            if used.insert(id).inserted, let m = pool.first(where: { $0.id == id }) { out.append(Mood(m, titled: "\(sessions[session].label) · \(m.title)")) }
        }
        return out
    }
}
