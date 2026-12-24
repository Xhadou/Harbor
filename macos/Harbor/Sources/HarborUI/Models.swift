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
        self.init(title: TitleRef(item), videoId: video, offsetMs: state?.timeOffset ?? 0, durationMs: state?.duration ?? 0,
                  season: state?.season ?? se?.season, episode: state?.episode ?? se?.episode)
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
        if let data = try? JSONEncoder().encode(self) { try? data.write(to: Self.file(syncId), options: .atomic) }
    }
}

/// The sidebar's places (Browse/Places.swift has their names and order).
public enum Place: String, CaseIterable, Identifiable, Sendable {
    case home, discover, movies, shows, kids, anime, live, sports, vod, library, collections, downloads, calendar, catalogs, addons
    public var id: String { rawValue }
}

/// What the sources list is for: a title, and the episode when it is a show.
public struct SourcesRequest: Hashable, Sendable {
    public var title: TitleRef
    public var videoId: String
    public var episode: Video?
    /// Where to start, when the viewer asked to carry on.
    public var startMs: Int?
    /// Plays by itself once the sources are in, as the profile's settings say; the list otherwise.
    public var auto: AutoPick?
    /// Picked to be saved, not played.
    public var download = false
    /// Saved together, from one source that holds them all.
    public var season: [Video] = []
    /// The id a watch party knows the title by, where it isn't the title's own.
    var roomId: String?
}

/// Which source a press of Play may start without asking.
public struct AutoPick: Hashable, Sendable {
    /// The very stream this video was last played from.
    public var last = false
    /// The release the season is being watched from.
    public var season = false
    /// The best ranked one.
    public var best = false
}

/// A page laid over the place: a title, the sources of one of its videos, or one of Browse's.
public enum Page: Hashable, Sendable {
    case title(TitleRef)
    case sources(SourcesRequest)
    case search
    case list(ListPage)
    case person(PersonRef)
    case people
    case saga(Saga)
    case collection(String)
    case editCollection(CollectionDraft)
    /// One of an addon's own.
    case addonCollection(TitleRef)
    case queue
    /// A child's facts about the sea.
    case facts
    /// A kept list, an award, the studios or networks, by their names in the app's files.
    case curated(String)
    case award(Award)
    case brands(Brand.Kind)
    case service(StreamingService)
    case stats
    case addon(DirectoryAddon)
    case addonOrder
    case sports(SportsScreen)
    /// One of the profile's groups, and a list in one with the name it has there.
    case group(String)
    case groupList(GroupAddress, String)
    /// A folder of a row the profile brought to Home, and one of its lists.
    case folder(String, String)
    case folderList(String, String, String)
    /// Someone's page, by their name; and the account's own, being changed.
    case profile(String)
    case editProfile
    case episode(EpisodeRef)
}

/// One episode of a show, for its own page (episode-detail.tsx).
public struct EpisodeRef: Hashable, Sendable {
    public var title: TitleRef
    public var video: Video
    public var meta: Meta
    /// The show's number at TMDB.
    public var show: String?
}

/// What a page grew out of: where that was in the window, and the picture it showed.
public struct PageOrigin: Hashable, Sendable {
    public var rect: CGRect
    public var art: String?
    /// The picture's height against its width: 1.5 for a poster.
    public var aspect: CGFloat = 1.5
    public var round = false
}

public struct PageEntry: Identifiable, Hashable, Sendable {
    public let id = UUID()
    public var page: Page
    /// The card the page grew out of: where it shrinks back to.
    public var origin: PageOrigin?
    var isSources: Bool { if case .sources = page { true } else { false } }
}

