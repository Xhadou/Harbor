import HarborKit

/// Harbor's own pages on the web.
enum HarborPages {
    static let repo = "https://github.com/Xhadou/Harbor"
    static let terms = "\(repo)/blob/HEAD/TERMS.md", privacy = "\(repo)/blob/HEAD/PRIVACY.md"
}

/// Whose data, services and code Harbor uses.
enum Credits {
    struct Credit { let name: String, page: String; var about: String?; var logo: String? }
    struct Shelf { let title: String; var about: String?; let all: [Credit] }

    private static func one(_ name: String, _ page: String, _ about: String? = nil, _ logo: String? = nil) -> Credit { Credit(name: name, page: page, about: about, logo: logo) }

    private static let scores = trKey("Scores on cards and title pages."), numbers = trKey("Anime titles and episode numbering."), history = trKey("Watch history and watchlists.")
    private static let animeLists = trKey("Anime lists and progress."), diary = trKey("Film diary and watchlist."), subtitles = trKey("Subtitle search and download.")
    private static let recaps = trKey("Intro, recap and credits timings for television."), links = trKey("Cached source resolution and direct download links.")
    private static let cloud = trKey("Cached source resolution and cloud library access."), library = trKey("Playback from your own library."), screens = trKey("Playing on other screens.")
    private static let models = trKey("Models for AI search."), pages = trKey("Reads web pages for AI search.")

