import HarborKit
import SwiftUI

/// The phone's Settings: the Mac's rows (`SettingsRow`), on pages of their own. What isn't here does nothing on a phone.
@MainActor
enum SettingsCatalog {
    /// "home.rows" is a page inside "home".
    static let pages: [SettingsPage] = [
        one("root", trKey("nav.settings"), "gearshape", []),
        one("profiles", trKey("Profiles"), "person.2", [places("profiles", [trKey("Add profile"), trKey("Kids profile"), trKey("Parent PIN"), trKey("Daily watch time"), trKey("Privileges for secondary profiles")])]),
        one("harbor", trKey("Loaf account"), "person.crop.circle", [places("harbor", [trKey("Active sessions"), trKey("Add a device"), trKey("Set up a TV"), trKey("Recovery key"), trKey("Sign out"), trKey("Delete Loaf account")])]),
        one("stremio", trKey("Import from Stremio"), "square.and.arrow.down", [places("stremio", [trKey("Stremio account")])]),
        one("addons", trKey("Addons"), "puzzlepiece.extension", [places("addons", [trKey("Installed addons"), trKey("Add from URL")])]),
        sources, metadata,
        one("trackers", trKey("Trackers"), "arrow.triangle.2.circlepath", says: { $0.trackersConnected }, [SettingsSection(rows: trackerTabs.map { lead("trackers.\($0.id)", $0.label) })]),
        playback, subtitles, subtitleSources, subtitleLook, languages, home, homeRows, homeServices, homeContinue, titles, scores,
        one("storage", trKey("Storage"), "internaldrive", [places("storage", [trKey("Downloads"), trKey("Delete what I've watched"), trKey("Delete by itself after watching"), trKey("Limit for all downloads"), trKey("Use mobile data"), trKey("Pictures"), trKey("Lists and pages")])]),
        one("usage", trKey("Data usage"), "chart.pie", [places("usage", [trKey("Mobile data limit"), trKey("Mobile data"), trKey("Wi-Fi")])]),
        advanced,
        one("about", trKey("About"), "info.circle", [places("about", [trKey("Version"), trKey("Terms of Use"), trKey("Privacy Policy"), trKey("Acknowledgements")])]),
    ] + trackerTabs.map { SettingsPage(id: "trackers.\($0.id)", label: $0.label, symbol: "", tabs: [$0]) }

    static func page(_ id: String) -> SettingsPage? { pages.first { $0.id == id } }
    static func keyRow(_ field: String) -> KeyRow? { (debridKeys + metadataKeys + subtitleKeys + skipKeys).first { $0.field == field } }
    static func row(_ id: String) -> SettingsRow? { pages.lazy.flatMap(\.tabs).flatMap(\.sections).flatMap(\.rows).first { $0.id == id } }

    private static func one(_ id: String, _ label: String, _ symbol: String, says: (@MainActor (AppModel) -> String?)? = nil, _ sections: [SettingsSection]) -> SettingsPage {
        SettingsPage(id: id, label: label, symbol: symbol, says: says, tabs: [SettingsTab(id: id, label: label, sections: sections)])
    }

    /// A page drawn by a view of its own: only what search finds there.
    private static func places(_ id: String, _ words: [String]) -> SettingsSection {
        SettingsSection(rows: words.enumerated().map { SettingsRow(id: "\(id)#\($0)", label: $1) })
    }

    static func place(_ page: String, _ label: String) -> String {
        Self.page(page)?.tabs.flatMap(\.sections).flatMap(\.rows).first { $0.label == label }?.id ?? "\(page)#\(label)"
    }

    /// The way to another page.
    static func lead(_ page: String, _ label: String, says: (@MainActor (AppModel) -> String?)? = nil, shown: @escaping @MainActor (AppModel) -> Bool = { _ in true }) -> SettingsRow {
        SettingsRow(id: "go.\(page)", label: label, control: .value(page), shown: shown, says: says)
    }

    /// The way to a list of languages in the order they are looked for.
    private static func order(_ field: String, _ label: String, shown: @escaping @MainActor (AppModel) -> Bool = { _ in true }) -> SettingsRow {
        SettingsRow(id: field, label: label, control: .value("order"), shown: shown, says: { m in
            let list = (m.setting(field)?.array ?? []).compactMap(\.text)
            return list.isEmpty ? tr("Not set") : list.map { languageName($0, m) }.formatted(.list(type: .and, width: .narrow).locale(Locale(identifier: m.language)))
        })
    }

    static func languageName(_ l: String, _ m: AppModel) -> String { l == "Original" ? tr("Original") : languageLabel(l, language: m.language) }

    // MARK: Sources

    static let debridKeys = [
        KeyRow(field: "rdKey", label: "Real-Debrid", desc: "", placeholder: trKey("API token")), KeyRow(field: "tbKey", label: "TorBox", desc: "", placeholder: trKey("API key")),
        KeyRow(field: "adKey", label: "AllDebrid", desc: "", placeholder: trKey("API key")), KeyRow(field: "pmKey", label: "Premiumize", desc: "", placeholder: trKey("API key")),
        KeyRow(field: "dlKey", label: "Debrid-Link", desc: "", placeholder: trKey("API key")),
    ]

