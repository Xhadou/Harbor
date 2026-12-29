import Foundation

/// The tables of the released app (scripts/native-sports.mjs): leagues, TV networks, racing venues,
/// services and esports titles. Read once, when Sports is first opened.
public struct SportsData: Decodable, Sendable {
    public struct Network: Decodable, Sendable {
        var id: String, label: String
        var re: [String]
        var leagues: [String], groups: [String]
        var region: String?
    }
    struct Channels: Decodable, Sendable {
        var leagueNames: [String: String], pathRegion: [String: String], bloc: [String: String]
        var neutralPrefix: Set<String>, commonTeamWords: Set<String>, teamStop: Set<String>
        var patterns: [String: [String]]
    }
    public struct WatchProvider: Decodable, Hashable, Sendable, Identifiable {
        public var id: String, name: String, url: String
        public var logo: String?
        var matches: [String]
    }
    public struct Venue: Decodable, Hashable, Sendable, Identifiable {
        public var id: String, name: String, sourceName: String
        public var map: String?, outline: String?, logo: String?, photo: String?
        public var sourceUrl: String
        public var website: String?, tickets: String?, length: String?
        public var turns: Int?
        public var location: String?
        public var layout: String
        public var season: Int?
        var aliases: [String], leagues: [String]
    }
    /// The outline of a circuit as an SVG path in a 600 by 330 box, and its length in metres.
    public struct Circuit: Decodable, Hashable, Sendable { public var length: Int, path: String }
    public struct EsportsTitle: Decodable, Hashable, Sendable, Identifiable {
        public struct Broadcast: Decodable, Hashable, Sendable { public var title: String, url: String, platform: String }
        public var id: String, name: String, shortName: String, genre: String
        public var logo: String?, art: String?, accent: String?, officialUrl: String?
        public var broadcasts: [Broadcast]?
    }

    public struct EsportsMap: Decodable, Hashable, Sendable, Identifiable {
        /// One floor of a map with several.
        public struct Layer: Decodable, Hashable, Sendable { public var name: String, image: String, fallbackImage: String? }
        public var id: String, name: String, image: String, source: String
        public var fallbackImage: String?
        public var layers: [Layer]?
    }

    public var leagues: [SportsLeague] = []
    var espn = 0
    public var groups: [SportsGroup] = []
    public var defaults: [String] = []
    public var hotLeagues: [String] = []
    var sportsDb: [SportsLeague] = []
    var apiSports: [SportsLeague] = []
    var soccerNames: [String: String] = [:]
    var clubNames: [String: [String]] = [:]
    var networks: [Network] = []
    var channels = Channels(leagueNames: [:], pathRegion: [:], bloc: [:], neutralPrefix: [], commonTeamWords: [], teamStop: [], patterns: [:])
    public var watchProviders: [WatchProvider] = []
    var racingVenues: [Venue] = []
    var circuits: [String: Circuit] = [:]
    public var esports: [EsportsTitle] = []
    /// The maps a title is played on, from its publisher or its records.
    public var esportsMaps: [String: [EsportsMap]] = [:]

    init() {}

    private static let held = Locked<SportsData?>(nil)
    public static var current: SportsData {
        held.withLock { kept in
            if let kept { return kept }
            let read = BundledFiles.app.decode(SportsData.self, "sports.json") ?? SportsData()
            kept = read
            return read
        }
    }
    /// For what runs outside the app's bundle.
    static func use(_ files: BundledFiles) {
        held.withLock { kept in if kept?.leagues.isEmpty != false { kept = files.decode(SportsData.self, "sports.json") } }
    }

    public func league(_ key: String) -> SportsLeague? { leagues.first { $0.key == key } }
    /// Also those only TheSportsDB has (`leagueOf`).
    public func anyLeague(_ key: String) -> SportsLeague? { league(key) ?? sportsDb.first { $0.key == key } }
    /// `hubLeague`: tags repeat, and the first league to use one has it.
    public func league(tag: String) -> SportsLeague? { leagues.first { $0.tag == tag } }
    public func group(_ key: String) -> SportsGroup? { groups.first { $0.key == key } }
    /// LoL's own schedule names no league the tables know.
    public func group(ofTag tag: String) -> String { league(tag: tag)?.group ?? (Esports.Title(league: tag) == nil ? "" : "esports") }
    var espnLeagues: ArraySlice<SportsLeague> { leagues.prefix(espn) }
}