    static let groups: [Shelf] = [
        .init(title: trKey("Icons"), about: trKey("Artwork drawn by others and used in Harbor."), all: [one(artist, "https://www.flaticon.com/free-icons/anime", nil, "anime-flaticon.png")]),
        .init(title: trKey("Acknowledgements"), about: trKey("These organisations provide their services to Harbor at no cost."), all: [
            one("stremio-addons.net", "https://stremio-addons.net", trKey("The directory behind the Addons page."), "stremio-addons-net.png"),
            one("Crowdin", "https://crowdin.com", trKey("Harbor is translated there, free of charge."), "crowdin-mark.png"),
        ]),
        .init(title: trKey("Metadata"), all: [
            one(tmdb, "https://www.themoviedb.org", nil, "tmdb.png"), one(tvdb, "https://thetvdb.com", nil, "tvdb.svg"),
            one("Fanart.tv", "https://fanart.tv", trKey("Logos, backgrounds and clear art."), "fanarttv.svg"), one("Kitsu", "https://kitsu.io", numbers, "anime-kitsu.png"),
            one("Jikan", "https://jikan.moe", numbers), one("AniZip", "https://ani.zip", numbers), one("OMDb", "https://www.omdbapi.com", scores, "omdb.png"),
            one("RPDB", "https://ratingposterdb.com", trKey("Posters with scores on them."), "rpdb.png"), one("MDBList", "https://mdblist.com", trKey("Scores and lists people keep."), "mdblist.png"),
            one("TVmaze", "https://www.tvmaze.com", trKey("Air dates of series.")), one("IMDb", "https://www.imdb.com", scores, "imdb.png"),
            one("Rotten Tomatoes", "https://www.rottentomatoes.com", scores, "rottentomatoes.png"), one("Metacritic", "https://www.metacritic.com", scores, "metacritic.png"),
            one("Wikidata", "https://www.wikidata.org", trKey("Prizes films and series have won.")), one("Common Sense Media", "https://www.commonsensemedia.org", trKey("Age advice for parents.")),
            one("ShotOnWhat", "https://shotonwhat.com", trKey("How films were shot.")), one("Apple Podcasts", "https://podcasts.apple.com", trKey("Podcast search.")),
            one("ESPN", "https://www.espn.com", trKey("Live scores, schedules and standings."), "espn.png"),
        ]),
        .init(title: trKey("Trackers"), all: [
            one("Trakt", "https://trakt.tv", history, "trakt.svg"), one("Simkl", "https://simkl.com", history, "simkl.png"), one("AniList", "https://anilist.co", animeLists, "anilist.png"),
            one("MyAnimeList", "https://myanimelist.net", animeLists, "mal.png"), one("Letterboxd", "https://letterboxd.com", diary, "letterboxd.png"),
            one("Stremboxd", "https://stremboxd.com", diary), one("PublicMetaDB", "https://publicmetadb.com", history, "publicmetadb.svg"),
        ]),
        .init(title: trKey("Subtitles"), all: [
            one("OpenSubtitles", "https://www.opensubtitles.com", subtitles, "opensubtitles.png"), one("SUBDL", "https://subdl.com", subtitles, "subdl.png"),
            one("Subsource", "https://subsource.net", subtitles, "subsource.png"), one("Gestdown", "https://www.gestdown.info", subtitles, "gestdown.png"),
            one("Podnapisi", "https://www.podnapisi.net", subtitles), one("Wyzie", "https://wyzie.ru", subtitles, "wyzie.png"),
        ]),
        .init(title: trKey("Intro and credits skipping"), all: [
            one("AniSkip", "https://aniskip.com", trKey("When openings and endings of anime start and stop."), "aniskip.png"),
            one("TheIntroDB", "https://theintrodb.org", trKey("When intros and credits of films and series start and stop."), "theintrodb.png"),
            one("IntroDB", "https://introdb.app", recaps, "introdb.png"), one("SkipDB", "https://skipdb.tv", trKey("Intro, recap, credits and preview timings."), "skipdb.png"),
        ]),
        .init(title: trKey("Debrid"), all: [
            one("Real-Debrid", "https://real-debrid.com", links, "realdebrid.png"), one("Premiumize", "https://www.premiumize.me", cloud, "premiumize.png"),
            one("AllDebrid", "https://alldebrid.com", links, "alldebrid.webp"), one("TorBox", "https://torbox.app", cloud, "torbox.png"),
            one("Debrid-Link", "https://debrid-link.com", links, "debridlink.png"),
        ]),
        .init(title: trKey("Media Servers"), all: [
            one("Plex", "https://www.plex.tv", library, "plex.png"), one("Jellyfin", "https://jellyfin.org", library, "jellyfin.png"), one("Emby", "https://emby.media", library, "emby.png"),
        ]),
        .init(title: trKey("Casting"), all: [
            one("Google Cast", "https://www.google.com/chromecast", screens, "chromecast.svg"), one("Roku", "https://www.roku.com", screens, "roku.png"),
            one("AirPlay", "https://www.apple.com/airplay", screens, "airplayvideo.svg"), one("DLNA", "https://www.dlna.org", screens, "dlna.svg"),
        ]),
        .init(title: trKey("Addons"), all: [
            one("Stremio", "https://www.stremio.com", trKey("The open addon protocol Harbor speaks."), "stremio.png"), one("Easynews", "https://www.easynews.com", trKey("Usenet search."), "easynews.png"),
            one("AIOStreams", "https://github.com/Viren070/AIOStreams", trKey("Many sources in one addon."), "aiostreams.png"),
        ]),
        .init(title: trKey("AI search"), all: [
            one("OpenRouter", "https://openrouter.ai", models, "openrouter.png"), one("Groq", "https://groq.com", models, "groq.png"),
            one("Jina", "https://jina.ai", pages, "jina.png"), one("Keenable", "https://keenable.ai", pages),
        ]),
        .init(title: trKey("Services"), all: [
            one("Discord", "https://discord.com", trKey("Alerts and what you are watching."), "discord.png"), one("Telegram", "https://telegram.org", trKey("Alerts."), "telegram.png"),
            one("Cloudflare", "https://www.cloudflare.com", trKey("Carries traffic to services Harbor uses."), "cloudflare.png"),
            one("Google Translate", "https://translate.google.com", trKey("Translation")),
        ]),
        .init(title: trKey("Built on"), all: [
            one("mpv", "https://mpv.io", "GPL-2.0-or-later / LGPL-2.1-or-later", "mpv.png"), one("FFmpeg", "https://ffmpeg.org", "LGPL-2.1-or-later / GPL-2.0-or-later", "ffmpeg.png"),
            one("librqbit", "https://github.com/ikatson/rqbit", "Apache-2.0", "rust.png"), one("yt-dlp", "https://github.com/yt-dlp/yt-dlp", "The Unlicense"),
        ]),
    ]
    /// Drawn in one colour, so they take the page's.
    static let plain: Set<String> = ["anime-flaticon.png", "chromecast.svg", "airplayvideo.svg", "dlna.svg", "opensubtitles.png"]

    private static let tmdb = "The Movie Database", tvdb = "TheTVDB", artist = "Three musketeers"
    /// Sentences their owners ask for as they are.
    static let asked = [
        tmdb: "This product uses the TMDB API but is not endorsed or certified by TMDB.",
        tvdb: "Metadata provided by TheTVDB. Please consider adding missing information or subscribing.",
        artist: "Anime icon designed by Three musketeers from Flaticon",
    ]
}