/// What to play: a link for one video of a title, and where to start.
public struct PlaybackRequest: Hashable, Sendable, Identifiable {
    public let id = UUID()
    public var title: TitleRef
    public var meta: Meta?
    public var videoId: String
    /// What names the source (`AddonStream.sourceKey`): mostly its link. `SourceOpener` makes of it
    /// what mpv is given.
    public var url = ""
    /// The source as it was picked; nil for a file on this Mac.
    public var source: ParsedStream?
    public var addon: String?
    public var bingeGroup: String?
    /// "1080p WEB-DL": what the source list called it, for the player's title.
    public var sourceLabel: String?
    /// "DV", "HDR10+": what the source said of its picture.
    public var hdr: String?
    public var startMs: Int?
    public var subtitles: [AddonSubtitle] = []
    /// Started by itself: a source that doesn't come up gives way to the next of `others`.
    public var auto = false
    public var others: [ScoredStream] = []
    /// The id a watch party knows the title by, where it isn't the title's own.
    var roomId: String?
    /// The subtitle settled before it began; nil where the player is to choose.
    var firstSubtitle: FirstSubtitle?
    /// Played from the queue: what it is there.
    var queueId: String?

    init(title: TitleRef, meta: Meta?, videoId: String, source: ParsedStream, startMs: Int?, others: [ScoredStream]? = nil) {
        self.title = title; self.meta = meta; self.videoId = videoId; self.startMs = startMs
        auto = others != nil
        self.others = others ?? []
        take(source)
    }

    /// A saved file: there is no source behind it.
    init(download d: DownloadItem, meta: Meta?, startMs: Int?) {
        title = TitleRef(d); self.meta = meta; videoId = d.videoId; self.startMs = startMs
        url = d.path
        sourceLabel = d.label
    }

    /// A copy at home, a server's or a file on the disk, which then `take`s its place here.
    init(atHome t: TitleRef, meta: Meta?, videoId: String, startMs: Int? = nil) { title = t; self.meta = meta; self.videoId = videoId; url = ""; self.startMs = startMs }

    /// A file kept on a debrid service: the link is all there is to it.
    init(cloud t: TitleRef, url: String, addon: String, file: String, startMs: Int?) {
        var s = AddonStream(addonId: "", addonName: addon)
        s.url = url; s.title = file
        var hints = AddonStream.BehaviorHints()
        hints.filename = file
        s.behaviorHints = hints
        self.init(title: t, meta: nil, videoId: t.id, source: StreamParser.parse(s), startMs: startMs)
    }

    var isCloudFile: Bool { AppModel.isCloudFile(title.id) }
    /// Whether another source could be picked in its place.
    var hasOthers: Bool { (source != nil || home != nil || file != nil) && !isCloudFile && !fromPlaylist && !LocalFile.isOwnId(title.id) }
    /// The file's own name. Not taken from a link, which may carry a sign-in.
    var fileName: String {
        source?.stream.behaviorHints?.filename ?? home?.copy.version.filename ?? (isRemote ? "" : URL(fileURLWithPath: url).lastPathComponent)
    }
    /// It comes over a network, so it may need another try.
    var isRemote: Bool { source != nil || home != nil }

    mutating func take(_ s: ParsedStream) {
        source = s; home = nil; file = nil
        url = s.stream.sourceKey ?? ""
        addon = s.stream.addonName
        bingeGroup = s.stream.behaviorHints?.bingeGroup
        sourceLabel = SourceDescription.facts(s).quality
        hdr = s.hdrFormat?.rawValue
    }

    /// A channel of a playlist: its address holds a sign-in, and it has no place to come back to.
    public var isChannel: Bool { title.id.hasPrefix("iptv:") }
    /// A film or an episode a playlist names. Nobody else knows its id.
    var isPlaylistFilm: Bool { title.id.hasPrefix("vod:") }
    var fromPlaylist: Bool { isChannel || isPlaylistFilm }
    /// A channel's programme that is over, from its provider's archive: it has a beginning and an end.
    var replay = false
    public var isLive: Bool { ["tv", "channel"].contains(title.type) && !replay }

    public var episode: Video? { title.isMovie ? nil : meta?.videos.first { $0.id == videoId } }

    /// Season and episode, from the episode list or the video's own id.
    public var numbers: (season: Int, episode: Int)? {
        if let e = episode { return (e.season, e.episode) }
        return seasonEpisode(title.id, title.isMovie ? nil : videoId).map { ($0.season, $0.episode) }
    }
    /// It is a home server's copy, which `url` alone doesn't open.
    public var home: HomePlay?
    /// It is a file on this Mac's disk.
    public var file: LocalFile?
}
