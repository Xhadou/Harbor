import Foundation
import HarborKit

/// A title as a card knows it: enough to draw the card and open the page before its details arrive.
public struct TitleRef: Hashable, Sendable, Codable, Identifiable {
    public var id: String
    public var type: String
    public var name: String
    public var poster: String?
    public var background: String?
    public var logo: String?
    public var description: String?
    public var releaseInfo: String?
    public var imdbRating: String?
    public var genres: [String] = []
    /// "148 min", where that was said.
    public var runtime: String?
    /// The day it came out, or will, where that was said.
    public var released: String?
    /// The addon whose own list it is from (`Addon.origin`).
    var origin: String?
    /// An addon's own collection, with the titles its addon told of already (`Meta.members`).
    var members: [TitleRef]?

    public init(id: String, type: String, name: String, poster: String? = nil, background: String? = nil, logo: String? = nil,
                description: String? = nil, releaseInfo: String? = nil, imdbRating: String? = nil, genres: [String] = []) {
        self.id = id; self.type = type; self.name = name; self.poster = poster; self.background = background; self.logo = logo
        self.description = description; self.releaseInfo = releaseInfo; self.imdbRating = imdbRating; self.genres = genres
    }

    public init(_ m: Meta) {
        self.init(id: m.id, type: m.type, name: m.name, poster: m.poster, background: m.background, logo: m.logo,
                  description: m.description, releaseInfo: m.releaseInfo, imdbRating: m.imdbRating, genres: m.genres)
        released = m.released
        origin = m.origin
        members = m.members?.map(TitleRef.init)
        runtime = m.runtime
    }

    public init(_ item: LibItem) {
        self.init(id: item.id, type: item.type, name: item.name, poster: item.poster)
    }

    public var isMovie: Bool { type == "movie" }

    /// Stremio's art service has a backdrop and a logo for every IMDb title; others carry their own.
    public var backdrop: String? {
        background ?? (id.hasPrefix("tt") ? "https://images.metahub.space/background/medium/\(id.prefix { $0 != ":" })/img" : poster)
    }

    public var logoArt: String? {
        logo ?? (id.hasPrefix("tt") ? "https://images.metahub.space/logo/medium/\(id.prefix { $0 != ":" })/img" : nil)
    }
}

/// A row of Home: an addon catalogue, or Continue Watching.
public struct ShelfRow: Hashable, Sendable, Codable, Identifiable {
    public var id: String
    public var title: String
    /// The addon a row came from, shown beside its name where the name doesn't say it.
    public var addon: String?
    public var type: String
    public var items: [TitleRef]
    /// The row's name in the profile's arrangement of Home.
    public var key: String?
    /// Numbered 1, 2, 3.
    var ranked: Bool?
    /// Shown whole, whatever other rows show.
    var whole: Bool?
}

/// A Continue Watching card: the title, where it was left, and which episode.
public struct ContinueItem: Hashable, Sendable, Codable, Identifiable {
    public var title: TitleRef
    public var videoId: String
    public var offsetMs: Int
    public var durationMs: Int
    public var season: Int?
    public var episode: Int?
    /// The next episode, not begun: the one before is done.
    var upNext: Bool?
    /// When an episode that isn't out yet comes; empty where nobody says.
    var airs: String?
    /// The episode's own picture.
    var still: String?
    var anime: Bool?
    /// The tracker it was left part-way at.
    var from: String?

    public var id: String { title.id }
    public var progress: Double { durationMs > 0 ? min(1, Double(offsetMs) / Double(durationMs)) : 0 }

    public init(title: TitleRef, videoId: String, offsetMs: Int, durationMs: Int, season: Int? = nil, episode: Int? = nil) {
        self.title = title; self.videoId = videoId; self.offsetMs = offsetMs; self.durationMs = durationMs
        self.season = season; self.episode = episode
    }

    public init(_ item: LibItem) {
        let state = item.state
        let video = state?.videoId ?? item.id
        let se = seasonEpisode(item.id, item.type == "movie" ? nil : video)
        // Stremio writes 0 and 0 where it doesn't know them; an episode is never number 0 there.
        let saved = (state?.episode ?? 0) > 0
        let at = saved ? (state?.season ?? se?.season, state?.episode) : (se?.season, se?.episode)
        self.init(title: TitleRef(item), videoId: video, offsetMs: state?.timeOffset ?? 0, durationMs: state?.duration ?? 0,
                  season: (at.1 ?? 0) > 0 ? at.0 : nil, episode: (at.1 ?? 0) > 0 ? at.1 : nil)
    }
}

/// What Home shows; kept on disk per profile so the next launch paints it before anything loads.
public struct HomeContent: Hashable, Sendable, Codable {
    public var hero: [TitleRef] = []
    public var continueWatching: [ContinueItem] = []
    public var rows: [ShelfRow] = []
    public var saved: [TitleRef] = []

    public init() {}

    public var isEmpty: Bool { rows.isEmpty && continueWatching.isEmpty }

    static func file(_ syncId: String) -> URL {
        AppPaths.caches.appendingPathComponent("home-\(syncId.filter { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" }).json")
    }

    public static func cached(_ syncId: String) -> HomeContent? {
        guard let data = try? Data(contentsOf: file(syncId)) else { return nil }
        return try? JSONDecoder().decode(HomeContent.self, from: data)
    }

    public func keep(_ syncId: String) {
        let copy = self
        Task.detached(priority: .utility) { copy.write(syncId) }
    }

    /// `keep` before the app quits, done when this returns.
    func write(_ syncId: String) {
        var kept = self
        kept.rows.removeAll { System.notKept.contains($0.id) }
        if let data = try? JSONEncoder().encode(kept) { try? data.write(to: Self.file(syncId), options: .atomic) }
    }
}