    private static let sources = one("sources", trKey("Sources"), "server.rack", [
        SettingsSection(title: trKey("Debrid services"), rows: debridKeys.map { SettingsRow(id: $0.field, label: $0.label) }, view: .debridKeys(debridKeys)),
        SettingsSection(title: trKey("Stream safety filter"), rows: [toggle("streamFilterLevel", trKey("Stream safety filter"))], view: .choices("streamFilterLevel", [
            SettingsChoice(value: "strict", label: trKey("Strict"), desc: trKey("Hide suspicious files, mismatched releases, likely camera recordings and trailers. Also check file sizes and season packs.")),
            SettingsChoice(value: "balanced", label: trKey("Balanced"), desc: trKey("Keep the suspicious-file and release checks, but allow more results, including larger files and season packs.")),
            SettingsChoice(value: "off", label: trKey("Off"), desc: trKey("Show all results returned by addons, including releases that do not match or may be suspicious.")),
        ])),
        SettingsSection(title: trKey("Result order"), rows: [toggle("streamSort", trKey("Result order"))], view: .choices("streamSort", [
            SettingsChoice(value: "harbor", label: trKey("Loaf ranking"), desc: trKey("Loaf parses and scores every source and surfaces the best quality first.")),
            SettingsChoice(value: "addon", label: trKey("Addon order"), desc: trKey("Show each addon's results in the order it returned them, grouped by your addon list, as Stremio does.")),
        ])),
        SettingsSection(title: trKey("Languages"), subtitle: trKey("Sources in these languages sort to the top of the picker."), rows: [
            order("preferredLanguages", trKey("Stream ranking")), toggle("requirePreferredLanguage", trKey("Only show streams in my languages")),
        ]),
    ])

    static let metadataKeys = [
        KeyRow(field: "tmdbKey", label: "TMDB", desc: trKey("Trending, Popular, In Theaters, and the per service rails."), placeholder: trKey("v3 API key")),
        KeyRow(field: "omdbKey", label: "OMDb", desc: trKey("Real IMDb and Rotten Tomatoes scores."), placeholder: trKey("8-character key")),
        KeyRow(field: "tvdbKey", label: "TheTVDB", desc: trKey("Episode titles, network info, and the alternate orderings."), placeholder: trKey("subscriber API key")),
        KeyRow(field: "mdblistKey", label: "MDBList", desc: trKey("Letterboxd, Trakt, Metacritic, and audience scores."), placeholder: trKey("mdblist api key")),
        KeyRow(field: "fanartKey", label: "Fanart.tv", desc: trKey("Logos and backdrops where TMDB comes up empty."), placeholder: trKey("personal key")),
        KeyRow(field: "rpdbKey", label: "RPDB", desc: trKey("Paid. Bakes scores into the poster image itself."), placeholder: trKey("rpdb key")),
    ]

    private static let metadata = one("metadata", trKey("Metadata providers"), "key", [
        SettingsSection(subtitle: trKey("A free TMDB key adds more catalogs and artwork. Loaf also works without any key."),
                        rows: metadataKeys.map { SettingsRow(id: $0.field, label: $0.label, desc: $0.desc) }, view: .keys(metadataKeys)),
    ])

    // MARK: Watching

