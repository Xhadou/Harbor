import Foundation

// The shapes Stremio and the addons send, read the way the TV app reads them: unknown keys are
// ignored, and a field that is null or of another kind is its default. By hand and not Codable, as
// titles arrive by the hundred. A value that isn't an object (or lacks a required id) is nil.

/// Where a title was left, from the library item's `state`.
public struct LibState: Hashable, Codable, Sendable {
    public var timeOffset: Int = 0
    public var duration: Int = 0
    public var videoId: String?
    public var season: Int?
    public var episode: Int?
    public var flaggedWatched: Int = 0
    public var timesWatched: Int = 0
    /// Stremio's watched-episodes field ("anchorVideoId:anchorLength:base64"), see `WatchedBits`.
    public var watched: String?
    /// When an episode or the film was last played (ISO), for new episodes since then.
    public var lastWatched: String?
    /// Milliseconds spent on it in all.
    public var timeWatched: Int = 0
    /// How far the last playback got, also once the saved place was cleared.
    public var reached: Int = 0

    public init(
        timeOffset: Int = 0, duration: Int = 0, videoId: String? = nil, season: Int? = nil, episode: Int? = nil,
        flaggedWatched: Int = 0, timesWatched: Int = 0, watched: String? = nil, lastWatched: String? = nil
    ) {
        self.timeOffset = timeOffset; self.duration = duration; self.videoId = videoId; self.season = season
        self.episode = episode; self.flaggedWatched = flaggedWatched; self.timesWatched = timesWatched
        self.watched = watched; self.lastWatched = lastWatched
    }

    public init(json o: JSON.Object) {
        timeOffset = o.int("timeOffset") ?? 0
        duration = o.int("duration") ?? 0
        videoId = o.string("video_id")
        // Stremio writes 0 and 0 on films, and on shows whose place is only in the video's id.
        if let s = o.int32("season"), let e = o.int32("episode"), s != 0, e != 0 { (season, episode) = (s, e) }
        flaggedWatched = o.int32("flaggedWatched") ?? 0
        timesWatched = o.int32("timesWatched") ?? 0
        watched = o.string("watched")
        lastWatched = o.string("lastWatched")
        timeWatched = o.int("overallTimeWatched") ?? o.int("timeWatched") ?? 0
        reached = o.int("timeWatched") ?? 0
    }
}

public struct LibItem: Hashable, Codable, Sendable {
    public var id: String
    public var name: String = ""
    public var type: String = ""
    public var poster: String?
    public var removed: Bool = false
    public var temp: Bool = false
    public var mtime: String = ""
    public var state: LibState?

    public init(
        id: String, name: String = "", type: String = "", poster: String? = nil, removed: Bool = false,
        temp: Bool = false, mtime: String = "", state: LibState? = nil
    ) {
        self.id = id; self.name = name; self.type = type; self.poster = poster; self.removed = removed
        self.temp = temp; self.mtime = mtime; self.state = state
    }

    /// Nil without an `_id`, which a library item can't do without.
    public init?(json: JSON) {
        guard let o = json.object, let id = o.string("_id") else { return nil }
        self.init(
            id: id, name: o.string("name") ?? "", type: o.string("type") ?? "", poster: o.string("poster"),
            removed: o.bool("removed") ?? false, temp: o.bool("temp") ?? false, mtime: o.string("_mtime") ?? "",
            state: o.object("state").map(LibState.init(json:))
        )
    }

    /// Watched share, 0...1, for the progress line under a card.
    public var progress: Float {
        guard let s = state, s.duration > 0 else { return 0 }
        return min(max(Float(s.timeOffset) / Float(s.duration), 0), 1)
    }

    // A title watched without adding it to the library is stored removed + temp (Stremio's own
    // rule, and the Mac's isCwMember): it still belongs in Continue Watching.
    /// Left part-way, short of the profile's watched `point` where it chose one.
    public func inProgress(point: Double?) -> Bool {
        guard !removed || temp, let s = state, s.timeOffset > 0 else { return false }
        if type == "movie" { return !movieDoneWith(timeOffset: s.timeOffset, duration: s.duration, flaggedWatched: s.flaggedWatched > 0, point: point) }
        if let point { return !positionFinished(timeOffset: s.timeOffset, duration: s.duration, point: point) }
        return progress < 0.95
    }

