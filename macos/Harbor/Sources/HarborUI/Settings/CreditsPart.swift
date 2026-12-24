import AppKit
import HarborKit
import SwiftUI
import UniformTypeIdentifiers

/// Settings › Licenses & attribution (licenses-panel.tsx): what this app is distributed under, the
/// texts themselves, and whose services and work it stands on.
struct LicencesPart: View {
    let model: AppModel

    struct LicenceText: Identifiable, Hashable {
        let file: String, title: String
        var about: String?
        var id: String { file }
        var url: URL? { Bundle.main.url(forResource: file, withExtension: "txt", subdirectory: "licenses") }
    }

    static let texts: [LicenceText] = [
        .init(file: "GPL-3.0-or-later", title: "GNU General Public License v3.0", about: trKey("The terms the Mac app is distributed under, as it includes mpv, FFmpeg and other GPL software.")),
        .init(file: "THIRD-PARTY-NOTICES", title: trKey("Mac app notices"), about: trKey("Every component in this build, with its version, its notices and where to get the source.")),
        .init(file: "Harbor", title: "Harbor, MIT License", about: trKey("The licence Harbor itself is released under.")),
        .init(file: "MIT", title: "MIT License", about: trKey("Used by several components of this app.")),
        .init(file: "Apache-2.0", title: "Apache License 2.0", about: trKey("Used by librqbit and other components of this app.")),
        .init(file: "GPL-2.0-or-later", title: "GNU General Public License v2.0", about: trKey("Applies to mpv and FFmpeg as they are built here.")),
        .init(file: "LGPL-2.1-or-later", title: "GNU Lesser General Public License v2.1", about: trKey("Applies to parts of FFmpeg and mpv.")),
        .init(file: "BSD-3-Clause", title: "BSD 3-Clause License", about: trKey("Used by several components of this app.")),
        .init(file: "BSD-2-Clause", title: "BSD 2-Clause License", about: trKey("Used by several components of this app.")),
        .init(file: "ISC", title: "ISC License", about: trKey("Used by several components of this app.")),
        .init(file: "settings-artwork", title: trKey("Preview artwork"), about: trKey("Where the film stills and posters in Settings come from.")),
    ]

    static let repo = "https://github.com/Xhadou/Harbor"
    static let terms = "\(repo)/blob/HEAD/TERMS.md", privacy = "\(repo)/blob/HEAD/PRIVACY.md"