    private static let playback = one("playback", trKey("Playback"), "play.rectangle", [
        SettingsSection(rows: [
            segments("instantPlay", trKey("When you press Play"), trKey("Instant starts the best-ranked stream straight away. Pick a source opens the stream list every time, so you choose the release, quality and provider yourself."),
                     [(true, trKey("Instant")), (false, trKey("Pick a source"))]),
        ]),
        SettingsSection(rows: [
            toggle("resumePlayback", trKey("Resume where you left off")),
            toggle("resumePrompt", trKey("Ask to resume or start over"), shown: { $0.flag("resumePlayback") }),
            toggle("rememberLastStream", trKey("Remember last stream")),
            toggle("seasonSourceLock", trKey("Stay on one source for a season")),
        ]),
        SettingsSection(title: trKey("Up next"), rows: [
            menu("nextEpisodeLeadSec", trKey("Next episode prompt"), nil, [
                (-1, trKey("Auto")), (0, trKey("Off")), (30, trKey("30s")), (45, trKey("45s")), (60, trKey("1 min")), (90, trKey("1.5 min")), (120, trKey("2 min")),
            ]),
            toggle("autoPlayNextEpisode", trKey("Auto-play next episode")),
            toggle("stillWatching", trKey("Ask if you're still watching"), shown: { $0.flag("autoPlayNextEpisode") }),
            menu("stillWatchingAfter", trKey("Still watching check-in"), nil, [(2, trKey("After 2")), (3, trKey("After 3")), (4, trKey("After 4")), (5, trKey("After 5"))],
                 shown: { $0.flag("autoPlayNextEpisode") && $0.flag("stillWatching") }),
            toggle("keepSourceNextEpisode", trKey("Keep same source on next episode")),
        ]),
        SettingsSection(title: trKey("Skip intros & credits"), rows: [
            toggle("showSkipButton", trKey("Show the Skip button")),
            menu("skipButtonHideSec", trKey("Auto-hide the Skip button after"), nil, [(0, trKey("Off")), (5, trKey("5s")), (10, trKey("10s")), (15, trKey("15s")), (30, trKey("30s"))], shown: { $0.flag("showSkipButton") }),
            toggle("autoSkipIntro", trKey("Auto-skip intros")), toggle("autoSkipRecap", trKey("Auto-skip recaps")), toggle("autoSkipOutro", trKey("Auto-skip credit outros")),
        ]),
        SettingsSection(rows: skipKeys.map { SettingsRow(id: $0.field, label: $0.label) }, view: .keys(skipKeys)),
        SettingsSection(title: trKey("Seek step"), rows: [jump("seekBackStepSec", trKey("Back")), jump("seekForwardStepSec", trKey("Forward"))]),
        SettingsSection(rows: [toggle("seekPreviewEnabled", trKey("Show pictures over the timeline"),
                                      trKey("The film where your finger is. On mobile data they are only loaded while you move along it."))]),
        SettingsSection(title: trKey("Audio"), rows: [
            menu("audioProfile", trKey("Sound profile"), nil, [
                ("off", trKey("Flat")), ("bass", trKey("Bass boost")), ("voice", trKey("Vocal clarity")), ("bass-reduce", trKey("Less bass")), ("night", trKey("Night mode")),
            ]),
            toggle("audioNormalize", trKey("Normalize loudness"), trKey("Evens out quiet dialogue and loud action scenes with a dynamic normalizer.")),
        ]),
        SettingsSection(title: trKey("Picture"), rows: [toggle("showQualityInfo", trKey("Show stream quality under the title"), trKey("See the resolution, HDR format and audio while you watch."))]),
    ])

    static let skipKeys = [
        KeyRow(field: "theIntroDbKey", label: trKey("TheIntroDB · intro and credits timing"), desc: "theintrodb.org", placeholder: trKey("Paste your TheIntroDB API key")),
    ]

    private static func jump(_ id: String, _ label: String) -> SettingsRow { SettingsRow(id: id, label: label, control: .menu { _ in [5, 10, 15, 30, 60, 90].map(seconds) }) }

    // MARK: Subtitles

    private static let subtitles = one("subtitles", trKey("Subtitles"), "captions.bubble", [
        SettingsSection(rows: [
            order("preferredSubLangs", trKey("Subtitle languages")),
            toggle("subtitlesOffByDefault", trKey("Start with subtitles off")),
        ]),
        SettingsSection(rows: [lead("subtitles.look", trKey("Subtitle style")), lead("subtitles.sources", trKey("Subtitle sources"))]),
        SettingsSection(title: trKey("Choosing a track"), rows: [
            toggle("preferEmbeddedSubs", trKey("Prefer embedded subtitles"), trKey("Keep the subtitle track included in the video file instead of switching to a downloaded one.")),
            toggle("subtitleAutoUpgrade", trKey("Upgrade subtitles when better ones load"), trKey("Switch to a better language match if it arrives after playback starts. Leave off to keep the current track.")),
            toggle("forcedSubsWhenNativeAudio", trKey("Forced subs with native audio")),
            toggle("subHideSdh", trKey("Hide sound effects and speaker names")),
            toggle("subShowInPip", trKey("Show subtitles in Picture-in-Picture")),
        ]),
        SettingsSection(title: trKey("Dual subtitles"), subtitle: trKey("Show two subtitle languages at once. Useful for learning a language or watching together."), rows: [
            SettingsRow(id: "secondarySubLang", label: trKey("Second subtitle language"), control: .pick(trKey("Search languages")) { m in
                [.init(value: "", label: tr("Off"))] + settingsLanguages.map { .init(value: $0, label: languageLabel($0, language: m.language), mark: Flags.language($0)) }
            }),
            menu("subSecondaryPlacement", trKey("Where it shows"), nil, [("top", trKey("Top of the screen")), ("bottom", trKey("Above the main line"))], shown: twice),
            slider("subSecondaryScale", trKey("Second line size"), nil, 0.4...1.4, step: 0.05, unit: .percent, shown: twice),
        ]),
    ])
    private static let twice: @MainActor (AppModel) -> Bool = { !($0.setting("secondarySubLang")?.string ?? "").isEmpty }

