import HarborKit

/// Harbor's own pages on the web.
enum HarborPages {
    static let repo = "https://github.com/Xhadou/Harbor"
    static let terms = "\(repo)/blob/HEAD/TERMS.md", privacy = "\(repo)/blob/HEAD/PRIVACY.md"
}

/// Whose data, services and code Harbor uses.
enum Credits {
    /// The app that uses it, where it isn't both.
    enum Only { case mac, phone }
    /// `licence`: the texts the phone app carries of it.
    struct Credit { let name: String, page: String; var about: String?; var logo: String?; var only: Only?; var licence: [String] = [] }
    struct Shelf { let title: String; var about: String?; let all: [Credit] }

    private static func one(_ name: String, _ page: String, _ about: String? = nil, _ logo: String? = nil, only: Only? = nil) -> Credit { Credit(name: name, page: page, about: about, logo: logo, only: only) }
    /// A library of the phone's player.
    private static func part(_ name: String, _ page: String, _ licence: String, _ texts: String...) -> Credit { Credit(name: name, page: page, about: licence, only: .phone, licence: texts) }

    static let groups = shelves(.mac)

    static func shelves(_ app: Only) -> [Shelf] {
        shelves.compactMap { s in
            let all = s.all.filter { $0.only == nil || $0.only == app }
            return all.isEmpty ? nil : Shelf(title: s.title, about: s.about, all: all)
        }
    }

    private static let scores = trKey("Scores on cards and title pages."), numbers = trKey("Anime titles and episode numbering."), history = trKey("Watch history and watchlists.")
    private static let animeLists = trKey("Anime lists and progress."), diary = trKey("Film diary and watchlist."), subtitles = trKey("Subtitle search and download.")
    private static let recaps = trKey("Intro, recap and credits timings for television."), links = trKey("Cached source resolution and direct download links.")
    private static let cloud = trKey("Cached source resolution and cloud library access."), library = trKey("Playback from your own library."), screens = trKey("Playing on other screens.")
    private static let models = trKey("Models for AI search."), pages = trKey("Reads web pages for AI search.")