    var body: some View {
        VStack(alignment: .leading, spacing: 34) {
            VStack(alignment: .leading, spacing: 12) {
                SettingHeading(title: "Harbor \(AppModel.version)",
                               subtitle: tr("This app includes GPL software, so it is distributed under the GNU GPL, version 3 or later, with no warranty. Harbor's own code is under the MIT License."))
                SettingLines {
                    WebLine(id: "source", title: tr("Source code for this version"), page: "\(Self.repo)/releases/tag/v\(AppModel.version)") {}
                    WebLine(id: "terms", title: tr("Terms of Use"), page: Self.terms) {}
                    WebLine(id: "privacy", title: tr("Privacy Policy"), page: Self.privacy) {}
                }
            }
            let there = Self.texts.filter { $0.url != nil }
            if !there.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    SettingHeading(title: tr("Licence texts"), subtitle: tr("The full text of every licence covering software distributed with Harbor. Select any entry to save a copy."))
                    SettingLines {
                        ForEach(there) { t in
                            SettingLine(id: "licence.\(t.file)", title: tr(t.title), desc: t.about.map { tr($0) }, press: { save(t) }) {
                                Button(tr("Save")) { save(t) }.buttonStyle(.setting)
                            }
                        }
                    }
                }
            }
            VStack(alignment: .leading, spacing: 12) {
                SettingHeading(title: tr("Independence"))
                ForEach([
                    trKey("Harbor is an independent client. It is not affiliated with, endorsed by, or sponsored by Stremio, or by any company, addon author, or trademark holder referenced in this application. All trademarks are the property of their respective owners."),
                    trKey("Harbor hosts no media and indexes no media. The sources and addons available to you are the ones you choose to configure, and their use is subject to the laws of your jurisdiction and the terms of the services concerned."),
                ], id: \.self) {
                    Text(tr($0)).font(.system(size: 13)).foregroundStyle(Theme.inkMuted).lineSpacing(3).frame(maxWidth: 640, alignment: .leading).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func place(_ name: String) async -> URL? {
        if let dev = model.environment["HARBOR_DEV_BACKUP"] { return URL(filePath: dev) }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name
        panel.allowedContentTypes = [.plainText]
        return await panel.begin() == .OK ? panel.url : nil
    }

    private func save(_ t: LicenceText) {
        guard let from = t.url else { return }
        let model = model
        Task {
            guard let to = await place("\(t.file).txt") else { return }
            do {
                try Data(contentsOf: from).write(to: to, options: .atomic)
                model.center.say(tr("Saved"))
            } catch { model.center.say(tr("Could not save the file."), bad: true) }
        }
    }
}

/// Whose data, services and code Harbor uses.
struct CreditsPart: View {
    private struct Credit { let name: String, page: String; var about: String?; var logo: String? }
    private struct Shelf { let title: String; var about: String?; let all: [Credit] }

    private static func one(_ name: String, _ page: String, _ about: String? = nil, _ logo: String? = nil) -> Credit { Credit(name: name, page: page, about: about, logo: logo) }

    private static let scores = trKey("Scores on cards and title pages."), numbers = trKey("Anime titles and episode numbering."), history = trKey("Watch history and watchlists.")
    private static let animeLists = trKey("Anime lists and progress."), diary = trKey("Film diary and watchlist."), subtitles = trKey("Subtitle search and download.")
    private static let recaps = trKey("Intro, recap and credits timings for television."), links = trKey("Cached source resolution and direct download links.")
    private static let cloud = trKey("Cached source resolution and cloud library access."), library = trKey("Playback from your own library."), screens = trKey("Playing on other screens.")
    private static let models = trKey("Models for AI search."), pages = trKey("Reads web pages for AI search.")

    private static let groups: [Shelf] = [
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
    private static let plain: Set<String> = ["anime-flaticon.png", "chromecast.svg", "airplayvideo.svg", "dlna.svg", "opensubtitles.png"]

    private static let tmdb = "The Movie Database", tvdb = "TheTVDB", artist = "Three musketeers"
    /// Sentences their owners ask for as they are.
    private static let asked = [
        tmdb: "This product uses the TMDB API but is not endorsed or certified by TMDB.",
        tvdb: "Metadata provided by TheTVDB. Please consider adding missing information or subscribing.",
        artist: "Anime icon designed by Three musketeers from Flaticon",
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 34) {
            ForEach(Self.groups, id: \.title) { g in
                VStack(alignment: .leading, spacing: 12) {
                    SettingHeading(title: tr(g.title), subtitle: g.about.map { tr($0) })
                    SettingLines {
                        ForEach(g.all, id: \.name) { c in
                            WebLine(id: c.name, title: c.name, desc: Self.asked[c.name] ?? c.about.map { tr($0) }, page: c.page) { mark(c) }
                        }
                    }
                }
            }
        }
    }

    /// Its logo, or its first letter where it has none, so the names stand in one line.
    private func mark(_ c: Credit) -> some View {
        Group {
            if let l = c.logo, let i = BundledArt.image("credits/\(l)") {
                Image(nsImage: i).renderingMode(Self.plain.contains(l) ? .template : .original).resizable().scaledToFit()
                    .clipShape(.rect(cornerRadius: 5)).padding(4)
            } else {
                Text(verbatim: String(c.name.prefix(1))).font(.system(size: 14, weight: .semibold))
            }
        }
        .foregroundStyle(Theme.inkMuted).frame(width: 34, height: 34).background(Theme.fill, in: .rect(cornerRadius: 9)).accessibilityHidden(true)
    }
}

/// A line that opens a page in the browser.
private struct WebLine<Lead: View>: View {
    let id: String
    let title: String
    var desc: String?
    let page: String
    @ViewBuilder var lead: Lead

    var body: some View {
        SettingLine(id: "web.\(id)", title: title, desc: desc, press: { if let url = URL(string: page) { NSWorkspace.shared.open(url) } }) { lead } control: {
            Image(systemName: "arrow.up.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.inkSubtle).flipsForRightToLeftLayoutDirection(true)
        }
    }
}