    static let subtitleKeys = [
        KeyRow(field: "opensubtitlesApiKey", label: trKey("OpenSubtitles API key"), desc: trKey("Searching works without a key. Adding one lets Loaf line subtitles up with the audio on its own."), placeholder: trKey("Paste your OpenSubtitles API key"),
               page: (trKey("Get a free key at opensubtitles.com"), "https://www.opensubtitles.com/consumers")),
        KeyRow(field: "subdlApiKey", label: trKey("SUBDL API key"), desc: trKey("SUBDL returns nothing until a key is saved here."), placeholder: trKey("Paste your SUBDL API key"), page: (trKey("Get a free key at subdl.com"), "https://subdl.com/panel/api")),
        KeyRow(field: "subsourceApiKey", label: trKey("Subsource API key"), desc: trKey("Subsource returns nothing until a key is saved here."), placeholder: trKey("Paste your Subsource API key"), page: (trKey("Get your key at subsource.net"), "https://subsource.net")),
    ]

    private static func provider(_ id: String, _ label: String, _ desc: String? = nil) -> SettingsRow {
        SettingsRow(id: "subProvidersEnabled.\(id)", label: label, desc: desc,
                    get: { .bool($0.setting("subProvidersEnabled")?.object?[id]?.looseBool ?? ["opensubtitles", "addons"].contains(id)) },
                    set: { m, v in
                        var all = m.setting("subProvidersEnabled")?.object ?? .init()
                        all[id] = v
                        m.change("subProvidersEnabled", .object(all))
                    })
    }

    private static let subtitleSources = one("subtitles.sources", trKey("Subtitle sources"), "", [
        SettingsSection(rows: [
            provider("opensubtitles", "OpenSubtitles"), provider("wyzie", "Wyzie", trKey("A fast community subtitle index. Off by default; turn it on for extra coverage on newer or niche releases.")),
            provider("addons", trKey("Subtitle addons"), trKey("Any subtitle addons you have installed are searched here too.")),
        ]),
        SettingsSection(title: trKey("Needs an API key"), rows: [provider("subdl", "SUBDL"), provider("subsource", "Subsource")]),
        SettingsSection(rows: subtitleKeys.map { SettingsRow(id: $0.field, label: $0.label) }, view: .keys(subtitleKeys)),
    ])

    private static func look(_ s: String) -> @MainActor (AppModel) -> Bool { { ($0.setting("subStyle")?.string ?? "shadow") == s } }
    private static let assSays = [
        "no": trKey("Styled (ASS) subs keep their own font, color, and size. Truest to the release, but the size can vary a lot between files."),
        "scale": trKey("Auto-adjusts styled (ASS) subtitles so dialogue stays the same size across files, while keeping their colors, fonts, and sign placement."),
        "font": trKey("Keeps the file's colors, size, and sign placement, but swaps in your font."),
        "force": trKey("Force your size, font, and color onto styled subs so every file looks consistent. Best for Arabic or subs showing boxes."),
    ]

    private static let subtitleLook = one("subtitles.look", trKey("Subtitle style"), "", [
        SettingsSection(rows: [SettingsRow(id: "look#preview", label: trKey("Preview"))], view: .subtitlePreview),
        SettingsSection(rows: [
            slider("subFontSize", trKey("Subtitle font size"), nil, 16...120, step: 1),
            toggle("subBold", trKey("Bold text")),
            menu("subAlignX", trKey("Alignment"), nil, [("left", trKey("Left")), ("center", trKey("Center")), ("right", trKey("Right"))]),
            slider("subMarginY", trKey("Distance from bottom"), nil, 0...100, step: 1),
            toggle("subLiftAboveControls", trKey("Move subtitles above player controls")),
        ]),
        SettingsSection(rows: [
            menu("subStyle", trKey("Background"), nil, [("shadow", trKey("Drop shadow")), ("outline", trKey("Outline")), ("box", trKey("Black bar"))]),
            slider("subBoxOpacity", trKey("Background opacity"), nil, 0.2...1, step: 0.05, unit: .percent, shown: look("box")),
            SettingsRow(id: "subBoxColor", label: trKey("Box color"), control: .color, shown: look("box")),
            slider("subBorderSize", trKey("Outline thickness"), nil, 1...6, step: 0.5, shown: look("outline")),
            SettingsRow(id: "subFontColor", label: trKey("Text color"), control: .color), SettingsRow(id: "subBorderColor", label: trKey("Outline color"), control: .color),
            slider("subOpacity", trKey("Opacity"), nil, 0.2...1, step: 0.05, unit: .percent),
        ]),
        SettingsSection(rows: [
            SettingsRow(id: "subAssOverride", label: trKey("Styled (ASS) subtitles"), control: .menu { _ in
                [("no", trKey("Keep the file's look")), ("scale", trKey("Match my size")), ("font", trKey("Change font only")), ("force", trKey("Use my style"))].map { SettingsOption(value: $0.0, label: $0.1) }
            }, get: { m in m.setting("subAssOverride") == "strip" ? "force" : .string(SubtitleLook(settings: m.settings).own) },
                set: { m, v in m.change(["subAssOverride": v, "subAssNormalizeSize": false]) },
                says: { m in assSays[m.setting("subAssOverride") == "strip" ? "force" : SubtitleLook(settings: m.settings).own].map { tr($0) } }),
        ]),
        SettingsSection(rows: [SettingsRow(id: "look#reset", label: trKey("Reset subtitle style to defaults"), control: .button(trKey("Reset subtitle style to defaults")) { m in
            m.change(Dictionary(uniqueKeysWithValues: lookFields.map { ($0, macDefaultSettings[$0]) }))
        })]),
    ])
    static let lookFields = ["subFontSize", "subBold", "subAlignX", "subMarginY", "subStyle", "subBoxOpacity", "subBoxColor", "subBorderSize", "subFontColor", "subBorderColor", "subOpacity", "subAssOverride", "subAssNormalizeSize"]

