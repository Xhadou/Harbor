package app.harbor.phone.pages.settings

import app.harbor.core.base.trKey

/** Whose data and services Harbor uses on a phone (Credits.swift). What the app carries of anybody's code is in its licences. */
internal class Credit(val name: String, val page: String, val about: String?)

internal class CreditShelf(val title: String, val about: String?, val all: List<Credit>)

internal val creditShelves: List<CreditShelf> = listOf(
    CreditShelf(
        trKey("Acknowledgements"), trKey("These organisations provide their services to Harbor at no cost."),
        listOf(
            Credit("stremio-addons.net", "https://stremio-addons.net", trKey("The directory behind the Addons page.")),
            Credit("Crowdin", "https://crowdin.com", trKey("Harbor is translated there, free of charge.")),
        ),
    ),
    CreditShelf(
        trKey("Metadata"), null,
        listOf(
            Credit("The Movie Database", "https://www.themoviedb.org", null),
            Credit("TheTVDB", "https://thetvdb.com", null),
            Credit("Fanart.tv", "https://fanart.tv", trKey("Logos, backgrounds and clear art.")),
            Credit("Kitsu", "https://kitsu.io", trKey("Anime titles and episode numbering.")),
            Credit("Jikan", "https://jikan.moe", trKey("Anime titles and episode numbering.")),
            Credit("AniZip", "https://ani.zip", trKey("Anime titles and episode numbering.")),
            Credit("OMDb", "https://www.omdbapi.com", trKey("Scores on cards and title pages.")),
            Credit("RPDB", "https://ratingposterdb.com", trKey("Posters with scores on them.")),
            Credit("MDBList", "https://mdblist.com", trKey("Scores and lists people keep.")),
            Credit("TVmaze", "https://www.tvmaze.com", trKey("Air dates of series.")),
            Credit("IMDb", "https://www.imdb.com", trKey("Scores on cards and title pages.")),
            Credit("Rotten Tomatoes", "https://www.rottentomatoes.com", trKey("Scores on cards and title pages.")),
            Credit("Metacritic", "https://www.metacritic.com", trKey("Scores on cards and title pages.")),
            Credit("Wikidata", "https://www.wikidata.org", trKey("Prizes films and series have won.")),
        ),
    ),
    CreditShelf(
        trKey("Trackers"), null,
        listOf(
            Credit("Trakt", "https://trakt.tv", trKey("Watch history and watchlists.")),
            Credit("Simkl", "https://simkl.com", trKey("Watch history and watchlists.")),
            Credit("AniList", "https://anilist.co", trKey("Anime lists and progress.")),
            Credit("MyAnimeList", "https://myanimelist.net", trKey("Anime lists and progress.")),
            Credit("Letterboxd", "https://letterboxd.com", trKey("Film diary and watchlist.")),
            Credit("Stremboxd", "https://stremboxd.com", trKey("Film diary and watchlist.")),
            Credit("PublicMetaDB", "https://publicmetadb.com", trKey("Watch history and watchlists.")),
        ),
    ),
    CreditShelf(
        trKey("Subtitles"), null,
        listOf(
            Credit("OpenSubtitles", "https://www.opensubtitles.com", trKey("Subtitle search and download.")),
            Credit("SUBDL", "https://subdl.com", trKey("Subtitle search and download.")),
            Credit("Subsource", "https://subsource.net", trKey("Subtitle search and download.")),
            Credit("Gestdown", "https://www.gestdown.info", trKey("Subtitle search and download.")),
            Credit("Podnapisi", "https://www.podnapisi.net", trKey("Subtitle search and download.")),
            Credit("Wyzie", "https://wyzie.ru", trKey("Subtitle search and download.")),
        ),
    ),
    CreditShelf(
        trKey("Intro and credits skipping"), null,
        listOf(
            Credit("AniSkip", "https://aniskip.com", trKey("When openings and endings of anime start and stop.")),
            Credit("TheIntroDB", "https://theintrodb.org", trKey("When intros and credits of films and series start and stop.")),
            Credit("IntroDB", "https://introdb.app", trKey("Intro, recap and credits timings for television.")),
            Credit("SkipDB", "https://skipdb.tv", trKey("Intro, recap, credits and preview timings.")),
        ),
    ),
    CreditShelf(
        trKey("Debrid"), null,
        listOf(
            Credit("Real-Debrid", "https://real-debrid.com", trKey("Cached source resolution and direct download links.")),
            Credit("Premiumize", "https://www.premiumize.me", trKey("Cached source resolution and cloud library access.")),
            Credit("AllDebrid", "https://alldebrid.com", trKey("Cached source resolution and direct download links.")),
            Credit("TorBox", "https://torbox.app", trKey("Cached source resolution and cloud library access.")),
            Credit("Debrid-Link", "https://debrid-link.com", trKey("Cached source resolution and direct download links.")),
        ),
    ),
    CreditShelf(
        trKey("Addons"), null,
        listOf(
            Credit("Stremio", "https://www.stremio.com", trKey("The open addon protocol Harbor speaks.")),
            Credit("AIOStreams", "https://github.com/Viren070/AIOStreams", trKey("Many sources in one addon.")),
        ),
    ),
    CreditShelf(
        trKey("Services"), null,
        listOf(
            Credit("Cloudflare", "https://www.cloudflare.com", trKey("Carries traffic to services Harbor uses.")),
        ),
    ),
)

/** Sentences their owners ask for as they are. */
internal val askedCredits: Map<String, String> = mapOf(
    "The Movie Database" to "This product uses the TMDB API but is not endorsed or certified by TMDB.",
    "TheTVDB" to "Metadata provided by TheTVDB. Please consider adding missing information or subscribing.",
)
