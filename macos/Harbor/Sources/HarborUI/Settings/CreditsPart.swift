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
        .init(file: "MIT", title: "MIT License"), .init(file: "Apache-2.0", title: "Apache License 2.0"),
        .init(file: "GPL-2.0-or-later", title: "GNU General Public License v2.0"), .init(file: "LGPL-2.1-or-later", title: "GNU Lesser General Public License v2.1"),
        .init(file: "BSD-3-Clause", title: "BSD 3-Clause License"), .init(file: "BSD-2-Clause", title: "BSD 2-Clause License"), .init(file: "ISC", title: "ISC License"),
    ]

    static let repo = "https://github.com/Xhadou/Harbor"
    static let terms = "\(repo)/blob/HEAD/TERMS.md", privacy = "\(repo)/blob/HEAD/PRIVACY.md"

    var body: some View {
        VStack(alignment: .leading, spacing: 34) {
            VStack(alignment: .leading, spacing: 12) {
                SettingHeading(title: "Harbor \(AppModel.version)",
                               subtitle: tr("This app includes GPL software, so it is distributed under the GNU GPL, version 3 or later, with no warranty. Harbor's own code is under the MIT License."))
                SettingLines {
                    WebLine(id: "source", title: tr("Source code for this version"), page: "\(Self.repo)/releases/tag/v\(AppModel.version)")
                    WebLine(id: "terms", title: tr("Terms of Use"), page: Self.terms)
                    WebLine(id: "privacy", title: tr("Privacy Policy"), page: Self.privacy)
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
    private struct Group { let title: String; var about: String?; let all: [(name: String, page: String)] }

    private static let groups: [Group] = [
        .init(title: trKey("Icons"), about: trKey("Artwork drawn by others and used in Harbor."), all: [(artist, "https://www.flaticon.com/free-icons/anime")]),
        .init(title: trKey("Acknowledgements"), all: [("stremio-addons.net", "https://stremio-addons.net"), ("Crowdin", "https://crowdin.com")]),
        .init(title: trKey("Metadata"), all: [
            (tmdb, "https://www.themoviedb.org"), (tvdb, "https://thetvdb.com"), ("Fanart.tv", "https://fanart.tv"), ("Kitsu", "https://kitsu.io"), ("Jikan", "https://jikan.moe"),
            ("AniZip", "https://ani.zip"), ("OMDb", "https://www.omdbapi.com"), ("RPDB", "https://ratingposterdb.com"), ("MDBList", "https://mdblist.com"),
            ("TVmaze", "https://www.tvmaze.com"), ("IMDb", "https://www.imdb.com"), ("Rotten Tomatoes", "https://www.rottentomatoes.com"), ("Metacritic", "https://www.metacritic.com"),
            ("Wikidata", "https://www.wikidata.org"), ("Common Sense Media", "https://www.commonsensemedia.org"), ("ShotOnWhat", "https://shotonwhat.com"), ("Apple Podcasts", "https://podcasts.apple.com"),
        ]),
        .init(title: trKey("Trackers"), all: [("Trakt", "https://trakt.tv"), ("Simkl", "https://simkl.com"), ("AniList", "https://anilist.co"), ("MyAnimeList", "https://myanimelist.net"),
                                              ("Letterboxd", "https://letterboxd.com"), ("Stremboxd", "https://stremboxd.com"), ("PublicMetaDB", "https://publicmetadb.com")]),
        .init(title: trKey("Subtitles"), all: [("OpenSubtitles", "https://www.opensubtitles.com"), ("SUBDL", "https://subdl.com"), ("Subsource", "https://subsource.net"), ("Gestdown", "https://www.gestdown.info"),
                                                 ("Podnapisi", "https://www.podnapisi.net"), ("Wyzie", "https://wyzie.ru")]),
        .init(title: trKey("Intro and credits skipping"), all: [("AniSkip", "https://aniskip.com"), ("TheIntroDB", "https://theintrodb.org"), ("IntroDB", "https://introdb.app"), ("SkipDB", "https://skipdb.tv")]),
        .init(title: trKey("Debrid"), all: [("Real-Debrid", "https://real-debrid.com"), ("Premiumize", "https://www.premiumize.me"), ("AllDebrid", "https://alldebrid.com"),
                                              ("TorBox", "https://torbox.app"), ("Debrid-Link", "https://debrid-link.com")]),
        .init(title: trKey("Media Servers"), all: [("Plex", "https://www.plex.tv"), ("Jellyfin", "https://jellyfin.org"), ("Emby", "https://emby.media")]),
        .init(title: trKey("Casting"), all: [("Google Cast", "https://www.google.com/chromecast"), ("Roku", "https://www.roku.com"), ("AirPlay", "https://www.apple.com/airplay"), ("DLNA", "https://www.dlna.org")]),
        .init(title: trKey("Addons"), all: [("Stremio", "https://www.stremio.com"), ("Easynews", "https://www.easynews.com"), ("AIOStreams", "https://github.com/Viren070/AIOStreams")]),
        .init(title: trKey("AI search"), all: [("OpenRouter", "https://openrouter.ai"), ("Groq", "https://groq.com"), ("Jina", "https://jina.ai"), ("Keenable", "https://keenable.ai")]),
        .init(title: trKey("Services"), all: [("Discord", "https://discord.com"), ("Telegram", "https://telegram.org"), ("Cloudflare", "https://www.cloudflare.com"), ("Google Translate", "https://translate.google.com")]),
        .init(title: trKey("Built on"), all: [("mpv", "https://mpv.io"), ("FFmpeg", "https://ffmpeg.org"), ("librqbit", "https://github.com/ikatson/rqbit"), ("yt-dlp", "https://github.com/yt-dlp/yt-dlp")]),
    ]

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
                            WebLine(id: c.name, title: c.name, desc: Self.asked[c.name], page: c.page)
                        }
                    }
                }
            }
        }
    }
}

/// A line that opens a page in the browser.
private struct WebLine: View {
    let id: String
    let title: String
    var desc: String?
    let page: String

    var body: some View {
        SettingLine(id: "web.\(id)", title: title, desc: desc, press: { if let url = URL(string: page) { NSWorkspace.shared.open(url) } }) {
            Image(systemName: "arrow.up.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.inkSubtle).flipsForRightToLeftLayoutDirection(true)
        }
    }
}