    // MARK: Languages

    private static let hasTmdb: @MainActor (AppModel) -> Bool = { $0.browse?.hasKey == true }

    private static let languages = one("languages", trKey("Languages"), "globe", [
        SettingsSection(rows: [
            SettingsRow(id: "uiLanguage", label: trKey("Display language"), control: .pick(trKey("Search languages")) { _ in Words.languages.map { .init(value: $0.code, label: $0.nativeLabel) } }, get: { .string($0.language) }),
        ] + regionSection.rows.map { r in var r = r; r.desc = nil; r.shown = hasTmdb; return r }),
        titleLanguageSection,
        SettingsSection(rows: animeNamesSection.rows.map { r in var r = r; r.desc = nil; return r }),
        SettingsSection(subtitle: trKey("When a release ships multiple audio tracks, Loaf selects the first match from this list."), rows: [order("preferredAudioLangs", trKey("Audio languages"))]),
        SettingsSection(subtitle: trKey("Posters, logos, and title art load in the first available language from this list. \"Original\" uses the title's own language. Needs a TMDB key."),
                        rows: [order("tmdbImageLangs", trKey("Artwork"))], shown: hasTmdb),
    ])
    /// The lists that can ask for a title's own language.
    static let ordersOriginal: Set<String> = ["preferredAudioLangs", "tmdbImageLangs"]

    // MARK: Home

    private static let home = one("home", trKey("Home"), "house", [
        SettingsSection(title: trKey("Home hero"), rows: heroSection.rows.map { r in var r = r; r.desc = nil; return r }, shown: { $0.setting("homeMode")?.string != "classic" }),
        SettingsSection(rows: [
            lead("home.rows", trKey("Rows")), lead("home.continue", trKey("Continue Watching")), lead("home.services", trKey("Streaming catalogs"), shown: hasTmdb),
            SettingsRow(id: "homeLanguages", label: trKey("Home catalogs"), control: .value("homeLanguages"), shown: hasTmdb, says: { m in
                let n = (m.setting("homeLanguages")?.array ?? []).count
                return n == 0 ? tr("All") : "\(n)"
            }),
            toggle("homeNewEpisodes", trKey("New Episodes row")),
            toggle("homeShowAllAddonRows", trKey("Show every addon row"), trKey("By default, addon rails that duplicate the built-in ones (Trending, Popular, Top Rated, etc.) are merged so you don't see the same row twice. Turn this on to show every one, duplicates and all.")),
        ]),
        SettingsSection(title: trKey("Titles"), rows: [
            toggle("showWatchedBadge", trKey("Watched badge")),
            toggle("hideWatchedInCatalogs", trKey("Hide watched titles in catalogs")), toggle("hideUnreleased", trKey("Hide unreleased titles")),
        ]),
        homeStyle,
    ])

    private static let homeStyle = SettingsSection(title: trKey("Home style"), rows: [toggle("homeMode", trKey("Home style"))], view: .choices("homeMode", [
        SettingsChoice(value: "harbor", label: trKey("Loaf curated"), desc: trKey("The big picture, Top 10, trending titles and a row for each service. Your addons' lists come below, without repeats.")),
        SettingsChoice(value: "classic", label: trKey("Classic Stremio"), desc: trKey("Continue Watching, then your installed addons. Every catalog renders as its own row, install order, no dedup, no hero.")),
    ]))

    private static let homeRows = one("home.rows", trKey("Rows"), "", [SettingsSection(rows: [SettingsRow(id: "rows#", label: trKey("Hide row"))], view: .homeRows)])
    private static let homeServices = one("home.services", trKey("Streaming catalogs"), "", [
        SettingsSection(subtitle: trKey("Top titles per service. Toggle off the ones you don't pay for."), rows: [toggle("streaming", trKey("Streaming catalogs"))], view: .streamingCatalogs),
    ])

    private static let homeContinue = one("home.continue", trKey("Continue Watching"), "", [
        SettingsSection(rows: brief(continueRows.rows, keep: ["cwPerProfile"])),
        SettingsSection(title: trKey("Continue Watching sources"), rows: brief(continueSources.rows, keep: ["cwClearProviderProgress"])),
        SettingsSection(rows: [toggle("cwPreferEpisodeStill", trKey("Prefer episode still artwork"))]),
    ])

    /// Without the words under the names, except where a name alone doesn't say it.
    private static func brief(_ rows: [SettingsRow], keep: Set<String>) -> [SettingsRow] { rows.map { r in var r = r; if !keep.contains(r.id) { r.desc = nil }; return r } }