    /// Where a film or this episode was left, when it is not finished.
    public func leftAt(_ videoId: String, film: Bool, point: Double? = nil) -> Int? {
        guard let s = state, s.timeOffset > 5_000, film || s.videoId == nil || s.videoId == videoId,
              !positionFinished(timeOffset: s.timeOffset, duration: s.duration, point: point) else { return nil }
        return s.timeOffset
    }

    public var mtimeMs: Int { isoMs(mtime) }
}

public struct Video: Hashable, Sendable {
    public var id: String = ""
    public var title: String?
    public var name: String?
    public var season: Int = 0
    public var episode: Int = 0
    public var thumbnail: String?
    /// Of a title an addon lists in a collection of its own.
    var poster: String?
    var background: String?
    public var overview: String?
    public var released: String?
    /// Where it aired in the show IMDb knows: an anime addon counts each entry from 1, though it may
    /// be the show's fourth season.
    public var aired: SeasonEpisode?
    /// Sources some addons give along with the details.
    public var streams: [AddonStream]?

    public init(
        id: String = "", title: String? = nil, name: String? = nil, season: Int = 0, episode: Int = 0,
        thumbnail: String? = nil, overview: String? = nil, released: String? = nil
    ) {
        self.id = id; self.title = title; self.name = name; self.season = season; self.episode = episode
        self.thumbnail = thumbnail; self.overview = overview; self.released = released
    }

    public init(json o: JSON.Object) {
        self.init(
            id: o.string("id") ?? "", title: o.string("title"), name: o.string("name"),
            season: o.int32("season") ?? 0, episode: o.int32("episode") ?? 0,
            thumbnail: o.string("thumbnail"), overview: o.string("overview"), released: o.string("released")
        )
        if let s = o.int("imdbSeason"), let e = o.int("imdbEpisode"), s >= 0, e >= 1 { aired = SeasonEpisode(season: s, episode: e) }
        poster = o.string("poster"); background = o.string("background")
        streams = o.array("streams")?.filter { $0.object != nil }.map(AddonStream.init(json:))
    }

    /// By which other services know it; nil for an anime's whose addon doesn't say.
    public var place: SeasonEpisode? {
        aired ?? (["kitsu:", "mal:", "anilist:"].contains(where: id.startsWith) ? nil : SeasonEpisode(season: season, episode: episode))
    }

    public var label: String { title ?? name ?? "Episode \(episode)" }
    /// How watched episodes are listed.
    public var key: String { "\(season):\(episode)" }
}

public struct TrailerStream: Hashable, Sendable {
    public var ytId: String = ""
    public var title: String?

    public init(ytId: String = "", title: String? = nil) { self.ytId = ytId; self.title = title }

    public init(json o: JSON.Object) { self.init(ytId: o.string("ytId") ?? "", title: o.string("title")) }
}

public struct Meta: Hashable, Sendable {
    public var id: String = ""
    public var type: String = ""
    public var name: String = ""
    public var poster: String?
    public var background: String?
    public var logo: String?
    public var description: String?
    public var releaseInfo: String?
    public var imdbRating: String?
    public var runtime: String?
    public var imdbId: String?
    /// TMDB's number for it, where who told of the title knows it.
    public var tmdb: Int?
    public var genres: [String] = []
    public var videos: [Video] = []
    /// YouTube trailers, best first, as Cinemeta lists them.
    public var trailerStreams: [TrailerStream] = []
    /// The cast by name, as Cinemeta lists it: what the page shows when TMDB can't be asked.
    public var cast: [String] = []
    /// The day it came out, or will.
    public var released: String?
    /// The addon whose list or details it came from (`Addon.origin`), and the video it says a film is.
    public var origin: String?
    public var defaultVideo: String?
    /// It stands for several titles, an addon's own collection: those its addon told of along with it.
    public var members: [Meta]?