    private static let shelves: [Shelf] = [
        .init(title: trKey("Icons"), about: trKey("Artwork drawn by others and used in Harbor."), all: [one(artist, "https://www.flaticon.com/free-icons/anime", nil, "anime-flaticon.png", only: .mac)]),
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
            one("Wikidata", "https://www.wikidata.org", trKey("Prizes films and series have won.")), one("Common Sense Media", "https://www.commonsensemedia.org", trKey("Age advice for parents."), only: .mac),
            one("ShotOnWhat", "https://shotonwhat.com", trKey("How films were shot."), only: .mac), one("Apple Podcasts", "https://podcasts.apple.com", trKey("Podcast search."), only: .mac),
            one("ESPN", "https://www.espn.com", trKey("Live scores, schedules and standings."), "espn.png", only: .mac),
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
            one("Plex", "https://www.plex.tv", library, "plex.png", only: .mac), one("Jellyfin", "https://jellyfin.org", library, "jellyfin.png", only: .mac), one("Emby", "https://emby.media", library, "emby.png", only: .mac),
        ]),
        .init(title: trKey("Casting"), all: [
            one("Google Cast", "https://www.google.com/chromecast", screens, "chromecast.svg", only: .mac), one("Roku", "https://www.roku.com", screens, "roku.png", only: .mac),
            one("AirPlay", "https://www.apple.com/airplay", screens, "airplayvideo.svg", only: .mac), one("DLNA", "https://www.dlna.org", screens, "dlna.svg", only: .mac),
        ]),
        .init(title: trKey("Addons"), all: [
            one("Stremio", "https://www.stremio.com", trKey("The open addon protocol Harbor speaks."), "stremio.png"), one("Easynews", "https://www.easynews.com", trKey("Usenet search."), "easynews.png", only: .mac),
            one("AIOStreams", "https://github.com/Viren070/AIOStreams", trKey("Many sources in one addon."), "aiostreams.png"),
        ]),
        .init(title: trKey("AI search"), all: [
            one("OpenRouter", "https://openrouter.ai", models, "openrouter.png", only: .mac), one("Groq", "https://groq.com", models, "groq.png", only: .mac),
            one("Jina", "https://jina.ai", pages, "jina.png", only: .mac), one("Keenable", "https://keenable.ai", pages, only: .mac),
        ]),
        .init(title: trKey("Services"), all: [
            one("Discord", "https://discord.com", trKey("Alerts and what you are watching."), "discord.png", only: .mac), one("Telegram", "https://telegram.org", trKey("Alerts."), "telegram.png", only: .mac),
            one("Cloudflare", "https://www.cloudflare.com", trKey("Carries traffic to services Harbor uses."), "cloudflare.png"),
            one("Google Translate", "https://translate.google.com", trKey("Translation"), only: .mac),
        ]),
        .init(title: trKey("Built on"), all: [
            one("mpv", "https://mpv.io", "GPL-2.0-or-later / LGPL-2.1-or-later", "mpv.png", only: .mac), one("FFmpeg", "https://ffmpeg.org", "LGPL-2.1-or-later / GPL-2.0-or-later", "ffmpeg.png", only: .mac),
            one("librqbit", "https://github.com/ikatson/rqbit", "Apache-2.0", "rust.png", only: .mac), one("yt-dlp", "https://github.com/yt-dlp/yt-dlp", "The Unlicense", only: .mac),
            part("MPVKit", "https://github.com/mpvkit/MPVKit/tree/1.1.1", "LGPL-3.0", "LGPL-3.0", "GPL-3.0"), part("mpv", "https://github.com/mpv-player/mpv", "LGPL-2.1-or-later", "LGPL-2.1"),
            part("FFmpeg", "https://git.ffmpeg.org/ffmpeg.git", "LGPL-3.0-or-later", "LGPL-3.0", "GPL-3.0"), part("libass", "https://github.com/libass/libass", "ISC", "libass"),
            part("FreeType", "https://gitlab.freedesktop.org/freetype/freetype", "FreeType License", "FreeType"), part("FriBidi", "https://github.com/fribidi/fribidi", "LGPL-2.1-or-later", "LGPL-2.1"),
            part("HarfBuzz", "https://github.com/harfbuzz/harfbuzz", "MIT", "HarfBuzz"), part("libunibreak", "https://github.com/adah1972/libunibreak", "zlib", "libunibreak"),
            part("libplacebo", "https://code.videolan.org/videolan/libplacebo", "LGPL-2.1-or-later", "LGPL-2.1"), part("libdovi", "https://github.com/quietvoid/dovi_tool", "MIT", "libdovi"),
            part("MoltenVK", "https://github.com/KhronosGroup/MoltenVK", "Apache-2.0", "Apache-2.0"), part("shaderc", "https://github.com/google/shaderc", "Apache-2.0", "Apache-2.0"),
            part("glslang", "https://github.com/KhronosGroup/glslang", "BSD-3-Clause, MIT, Apache-2.0", "glslang"), part("Little CMS", "https://github.com/mm2/Little-CMS", "MIT", "lcms2"),
            part("GnuTLS", "https://gitlab.com/gnutls/gnutls", "LGPL-2.1-or-later", "LGPL-2.1"), part("Nettle", "https://git.lysator.liu.se/nettle/nettle", "LGPL-3.0-or-later", "LGPL-3.0", "GPL-3.0"),
            part("GMP", "https://gmplib.org", "LGPL-3.0-or-later", "LGPL-3.0", "GPL-3.0"), part("OpenSSL", "https://github.com/openssl/openssl", "Apache-2.0", "Apache-2.0"),
            part("dav1d", "https://code.videolan.org/videolan/dav1d", "BSD-2-Clause", "dav1d"), part("uavs3d", "https://github.com/uavs3/uavs3d", "BSD-3-Clause", "uavs3d"),
            part("uchardet", "https://gitlab.freedesktop.org/uchardet/uchardet", "LGPL-2.1-or-later", "LGPL-2.1"), part("libbluray", "https://code.videolan.org/videolan/libbluray", "LGPL-2.1-or-later", "LGPL-2.1"),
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