    // MARK: Title pages

    private static let titles = one("titles", trKey("Title pages"), "rectangle.portrait", [
        SettingsSection(rows: [lead("titles.scores", trKey("Scores"))]),
        SettingsSection(title: trKey("Spoilers"), rows: [
            toggle("hideSpoilers", trKey("Blur spoilers")),
            toggle("spoilerHideThumbnails", trKey("Blur thumbnails"), shown: { $0.flag("hideSpoilers") }), toggle("spoilerHideTitles", trKey("Blur titles"), shown: { $0.flag("hideSpoilers") }),
            toggle("spoilerHideDescriptions", trKey("Blur descriptions"), shown: { $0.flag("hideSpoilers") }), toggle("blurEpisodes", trKey("Blur episode images on detail page"), shown: { $0.flag("hideSpoilers") }),
            toggle("spoilerSkipNext", trKey("Keep the next episode visible"), shown: { $0.flag("hideSpoilers") }),
        ]),
        SettingsSection(title: trKey("Episodes"), rows: [
            toggle("showEpisodeRating", trKey("Show IMDb rating on episodes")), toggle("showEpisodeDescription", trKey("Show episode description")),
            toggle("hdEpisodeImages", trKey("High-quality episode images")), toggle("episodeArcGroups", trKey("Group episodes by story arc"), shown: hasTmdb),
        ]),
        SettingsSection(title: trKey("Comments"), rows: [toggle("showTraktComments", trKey("Show comments on detail pages")), toggle("blurComments", trKey("Blur comments and reviews by default"))]),
        SettingsSection(rows: [toggle("showAnilistComments", trKey("Show AniList comments")), toggle("anilistBlurComments", trKey("Blur comments by default"), shown: { $0.flag("showAnilistComments") })]),
    ])

    private static let scores = one("titles.scores", trKey("Scores"), "", [
        SettingsSection(subtitle: trKey("A title's page shows two of these: IMDb and Rotten Tomatoes, or the next best it has. An anime's page shows three, MyAnimeList first."), rows:
            [TitleScore.Source.imdb, .rt, .audience, .metacritic, .letterboxd, .tmdb, .trakt, .simkl, .mdblist, .mal].map { score($0) }),
    ])

    /// Whoever turns one on wants to see it, also where they were all hidden once: the others then stay hidden.
    private static func score(_ s: TitleScore.Source) -> SettingsRow {
        SettingsRow(id: s.pageField, label: s == .audience ? trKey("Rotten Tomatoes Audience") : s.shown, get: { .bool($0.setting("showDetailRatings")?.looseBool != false && $0.setting(s.pageField)?.looseBool != false) }, set: { m, v in
            var all: [String: JSON?] = [:]
            if m.setting("showDetailRatings")?.looseBool == false { for o in TitleScore.Source.allCases { all[o.pageField] = false } }
            all[s.pageField] = v
            all["showDetailRatings"] = true
            m.change(all)
        })
    }

    // MARK: Advanced

    private static let advanced = one("advanced", trKey("Advanced"), "gearshape.2", [
        SettingsSection(title: trKey("Streams"), rows: [
            SettingsRow(id: "addonTimeoutSec", label: trKey("Addon wait time"), control: .menu { _ in [15, 30, 45, 60, 90].map(seconds) }),
            toggle("instantPlaybackPreparation", trKey("Instant playback preparation"),
                   trKey("Prepares cached debrid sources while you browse the picker so Play can start sooner. May create or update transfers on your debrid account before you press Play. P2P sources are excluded.")),
            toggle("animePreferImdbStreams", trKey("Prefer IMDb IDs for anime")),
            toggle("autoNextStreamOnStall", trKey("Auto-skip stalled streams"),
                   trKey("If a stream hasn't started playing in time (a dead source or an addon that's down), automatically try the next available stream. Off by default.")),
            SettingsRow(id: "autoNextStreamOnStallSec", label: trKey("How long to wait first"), control: .menu { _ in [10, 20, 30, 45, 60].map(seconds) }, shown: { $0.flag("autoNextStreamOnStall") }),
        ]),
        SettingsSection(title: trKey("Counts as watched"), rows: [point("nonAnimeWatchedThreshold", trKey("Movies and series"), ""), point("animeWatchedThreshold", trKey("Anime series and films"), "")]),
        SettingsSection(title: trKey("Audio"), rows: [
            toggle("mpvDownmixStereo", trKey("Mix surround sound down to stereo")),
            SettingsRow(id: "trackBlockWords", label: trKey("Never auto-select tracks containing"), control: .text(trKey("commentary, descriptive")),
                        get: { .string(($0.setting("trackBlockWords")?.array ?? []).compactMap(\.text).joined(separator: ", ")) },
                        set: { m, v in
                            var seen = Set<String>()
                            m.change("trackBlockWords", .array((v.text ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && seen.insert($0).inserted }.map(JSON.string)))
                        }),
        ]),
        SettingsSection(title: trKey("Episode order"), rows: [
            SettingsRow(id: "episodeOrderProvider", label: trKey("Episode ordering"), control: .segments([SettingsOption(value: "tvdb", label: "TVDB"), SettingsOption(value: "tmdb", label: "TMDB")]),
                        set: { m, v in m.change("tvdbOrderPanel", .bool(v.string == "tvdb")); m.change("episodeOrderProvider", v) }),
        ]),
        SettingsSection(title: trKey("Titles and descriptions"), rows: searchSection.rows + strictSection.rows),
        SettingsSection(title: trKey("Library"), rows: librarySection.rows.map { r in var r = r; r.shown = librarySection.shown; return r } + brief([savedOnly], keep: [])),
        SettingsSection(title: trKey("Discover"), rows: brief(discoverySection.rows, keep: []), shown: hasTmdb),
        SettingsSection(rows: [
            menu("posterQuality", trKey("Picture quality"), nil, [("balanced", trKey("Balanced")), ("high", trKey("High")), ("max", trKey("Maximum"))]),
            SettingsRow(id: "showAdultAddons", label: trKey("Show adult addons"), control: .value("adult")),
        ]),
    ])