    public init(
        id: String = "", type: String = "", name: String = "", poster: String? = nil, background: String? = nil,
        logo: String? = nil, description: String? = nil, releaseInfo: String? = nil, imdbRating: String? = nil,
        runtime: String? = nil, imdbId: String? = nil, genres: [String] = [], videos: [Video] = [],
        trailerStreams: [TrailerStream] = [], cast: [String] = [], released: String? = nil
    ) {
        self.id = id; self.type = type; self.name = name; self.poster = poster; self.background = background
        self.logo = logo; self.description = description; self.releaseInfo = releaseInfo
        self.imdbRating = imdbRating; self.runtime = runtime; self.imdbId = imdbId; self.genres = genres
        self.videos = videos; self.trailerStreams = trailerStreams; self.cast = cast; self.released = released
    }

    /// "120 min" as a number.
    public var runtimeMinutes: Int? {
        runtime.flatMap { $0.firstMatch(of: /[0-9]+/) }.flatMap { Int($0.output) }.flatMap { $0 > 0 ? $0 : nil }
    }

    public init?(json: JSON) {
        guard let o = json.object else { return nil }
        self.init(
            id: o.string("id") ?? "", type: o.string("type") ?? "", name: o.string("name") ?? "",
            poster: o.string("poster"), background: o.string("background"), logo: o.string("logo"),
            description: o.string("description"), releaseInfo: o.string("releaseInfo"),
            imdbRating: o.string("imdbRating"), runtime: o.string("runtime"), imdbId: o.string("imdb_id"),
            genres: o.strings("genres") ?? [],
            videos: o.array("videos")?.compactMap { $0.object.map(Video.init(json:)) } ?? [],
            trailerStreams: o.array("trailerStreams")?.compactMap { $0.object.map(TrailerStream.init(json:)) } ?? [],
            cast: o.strings("cast") ?? [], released: o.content("released") ?? o.content("releaseDate")
        )
        defaultVideo = o.object("behaviorHints")?.string("defaultVideoId")?.nilIfEmpty
        tmdb = o["moviedb_id"]?.looseInt.flatMap { $0 > 0 ? $0 : nil }
    }
}

/// A row of titles; `addon` names the addon whose catalog it is, for the profiles that show that.
public struct Row: Hashable, Sendable {
    public var title: String
    public var items: [Meta]
    public var addon: String?

    public init(_ title: String, _ items: [Meta], addon: String? = nil) {
        self.title = title; self.items = items; self.addon = addon
    }
}

/// A TMDB collection: a saga's films, oldest first.
public struct TmdbCollection: Hashable, Sendable {
    public var id: Int
    public var name: String
    public var overview: String?
    public var poster: String?
    public var backdrop: String?
    public var parts: [Meta]

    public init(id: Int, name: String, overview: String?, poster: String?, backdrop: String?, parts: [Meta]) {
        self.id = id; self.name = name; self.overview = overview; self.poster = poster; self.backdrop = backdrop; self.parts = parts
    }
}

/// `id` is TMDB's, for the person's page; Cinemeta's names have none.
public struct CastMember: Hashable, Sendable {
    public var name: String
    public var character: String
    public var photo: String?
    public var id: Int?

    public init(name: String, character: String, photo: String?, id: Int? = nil) {
        self.name = name; self.character = character; self.photo = photo; self.id = id
    }
}

/// A person's page: who they are, and their work as rows of titles.
public struct Person: Hashable, Sendable {
    public var name: String
    public var photo: String?
    public var department: String?
    public var born: String?
    public var died: String?
    public var place: String?
    public var bio: String?
    public var rows: [Row]

    public init(name: String, photo: String?, department: String?, born: String?, died: String?, place: String?, bio: String?, rows: [Row]) {
        self.name = name; self.photo = photo; self.department = department; self.born = born
        self.died = died; self.place = place; self.bio = bio; self.rows = rows
    }
}

