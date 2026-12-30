import Foundation
import HarborKit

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
    /// Goes up when the page is asked for anew: it is built again then.
    var turn = 0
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
    /// Started in place of the source the show is watched from, whose addon hadn't answered yet.
    var standsIn = false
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

extension TitleRef {
    init(_ d: DownloadItem) {
        self.init(id: d.titleId, type: d.type, name: d.name, poster: d.poster, background: d.background, logo: d.logo, releaseInfo: d.releaseInfo, genres: d.genres)
    }
}

extension TitleRef {
    init(_ q: WatchQueue.Item) { self.init(id: q.titleId, type: q.type, name: q.name, poster: q.poster, background: q.background, genres: q.genres) }
}