    // MARK: Trackers

    static let trackerTabs: [SettingsTab] = [
        SettingsTab(id: "trakt", label: "Trakt", sections: [
            top(.trakt), SettingsSection(rows: [SettingsRow(id: "trakt#export", label: trKey("Export to Trakt")), SettingsRow(id: "trakt#import", label: trKey("Import from Trakt"))], view: .note("mover"), shown: { $0.connected(.trakt) }),
        ], logo: Tracker.trakt.logo, dot: { $0.connected(.trakt) }),
        SettingsTab(id: "simkl", label: "Simkl", sections: [
            top(.simkl),
            SettingsSection(rows: [toggle("simklScrobbleEnabled", trKey("Scrobble to Simkl"))], shown: { $0.connected(.simkl) }),
            SettingsSection(title: trKey("Home"), rows: [
                toggle("simklHomeRailsEnabled", trKey("Show Simkl rails on Home")),
                toggle("simklUpNextRailEnabled", trKey("Show Up Next on Simkl rail"), shown: simklRails), toggle("simklTrendingRailEnabled", trKey("Show Simkl Trending Today rail"), shown: simklRails),
                rail("movies", "plantowatch", trKey("Movies"), trKey("Plan to Watch")), rail("shows", "watching", trKey("TV Shows"), trKey("Watching")), rail("shows", "plantowatch", trKey("TV Shows"), trKey("Plan to Watch")),
                rail("anime", "watching", trKey("Anime"), trKey("Watching")), rail("anime", "plantowatch", trKey("Anime"), trKey("Plan to Watch")),
            ], shown: { $0.connected(.simkl) }),
        ], logo: Tracker.simkl.logo, dot: { $0.connected(.simkl) }),
        SettingsTab(id: "anilist", label: "AniList", sections: [top(.aniList), progress(.aniList, "anilistAutoSync", trKey("Sync watch progress with AniList"), "anilistCountRewatches", trKey("Count AniList rewatches"))],
                    logo: Tracker.aniList.logo, dot: { $0.connected(.aniList) }),
        SettingsTab(id: "mal", label: "MyAnimeList", sections: [top(.mal), progress(.mal, "malAutoSync", trKey("Sync watch progress with MyAnimeList"), "malCountRewatches", trKey("Count MyAnimeList rewatches"))],
                    logo: Tracker.mal.logo, dot: { $0.connected(.mal) }, shown: { $0.offers(.mal) }),
        SettingsTab(id: "letterboxd", label: "Letterboxd", sections: [
            SettingsSection(rows: [SettingsRow(id: "letterboxd#site", label: trKey("Open stremboxd.com")), SettingsRow(id: "letterboxd#address", label: trKey("Your stremboxd.com address"), shown: { !$0.extras.sites.letterboxdOn })], view: .letterboxd),
        ], logo: "services/letterboxd.png", dot: { $0.extras.sites.letterboxdOn }),
        SettingsTab(id: "publicmetadb", label: "PublicMetaDB", sections: [
            SettingsSection(rows: [SettingsRow(id: "publicmetadb#", label: "PublicMetaDB")], view: .note("publicmetadb")),
            SettingsSection(rows: [SettingsRow(id: "publicmetadbScrobbleEnabled", label: trKey("Scrobble playback progress"), get: { .bool($0.setting("publicmetadbScrobbleEnabled")?.bool != false) })],
                            shown: { $0.extras.sites.publicMetaState.connected }),
        ], logo: "services/publicmetadb.svg", dot: { $0.extras.sites.publicMetaState.connected }),
    ]
    private static let simklRails: @MainActor (AppModel) -> Bool = { $0.flag("simklHomeRailsEnabled") }

    private static func top(_ t: Tracker) -> SettingsSection { SettingsSection(rows: [SettingsRow(id: "\(t.name)#", label: t.label)], view: .note(t.name)) }