/// One of a title's videos on YouTube: "Official Trailer", "Teaser", a clip.
public struct Clip: Hashable, Sendable {
    public var ytId: String
    public var name: String
    public var kind: String

    public init(ytId: String, name: String, kind: String) { self.ytId = ytId; self.name = name; self.kind = kind }
}

/// What TMDB adds to a title page: the cast, related titles, its trailers, teasers and clips
/// (Trailers & More), and its age rating where the owner's region has one.
public struct TitleExtras: Hashable, Sendable {
    public var cast: [CastMember]
    public var related: [Meta]
    /// How many of those are recommendations; the rest are the ones TMDB finds similar.
    public var recommended = 0
    /// "tmdb:movie:603"
    public var tmdbId: String?
    public var clips: [Clip]
    public var rating: String?
    /// The title in TMDB's words, in the profile's language where that was asked for.
    public var name: String?
    public var overview: String?
    public var logo: String?
    public var backdrop: String?
    /// Whether the name and the story are a translation, to be shown in place of the addons' English.
    public var translatesName = false
    public var translatesOverview = false
    /// Its makers, Information and where it streams; not asked for a kid.
    public var facts: TitleFacts?
    public var tagline: String?
    public var dates: ReleaseDates?
    /// What a profile's taste learns from it.
    public var makeup: TitleMakeup?

    public init(cast: [CastMember], related: [Meta], clips: [Clip] = [], rating: String? = nil) {
        self.cast = cast; self.related = related; self.clips = clips; self.rating = rating
    }
}

/// A subtitle file an addon offers: Stremio's `{ id, url, lang }`, `lang` most often ISO 639-2 ("eng").
public struct AddonSubtitle: Hashable, Sendable {
    public var id: String
    public var url: String
    public var lang: String
    public var addon: String

    public init(id: String, url: String, lang: String, addon: String) {
        self.id = id; self.url = url; self.lang = lang; self.addon = addon
    }

    /// The subtitles in an addon's `subtitles` list; entries without a url are left out.
    static func list(in json: JSON?, addon: String) -> [AddonSubtitle] {
        (json?.array ?? []).compactMap { el in
            guard let o = el.object, let url = o.text("url") else { return nil }
            return AddonSubtitle(id: o.text("id") ?? url, url: url, lang: o.text("lang").orEmpty, addon: addon)
        }
    }
}

public struct Stream: Hashable, Sendable {
    public var name: String
    public var detail: String
    public var url: String?
    public var infoHash: String?
    public var addon: String
    /// The addon's mark for streams of one release across episodes (Stremio's behaviorHints.bingeGroup).
    public var bingeGroup: String?
    /// Subtitles the addon sends with the stream (Stremio's stream `subtitles`).
    public var subtitles: [AddonSubtitle] = []

    public init(
        name: String, detail: String, url: String?, infoHash: String?, addon: String, bingeGroup: String? = nil,
        subtitles: [AddonSubtitle] = []
    ) {
        self.name = name; self.detail = detail; self.url = url; self.infoHash = infoHash; self.addon = addon
        self.bingeGroup = bingeGroup; self.subtitles = subtitles
    }

    public var playable: Bool { url != nil }

    /// The streams in an addon's answer (`{ streams: [...] }`), as the app lists them: the name falls back
    /// to the addon's, line breaks become a space in the name and a dot between the lines of the detail.
    public static func list(in body: JSON?, addon: String) -> [Stream] {
        (body?["streams"]?.array ?? []).compactMap { s in
            guard let o = s.object else { return nil }
            let detail = (o["title"] ?? o["description"]).text ?? ""
            return Stream(
                name: (o.text("name") ?? addon).replacingOccurrences(of: "\n", with: " "),
                detail: detail.replacingOccurrences(of: "\n", with: " · "),
                url: o.text("url"),
                infoHash: o.text("infoHash"),
                addon: addon,
                bingeGroup: o.object("behaviorHints")?.text("bingeGroup"),
                subtitles: AddonSubtitle.list(in: o["subtitles"], addon: addon)
            )
        }
    }
}