    /// The second needs the first.
    private static func progress(_ t: Tracker, _ sync: String, _ syncs: String, _ again: String, _ counts: String) -> SettingsSection {
        SettingsSection(subtitle: trKey("Watching an anime you already finished marks it as Rewatching and counts the rewatch, instead of resetting your progress."),
                        rows: [toggle(sync, syncs), toggle(again, counts, shown: { $0.flag(sync) })], shown: { $0.connected(t) })
    }

    /// One of Simkl's lists on Home, kept inside one setting.
    private static func rail(_ kind: String, _ list: String, _ label: String, _ desc: String) -> SettingsRow {
        SettingsRow(id: "simklGranularFilters.\(kind).\(list)", label: label, desc: desc, shown: simklRails, get: { .bool($0.setting("simklGranularFilters")?[kind]?[list]?.looseBool ?? true) }, set: { m, on in
            var all = m.setting("simklGranularFilters")?.object ?? [:], one = all[kind]?.object ?? [:]
            one[list] = on
            all[kind] = .object(one)
            m.change("simklGranularFilters", .object(all))
        })
    }

    /// What Simkl's own settings go back to once it is disconnected.
    static let simklUsual: [String: JSON?] = [
        "useSimklAvatar": false, "simklScrobbleEnabled": true, "simklEnableUserRatings": true, "simklHomeRailsEnabled": false,
        "simklUpNextRailEnabled": false, "simklTrendingRailEnabled": false, "showSimklBadge": true,
        "simklGranularFilters": ["movies": ["plantowatch": true], "shows": ["watching": true, "plantowatch": true], "anime": ["watching": true, "plantowatch": true]],
    ]

    // MARK: Search

    struct Hit: Identifiable {
        let page: SettingsPage
        let row: SettingsRow
        var id: String { "\(page.id)|\(row.id)|\(row.label)" }
    }

    static func hits(_ m: AppModel) -> [Hit] {
        pages.filter { Stop.page($0.id).refused(m) == nil && !Stop.page($0.id).hidden(m) }.flatMap { p in p.tabs.filter { $0.shown(m) }.flatMap(\.sections).filter { $0.shown(m) }.flatMap(\.rows).filter { $0.shown(m) }.map { Hit(page: p, row: $0) } }
    }

    /// By their names and the words the Mac has for them, in the picked language and in English.
    static func search(_ hits: [Hit]) -> SettingsSearch {
        SettingsSearch(hits.map { h in
            SettingsSearch.Entry(label: tr(h.row.label), words: [h.row.label, h.row.desc, h.page.label].compactMap { $0 } + [h.row.desc, h.page.label].compactMap { $0.map { tr($0) } })
        })
    }

    // MARK: The way in

    /// The pages that lead to `page`, by the phone's name for it or by the Mac's, which the shared files ask for.
    static func way(to page: String?, tab: String? = nil) -> [Stop] {
        let id = switch (page ?? "root", tab) {
        case ("streaming", _), ("streamFilters", _): "sources"
        case ("advanced", "metadata"): "metadata"
        case ("account", "stremio"): "stremio"
        case ("account", "addons"): "addons"
        case ("account", "profiles"): "profiles"
        case ("account", _): "harbor"
        case ("appearance", "detail"): "titles"
        case ("appearance", _): "home"
        case (let p, _): p
        }
        guard id != "root", Self.page(id) != nil else { return [] }
        let over = id.split(separator: ".").first.map(String.init) ?? id
        return over == id ? [.page(id)] : [.page(over), .page(id)]
    }
}

extension AppModel {
    /// Why the profile may neither see nor change the addons: they are the primary's, and it wasn't let.
    var addonsRefused: String? { seesStremio ? nil : tr("Addons and their install links are restricted to the primary profile.") }
    /// Whether it may give the account an addon of its own accord, wherever that is offered.
    var mayAddAddons: Bool { canOpenSettings && addonsRefused == nil }
}

/// A page inside Settings.
enum Stop: Hashable {
    case page(String), profile(String), picture(String)
    /// One of a long list, by its row; languages in their order, by their setting.
    case pick(String), order(String), homeLanguages, adult
    case key(String), guide(String)
    case addon(JSON.Object), listed(DirectoryAddon), addonOrder, directory
    case bring(String), heir, credits, licence(String)
    /// Every download by title, one title's, and every title that cost data.
    case savedAll, saved(String), usedMost(UsageBook.Period)

    /// Why the profile may not see it, in the released app's words: the addons it watches from are the primary's, their
    /// addresses with them.
    @MainActor func refused(_ m: AppModel) -> String? {
        switch self {
        case .page("addons"), .addon, .listed, .addonOrder, .directory: m.addonsRefused
        default: nil
        }
    }

    /// Not there at all: a child is neither told what takes room nor what was fetched.
    @MainActor func hidden(_ m: AppModel) -> Bool {
        switch self {
        case .page("storage"), .page("usage"), .savedAll, .saved, .usedMost: !m.extras.usage.mayBeSeen
        default: false
        }
    }
}
