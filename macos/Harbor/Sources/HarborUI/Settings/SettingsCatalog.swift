import AppKit
import HarborKit
import SwiftUI

// Settings' pages, tabs and rows, in the released Mac app's order (mac-pages.ts and its panels). A
// row for something this app can't do yet isn't here; what is stored for it stays as it is.

struct SettingsPage: Identifiable {
    let id: String
    let label: String
    let symbol: String
    /// Behind "More settings".
    var more = false
    /// Said beside the page's name, with a green dot.
    var says: (@MainActor (AppModel) -> String?)?
    let tabs: [SettingsTab]
}

struct SettingsTab: Identifiable {
    let id: String
    let label: String
    let sections: [SettingsSection]
    /// A picture among the bundled ones, before the label.
    var logo: String?
    /// A green dot after it: what the tab is about is connected.
    var dot: @MainActor (AppModel) -> Bool = { _ in false }
    var shown: @MainActor (AppModel) -> Bool = { _ in true }
}

struct SettingsSection {
    var title: String?
    var subtitle: String?
    /// Words that fill the subtitle's gaps, looked up too.
    var filled: [String: String] = [:]
    /// A quiet name over some of a section's rows.
    var group: String?
    var rows: [SettingsRow] = []
    /// Drawn by a view of its own; `rows` are then only what search finds in it.
    var view: SettingsPart?
    var shown: @MainActor (AppModel) -> Bool = { _ in true }
}

/// The parts that aren't plain rows.
enum SettingsPart {
    case you, profiles, harborAccount, stremio, addons, letterboxd
    case appLanguage, homeRows, pageLayouts, streamPriority, streamFilters, subtitlePreview, savedLooks, subtitleFonts
    case dials, mpvOptions, shortcuts, homeServers
    case subtitleSources, subtitleOrder, subtitleSync, communitySync
    case keys([KeyRow])
    case languages(String, original: Bool)
    case homeLanguages, metaSources
    case about
    /// One of a few, each with what it means.
    case choices(String, [SettingsChoice])
    case note(String)
    case shaderPacks([String]), anime4k, torrentEngine, relay
    /// A part drawn beside its rows' own file.
    case made(@MainActor (AppModel) -> AnyView)
    case backup, repair, caches([KeptCache]), licences, credits, plugins, pluginRepos
    case debridKeys([KeyRow]), usenet, streamingCatalogs
    case player(PlayerPart)
}

struct SettingsChoice {
    let value: String
    let label: String
    var desc: String?
    var recommended = false
    /// Said after it, where that is another word.
    var tag: String?
}

struct KeyRow {
    let field: String
    let label: String
    let desc: String
    let placeholder: String
    /// Where one is made, and the words for it.
    var page: (words: String, address: String)?
    /// What taking it out is called, and what is said when it couldn't be saved.
    var clear = "common.remove"
    var failure: String?
}

struct SettingsOption: Hashable {
    let value: JSON
    let label: String
    /// Shown as it is, not looked up.
    var plain = false
    /// In a small box after it, in a menu.
    var tag: String?
}

enum SettingsControl {
    case toggle
    /// Two or three choices side by side.
    case segments([SettingsOption])
    case menu(@MainActor (AppModel) -> [SettingsOption])
    case slider(ClosedRange<Double>, step: Double, unit: SettingsUnit)
    case color
    case text(String)
    /// A folder, by the setting that names it; `usual` is where things go while none is named.
    case folder(usual: (@MainActor () -> String)?)
    case button(String, danger: Bool = false, @MainActor (AppModel) -> Void)
    /// How something stands; nothing to change.
    case value(String)
    /// One of a long list, with a field to look in it by.
    case pick(String, @MainActor (AppModel) -> [PickPill<String>.Option])
}

enum SettingsUnit { case plain, percent, times, wholePercent, points, milliseconds }

struct SettingsRow: Identifiable {
    /// The settings field, or a name of the row's own.
    let id: String
    let label: String
    var desc: String?
    var control: SettingsControl = .toggle
    var shown: @MainActor (AppModel) -> Bool = { _ in true }
    var get: (@MainActor (AppModel) -> JSON?)?
    var set: (@MainActor (AppModel, JSON) -> Void)?
    /// Said in `desc`'s place: what the row stands at. Shown as it is.
    var says: (@MainActor (AppModel) -> String?)?
    /// Seen but not to be changed: another setting has to go first.
    var rests: @MainActor (AppModel) -> Bool = { _ in false }
}

@MainActor
enum SettingsCatalog {
    static func page(_ id: String) -> SettingsPage? { pages.first { $0.id == id } }

    static let pages: [SettingsPage] = [
        general, account, trackers, playback, languages, subtitles, sources, appearance, shortcuts, advanced,
        tuning, shaders, motion, torrents, streamFilters, plugins, storage, playerLayout, badges, awardIconPage, webhooks, relay, bugReport, licences,
    ]

    // MARK: Pieces

    static func toggle(
        _ id: String, _ label: String, _ desc: String? = nil, shown: @escaping @MainActor (AppModel) -> Bool = { _ in true }
    ) -> SettingsRow {
        SettingsRow(id: id, label: label, desc: desc, shown: shown)
    }

    static func segments(
        _ id: String, _ label: String, _ desc: String? = nil, _ options: [(JSON, String)], shown: @escaping @MainActor (AppModel) -> Bool = { _ in true }
    ) -> SettingsRow {
        SettingsRow(id: id, label: label, desc: desc, control: .segments(options.map { SettingsOption(value: $0.0, label: $0.1) }), shown: shown)
    }

    static func menu(
        _ id: String, _ label: String, _ desc: String? = nil, _ options: [(JSON, String)], shown: @escaping @MainActor (AppModel) -> Bool = { _ in true }
    ) -> SettingsRow {
        let list = options.map { SettingsOption(value: $0.0, label: $0.1) }
        return SettingsRow(id: id, label: label, desc: desc, control: .menu { _ in list }, shown: shown)
    }

    /// Seen but not to be changed while `when`, with the reason in its explanation's place.
    static func locked(_ row: SettingsRow, _ why: String, _ when: @escaping @MainActor (AppModel) -> Bool) -> SettingsRow {
        var r = row
        let says = row.says, rests = row.rests
        r.says = { when($0) ? tr(why) : says?($0) }
        r.rests = { when($0) || rests($0) }
        return r
    }

    static func slider(
        _ id: String, _ label: String, _ desc: String? = nil, _ range: ClosedRange<Double>, step: Double, unit: SettingsUnit = .plain,
        shown: @escaping @MainActor (AppModel) -> Bool = { _ in true }
    ) -> SettingsRow {
        SettingsRow(id: id, label: label, desc: desc, control: .slider(range, step: step, unit: unit), shown: shown)
    }

    static func color(_ id: String, _ label: String, _ desc: String, shown: @escaping @MainActor (AppModel) -> Bool = { _ in true }) -> SettingsRow {
        SettingsRow(id: id, label: label, desc: desc, control: .color, shown: shown)
    }

    static func seconds(_ n: Int) -> SettingsOption {
        SettingsOption(value: JSON(n), label: n == 1 ? tr("1 second") : tr("{n} seconds", ["n": n]), plain: true)
    }

    static func step(_ id: String, _ label: String, _ desc: String) -> SettingsRow {
        SettingsRow(id: id, label: label, desc: desc, control: .menu { _ in [1, 3, 5, 10, 15, 30, 60, 90].map(seconds) })
    }

    static func point(_ id: String, _ label: String, _ desc: String) -> SettingsRow {
        SettingsRow(id: id, label: label, desc: desc, control: .menu { _ in
            [SettingsOption(value: .null, label: trKey("Automatic"))]
                + [50, 55, 60, 65, 70, 75, 80, 85, 90, 95, 100].map { SettingsOption(value: JSON($0), label: "\($0)%", plain: true) }
        })
    }

    // MARK: General

    private static let general = SettingsPage(id: "general", label: trKey("General"), symbol: "gearshape", tabs: [
        SettingsTab(id: "playing", label: trKey("Playing"), sections: [
            SettingsSection(group: trKey("Picture in picture"), rows: [pipStyle, pipOnLeave]),
            SettingsSection(title: trKey("Play button behavior"),
                            subtitle: trKey("Choose what happens when you press Play on a title. Pick a source gives you full control over quality and source."), rows: playFrom + [
                segments("instantPlay", trKey("When you press Play"),
                         trKey("Instant starts the best-ranked stream straight away. Pick a source opens the stream list every time, so you choose the release, quality and provider yourself."),
                         [(true, trKey("Instant")), (false, trKey("Pick a source"))]),
                toggle("seasonSourceLock", trKey("Stay on one source for a season"),
                       trKey("For series and anime, keep playing the rest of the season from the release you first picked. Applies whether Play is instant or manual.")),
                toggle("instantPlaybackPreparation", trKey("Instant playback preparation"),
                       trKey("Prepares cached debrid sources while you browse the picker so Play can start sooner. May create or update transfers on your debrid account before you press Play. P2P sources are excluded.")),
                toggle("rememberLastStream", trKey("Remember last stream"),
                       trKey("When you resume something you were watching, replay the exact stream you last used (same addon and source) instead of opening the picker again. Turn off to always choose fresh.")),
            ]),
            SettingsSection(group: trKey("Resume"), rows: [
                toggle("resumePlayback", trKey("Resume where you left off"),
                       trKey("Pick up partly-watched episodes and movies at your saved spot. Anything already watched starts again from the beginning. Turn this off to always start from the beginning, handy if you rewatch shows.")),
                toggle("resumePrompt", trKey("Ask to resume or start over"),
                       trKey("When you hit Play on something you've partly watched, show a prompt to resume from where you left off or start over. Also covers items synced from Stremio or Trakt."),
                       shown: { $0.flag("resumePlayback") }),
            ]),
            SettingsSection(group: trKey("Counts as watched"), rows: [
                point("nonAnimeWatchedThreshold", trKey("Movies and series"),
                      trKey("How much has to play before a title is marked watched and leaves Continue Watching. Trackers follow it too.")),
                point("animeWatchedThreshold", trKey("Anime series and films"), trKey("The same for anime, which often ends early.")),
            ]),
            SettingsSection(group: trKey("Streams"), rows: [
                toggle("autoNextStreamOnStall", trKey("Auto-skip stalled streams"),
                       trKey("If a stream hasn't started playing in time (a dead source or an addon that's down), automatically try the next available stream. Off by default.")),
                SettingsRow(id: "autoNextStreamOnStallSec", label: trKey("How long to wait first"),
                            desc: trKey("Slow addons and P2P sources often need more than 10 seconds to start. Raise this if streams are being skipped before they get a fair chance."),
                            control: .menu { _ in [10, 20, 30, 45, 60].map(seconds) }, shown: { $0.flag("autoNextStreamOnStall") }),
                toggle("keepSourceNextEpisode", trKey("Keep same source on next episode"),
                       trKey("When auto-playing the next episode, keep the same release/source you were just watching instead of Harbor's top-ranked stream. Falls back to the best stream if that source isn't available.")),
                toggle("torrentFullDownload", trKey("Download the whole file while streaming"),
                       trKey("Downloads the whole torrent into Harbor's stream cache in the background as you watch, even while paused, so big remuxes pre-load. P2P only: debrid and other HTTPS streams stay in memory and are never written to disk. Uses more disk and bandwidth; cleared when you switch or close.")),
            ]),
        ]),
        SettingsTab(id: "upnext", label: trKey("Up next"), sections: [
            SettingsSection(
                rows: [
                    menu("nextEpisodeLeadSec", trKey("Next episode prompt"),
                         trKey("When the Up Next card appears before an episode ends, when the credits' timing isn't known. With a timing, it appears as the credits start."), [
                        (-1, trKey("Auto")), (0, trKey("Off")), (30, trKey("30s")), (45, trKey("45s")), (60, trKey("1 min")), (90, trKey("1.5 min")), (120, trKey("2 min")),
                    ]),
                    toggle("autoPlayNextEpisode", trKey("Auto-play next episode"),
                           trKey("When an episode ends, automatically start the next one. Off lets the episode finish and stop.")),
                    toggle("stillWatching", trKey("Ask if you're still watching"),
                           trKey("After several episodes auto-play in a row with no input, pause and check you're still there before continuing. Off by default."),
                           shown: { $0.flag("autoPlayNextEpisode") }),
                    menu("stillWatchingAfter", trKey("Still watching check-in"), trKey("How many episodes auto-play back to back before Harbor pauses to ask."),
                         [(2, trKey("After 2")), (3, trKey("After 3")), (4, trKey("After 4")), (5, trKey("After 5"))],
                         shown: { $0.flag("autoPlayNextEpisode") && $0.flag("stillWatching") }),
                    toggle("queueDrivesNav", trKey("Queue drives Next/Previous"),
                           trKey("After the current show's episodes, Next flows into your queue. Off keeps Next/Previous within the current show only.")),
                ]),
            EndScreenPart.section,
        ]),
        SettingsTab(id: "window", label: trKey("Window"), sections: [
            downloads,
            SettingsSection(title: trKey("Window behavior"), subtitle: trKey("Choose what happens when you close, minimize, or switch away from Harbor."), rows: [
                toggle("trayAlwaysOnTop", trKey("Always on top"), trKey("Keep the Harbor window above other windows.")),
                toggle("pauseMinimized", trKey("Pause when minimized"), trKey("Stop playback when you minimize Harbor to the Dock.")),
                toggle("pauseUnfocused", trKey("Pause when unfocused"), trKey("Stop playback whenever another window takes focus.")),
            ]),
        ]),
    ])

    // MARK: Account

    private static let account = SettingsPage(id: "account", label: trKey("Account"), symbol: "person.crop.circle", tabs: [
        SettingsTab(id: "you", label: trKey("You"), sections: [
            SettingsSection(title: trKey("Your profile"), subtitle: trKey("Your avatar and name across Harbor."), rows: [
                toggle("you", trKey("Display name")), toggle("you", trKey("Choose an avatar")), toggle("you", trKey("Your color")),
                toggle("you", trKey("Settings for this profile")), toggle("you", trKey("PIN")),
            ], view: .you),
        ]),
        SettingsTab(id: "profiles", label: trKey("Profiles"), sections: [
            SettingsSection(title: trKey("Profiles"),
                            subtitle: trKey("Create profiles for the people who use Harbor. Each can have its own appearance, settings, and PIN."), rows: [
                toggle("profiles", trKey("Add profile")), toggle("profiles", trKey("Kids profile")), toggle("profiles", trKey("Lock sidebar tabs")),
                toggle("profiles", trKey("Parent PIN")), toggle("profiles", trKey("Daily watch time")), toggle("profiles", trKey("Privileges for secondary profiles")),
            ], view: .profiles),
            librarySection,
            startupSection,
        ]),
        SettingsTab(id: "harbor", label: trKey("Harbor account"), sections: [
            SettingsSection(rows: [
                toggle("harbor", trKey("Active sessions")), toggle("harbor", trKey("Add a device")), toggle("harbor", trKey("Recovery key")),
                toggle("harbor", trKey("Sign out")), toggle("harbor", trKey("Delete Harbor account")),
            ], view: .harborAccount),
        ]),
        SettingsTab(id: "stremio", label: trKey("Stremio"), sections: [
            SettingsSection(title: trKey("Stremio account"), subtitle: trKey("Library, watch progress, and addon collection sync from this account."),
                            rows: [toggle("stremio", trKey("Stremio account"))], view: .stremio),
            SettingsSection(rows: [
                toggle("stremioDeeplinkInstall", trKey("Catch stremio:// install links inside Harbor")),
            ], shown: { $0.seesStremio }),
            SettingsSection(title: trKey("Addons"), rows: [toggle("addons", trKey("Addons")), toggle("addons", trKey("Add from URL"))], view: .addons,
                            shown: { $0.seesStremio }),
        ]),
    ])

    // MARK: Playback

    private static let playback = SettingsPage(id: "playback", label: trKey("Playback"), symbol: "play.rectangle", tabs: [
        engine,
        SettingsTab(id: "sound", label: trKey("Sound"), sections: [
            SettingsSection(title: trKey("Audio"), rows: [
                toggle("audioNormalize", trKey("Normalize loudness"), trKey("Evens out quiet dialogue and loud action scenes with a dynamic normalizer.")),
                toggle("mpvDownmixStereo", trKey("Mix surround sound down to stereo"),
                       trKey("Turn on if you watch on a laptop or headphones and dialogue feels too quiet next to the effects. Leave off if you have a real surround setup or a soundbar.")),
                menu("audioProfile", trKey("Sound profile"),
                     trKey("Night mode gently compresses loud moments for late-night watching. Profiles take effect when the next track loads and stack with the normalizer."), [
                    ("off", trKey("Flat")), ("bass", trKey("Bass boost")), ("voice", trKey("Vocal clarity")), ("bass-reduce", trKey("Less bass")), ("night", trKey("Night mode")),
                ]),
                SettingsRow(id: "volumeBoostMax", label: trKey("Maximum volume boost"),
                            desc: trKey("How far you can boost past 100 percent on the volume bar. Higher settings can get very loud."),
                            control: .menu { _ in
                                [("1", "100%"), ("1.5", "150%"), ("2", "200%"), ("3", "300%"), ("4", "400%"), ("6", "600%")]
                                    .map { SettingsOption(value: .number($0.0), label: $0.1, plain: true) }
                            }),
                SettingsRow(id: "audioDevice", label: trKey("Output device"),
                            desc: trKey("Send audio to specific speakers, headphones or a receiver. System default follows your system's audio output."), control: .menu { model in
                    let all = AudioOutputs.all(), now = model.setting("audioDevice")?.text ?? ""
                    // One that is unplugged now stays the choice, by the name it was picked under.
                    let gone = now.isEmpty || all.contains { $0.id == now } ? [] : [SettingsOption(value: .string(now), label: AudioOutputs.name(of: now), plain: true)]
                    return [SettingsOption(value: "", label: trKey("System default"))] + all.map { SettingsOption(value: .string($0.id), label: $0.name, plain: true) } + gone
                }, set: { model, v in
                    if let id = v.text { AudioOutputs.remember(id) }
                    model.change("audioDevice", v)
                }),
            ]),
        ]),
        SettingsTab(id: "onscreen", label: trKey("On screen"), sections: [
            SettingsSection(title: trKey("Stream quality in player"), rows: [
                toggle("showQualityInfo", trKey("Show stream quality under the title"), trKey("See the resolution, HDR format and audio while you watch.")),
                segments("qualityBadgeStyle", trKey("Quality badge style"), nil, [("bar", trKey("Bar")), ("chips", trKey("Chips"))], shown: { $0.flag("showQualityInfo") }),
            ]),
            fullScreen,
            volumePopUp,
            SettingsSection(title: trKey("Playback controls"), rows: [
                toggle("keyboardPauseShowsControls", trKey("Show controls when pausing with keyboard"),
                       trKey("Turn off to keep the controls hidden when you pause or resume with the keyboard.")),
                sleepInBar,
            ]),
        ]),
        SettingsTab(id: "skipping", label: trKey("Skipping"), sections: [
            SettingsSection(
                title: trKey("Skip intros & credits"),
                subtitle: trKey("Harbor finds intro and credits timing from AniSkip, TheIntroDB, and the file's own chapters, then shows a Skip button at the right moment."),
                rows: [
                    toggle("showSkipButton", trKey("Show the Skip button"),
                           trKey("Show a Skip Intro / Skip Credits button when Harbor detects one. Turn this off to never show it. You can also tap the X on the button to dismiss a wrong one for the rest of the episode.")),
                    toggle("autoSkipIntro", trKey("Auto-skip intros"),
                           trKey("Jump past openings automatically the moment one starts. Seeking back into an intro replays it without skipping again. The Skip button follows the setting above.")),
                    toggle("autoSkipRecap", trKey("Auto-skip recaps"), trKey("Automatically jump past recap segments.")),
                    toggle("autoSkipOutro", trKey("Auto-skip credit outros"), trKey("Automatically skip ending credits and trigger the next episode countdown immediately.")),
                    menu("skipButtonHideSec", trKey("Auto-hide the Skip button after"),
                         trKey("Hides the button on its own after a few seconds so a wrong one doesn't sit there the whole episode."),
                         [(0, trKey("Off")), (5, trKey("5s")), (10, trKey("10s")), (15, trKey("15s")), (30, trKey("30s"))], shown: { $0.flag("showSkipButton") }),
                ]),
            keySection(nil, [
                KeyRow(field: "theIntroDbKey", label: trKey("TheIntroDB · intro and credits timing"), desc: "theintrodb.org", placeholder: trKey("Paste your TheIntroDB API key")),
            ]),
        ]),
        trailerTab,
    ])

    static func keySection(_ title: String?, _ keys: [KeyRow], subtitle: String? = nil) -> SettingsSection {
        SettingsSection(title: title, subtitle: subtitle, rows: keys.map { toggle($0.field, $0.label) }, view: .keys(keys))
    }

    private static func debridSection(_ keys: [KeyRow]) -> SettingsSection {
        SettingsSection(title: trKey("Debrid services"), subtitle: trKey("Real-Debrid, TorBox, AllDebrid, Premiumize, Debrid-Link. Cached streams play direct. Keys stay local."),
                        rows: keys.map { toggle($0.field, $0.label) }, view: .debridKeys(keys))
    }

    // MARK: Languages

    private static let languages = SettingsPage(id: "languages", label: trKey("Languages"), symbol: "globe", tabs: [
        SettingsTab(id: "app", label: trKey("Harbor"), sections: [
            regionSection,
            SettingsSection(title: trKey("Display language"),
                            subtitle: trKey("The language of Harbor's menus, buttons, and labels. Audio, subtitles, and title information have their own language settings."),
                            rows: [toggle("uiLanguage", trKey("Display language"))], view: .appLanguage),
            titleLanguageSection,
            animeNamesSection,
            artworkSection,
        ]),
        SettingsTab(id: "audio", label: trKey("Audio"), sections: [
            SettingsSection(title: trKey("Audio languages"), subtitle: trKey("When a release ships multiple audio tracks, Harbor selects the first match from this list."),
                            rows: [toggle("preferredAudioLangs", trKey("Audio languages"))], view: .languages("preferredAudioLangs", original: true)),
            SettingsSection(title: trKey("Skip these tracks"),
                            subtitle: trKey("Applies to both audio and subtitle tracks. You can still pick a skipped track by hand in the player."), rows: [
                SettingsRow(id: "trackBlockWords", label: trKey("Never auto-select tracks containing"), desc: trKey("Tracks whose name contains one of these words are skipped."),
                            control: .text(trKey("commentary, descriptive")),
                            get: { .string(($0.setting("trackBlockWords")?.array ?? []).compactMap(\.text).joined(separator: ", ")) },
                            set: { model, v in
                                var seen = Set<String>()
                                let words = (v.text ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && seen.insert($0).inserted }
                                model.change("trackBlockWords", .array(words.map(JSON.string)))
                            }),
            ]),
        ]),
        SettingsTab(id: "discovery", label: trKey("What you see"), sections: [
            homeLanguagesSection,
            discoverySection,
            SettingsSection(title: trKey("Stream ranking"), subtitle: trKey("Sources in these languages sort to the top of the picker."),
                            rows: [toggle("preferredLanguages", trKey("Stream ranking"))], view: .languages("preferredLanguages", original: false)),
            SettingsSection(rows: [
                toggle("requirePreferredLanguage", trKey("Only show streams in my languages"),
                       trKey("Hides streams with no detected preferred language. Multi-audio releases count as a match.")),
            ]),
            SettingsSection(title: trKey("Help translate Harbor"), rows: [
                SettingsRow(id: "translate", label: trKey("Fill the gaps"),
                            desc: trKey("Harbor was built in English. Multi-language support is partial, so your addons usually catch what Harbor's own filters miss. If you speak another language and want to help, the source is open."),
                            control: .button(trKey("Contribute on GitHub")) { _ in if let u = URL(string: LicencesPart.repo) { NSWorkspace.shared.open(u) } }),
            ]),
        ]),
    ])

    // MARK: Subtitles

    static func style(_ s: String) -> @MainActor (AppModel) -> Bool { { ($0.setting("subStyle")?.string ?? "shadow") == s } }
    private static let assHow: [(JSON, String)] = [
        ("no", trKey("Keep the file's look")), ("scale", trKey("Match my size")), ("font", trKey("Change font only")), ("force", trKey("Use my style")),
    ]

    private static let assHelp = trKey("Embedded subtitles changing size between titles, or showing empty boxes? Choose Use my style. If the text still keeps its own font or colors, turn on Also remove hardcoded styling. For boxes, also choose Arabic under Font.")
    /// What each way does to a subtitle that brings its own look.
    private static let assSays = [
        "no": trKey("Styled (ASS) subs keep their own font, color, and size. Truest to the release, but the size can vary a lot between files."),
        "scale": trKey("Auto-adjusts styled (ASS) subtitles so dialogue stays the same size across files, while keeping their colors, fonts, and sign placement."),
        "font": trKey("Keeps the file's colors, size, and sign placement, but swaps in your font."),
        "force": trKey("Force your size, font, and color onto styled subs so every file looks consistent. Best for Arabic or subs showing boxes."),
    ]

    private static let subtitles = SettingsPage(id: "subtitles", label: trKey("Subtitles"), symbol: "captions.bubble", tabs: [
        SettingsTab(id: "languages", label: trKey("Languages"), sections: [
            SettingsSection(title: trKey("Subtitle languages"), subtitle: trKey("Harbor looks for subtitles in this order. Put your preferred language first."),
                            rows: [toggle("preferredSubLangs", trKey("Subtitle languages"))], view: .languages("preferredSubLangs", original: false)),
            localSubtitles,
            SettingsSection(title: trKey("Choosing a track"), subtitle: trKey("Which subtitle Harbor lands on when more than one is available."), rows: [
                toggle("preferEmbeddedSubs", trKey("Prefer embedded subtitles"),
                       trKey("Keep the subtitle track included in the video file instead of switching to a downloaded one.")),
                toggle("forcedSubsWhenNativeAudio", trKey("Forced subs with native audio"),
                       trKey("When the audio already matches your subtitle language, pick a forced track (foreign dialogue and signs only) instead of full subtitles. If the file has no forced track, subtitles stay off.")),
                toggle("subtitleAutoUpgrade", trKey("Upgrade subtitles when better ones load"),
                       trKey("Switch to a better language match if it arrives after playback starts. Leave off to keep the current track.")),
            ]),
            SettingsSection(title: trKey("Turning them on"), subtitle: trKey("Whether subtitles are showing the moment a video starts."), rows: [
                toggle("subtitlesOffByDefault", trKey("Start with subtitles off"), trKey("Find subtitles without showing them automatically. You can turn them on in the player.")),
                toggle("subtitlePreselect", trKey("Choose subtitles before playback"),
                       trKey("Choose the exact track and language after picking a source, before the video starts.")),
                toggle("showSubtitleIndicator", trKey("Subtitle indicator dot"), trKey("Show a green dot on the player's subtitle button when subtitles are active.")),
            ]),
            SettingsSection(title: trKey("Dual subtitles"), subtitle: trKey("Show two subtitle languages at once. Useful for learning a language or watching together."), rows: [
                SettingsRow(id: "secondarySubLang", label: trKey("Second subtitle language"), desc: trKey("Shown at the same time as your main subtitle."), control: .menu { model in
                    [SettingsOption(value: "", label: trKey("Off"))]
                        + settingsLanguages.map { SettingsOption(value: .string($0), label: languageLabel($0, language: model.language), plain: true) }
                }),
                segments("subSecondaryPlacement", trKey("Where it shows"), trKey("Which line sits where while both are on screen."),
                         [("top", trKey("Top of the screen")), ("bottom", trKey("Above the main line"))], shown: { !($0.setting("secondarySubLang")?.string ?? "").isEmpty }),
                slider("subSecondaryScale", trKey("Second line size"), trKey("Relative to your main subtitle size."), 0.4...1.4, step: 0.05, unit: .percent,
                       shown: { !($0.setting("secondarySubLang")?.string ?? "").isEmpty }),
            ]),
        ]),
        SettingsTab(id: "sources", label: trKey("Sources"), sections: [
            SettingsSection(title: trKey("Subtitle sources"),
                            subtitle: trKey("Choose where Harbor searches for subtitles. Results from enabled sources appear together, with duplicates removed."),
                            rows: SubtitleSourcesPart.rows, view: .subtitleSources),
            SettingsSection(title: trKey("Preferred languages"), subtitle: trKey("All subtitle sources use the same preferred language order."),
                            rows: [toggle("subtitles.order", trKey("Subtitle language order"))], view: .subtitleOrder),
        ]),
        SettingsTab(id: "sync", label: trKey("Sync"), sections: [
            SettingsSection(title: trKey("Subtitle auto-sync"),
                            subtitle: trKey("Match downloaded subtitles to the audio in the mpv player. Embedded subtitle tracks keep their existing timing."),
                            rows: SubtitleSyncPart.rows, view: .subtitleSync),
            SettingsSection(title: trKey("Community sync"),
                            subtitle: trKey("Find and share verified timing corrections for matching video and subtitle files. Turn on Private mode to stop community lookups and contributions."),
                            rows: CommunitySyncPart.rows, view: .communitySync),
        ]),
        SettingsTab(id: "look", label: trKey("Look"), sections: [
            SettingsSection(title: trKey("Subtitle style"), view: .subtitlePreview),
            SettingsSection(rows: [SettingsRow(id: "subtitles.looks", label: trKey("Saved looks")), SettingsRow(id: "subtitles.reset", label: trKey("Reset subtitle style to defaults"))], view: .savedLooks),
            SettingsSection(rows: [
                segments("subStyle", trKey("Background"), nil, [("shadow", trKey("Drop shadow")), ("outline", trKey("Outline")), ("box", trKey("Black bar"))]),
                slider("subBoxOpacity", trKey("Background opacity"), trKey("How solid the panel behind the text looks over the video."), 0.2...1, step: 0.05, unit: .percent, shown: style("box")),
                color("subBoxColor", trKey("Box color"), trKey("The color of the panel behind the text."), shown: style("box")),
                slider("subBorderSize", trKey("Outline thickness"), trKey("How heavy the stroke around each letter is."), 1...6, step: 0.5, shown: style("outline")),
            ]),
            SettingsSection(group: trKey("Text"), rows: [
                slider("subFontSize", trKey("Subtitle font size"), trKey("How large subtitles are drawn on the video, at any window size."), 16...120, step: 1),
                toggle("subBold", trKey("Bold text"), trKey("Renders subtitles in a heavier weight. Turn off to use your font's normal weight.")),
                slider("subOpacity", trKey("Opacity"), trKey("Fade the text back if it sits too hard over bright scenes."), 0.2...1, step: 0.05, unit: .percent),
                slider("subMarginY", trKey("Distance from bottom"), trKey("Lift subtitles clear of a letterbox bar or a burned-in logo."), 0...100, step: 1),
                segments("subAlignX", trKey("Alignment"), trKey("Where a subtitle line sits across the width of the video."),
                         [("left", trKey("Left")), ("center", trKey("Center")), ("right", trKey("Right"))]),
                color("subFontColor", trKey("Text color"), trKey("The fill color of the subtitle letters themselves.")),
                color("subBorderColor", trKey("Outline color"), trKey("The stroke or halo drawn behind the letters.")),
            ]),
            SettingsSection(rows: [SettingsRow(id: "subFontFamily", label: trKey("Font")), SettingsRow(id: "subtitles.font.add", label: trKey("Upload font"))], view: .subtitleFonts),
            SettingsSection(rows: [
                SettingsRow(id: "subAssOverride", label: trKey("Styled (ASS) subtitles"), desc: assHelp,
                            control: .menu { _ in assHow.map { SettingsOption(value: $0.0, label: $0.1) } },
                            get: { m in m.setting("subAssOverride") == "strip" ? "force" : .string(SubtitleLook(settings: m.settings).own) },
                            set: { m, v in m.change(["subAssOverride": v, "subAssNormalizeSize": false]) },
                            says: { m in assSays[m.setting("subAssOverride") == "strip" ? "force" : SubtitleLook(settings: m.settings).own].map { "\(tr($0))\n\n\(tr(assHelp))" } }),
                SettingsRow(id: "subAssOverride.strip", label: trKey("Also remove hardcoded styling"),
                            desc: trKey("Removes tags the subtitle hardcodes per line, such as its own font or colors. Needed when Use my style does not change the text. Breaks signs and karaoke."),
                            shown: { ["force", "strip"].contains($0.setting("subAssOverride")?.string) },
                            get: { .bool($0.setting("subAssOverride") == "strip") },
                            set: { $0.change("subAssOverride", $1 == true ? "strip" : "force") }),
            ]),
            SettingsSection(group: trKey("Sound descriptions"), rows: [
                toggle("subHideSdh", trKey("Hide sound effects and speaker names"),
                       trKey("Removes bracketed descriptions like [door creaks] and shouted speaker labels like JOHN: while subtitles play, so a release that only ships an SDH track still reads as plain dialogue. Song lyrics, ordinary parentheses and non-Latin scripts are left alone. Skipped on forced and picture-based tracks.")),
            ]),
            SettingsSection(group: trKey("Elsewhere"), rows: [
                toggle("subShowInPip", trKey("Show subtitles in Picture-in-Picture"),
                       trKey("Keeps subtitles visible when the player shrinks into the small floating window. Turn off to hide them there.")),
                toggle("subLiftAboveControls", trKey("Move subtitles above player controls"),
                       trKey("Lifts subtitles while the player controls are showing so the controls never cover them. Subtitles you have already placed higher stay where they are.")),
            ]),
            syncIndicator,
        ]),
    ])

    // MARK: Sources

    private static let sources = SettingsPage(id: "sources", label: trKey("Sources"), symbol: "server.rack", tabs: [
        SettingsTab(id: "services", label: trKey("Services"), sections: [
            debridSection([
                KeyRow(field: "rdKey", label: trKey("Real-Debrid API token"), desc: "real-debrid.com/apitoken", placeholder: trKey("API token")),
                KeyRow(field: "tbKey", label: trKey("TorBox API key"), desc: "torbox.app/settings", placeholder: trKey("API key")),
                KeyRow(field: "adKey", label: trKey("AllDebrid API key"), desc: "alldebrid.com/apikeys", placeholder: trKey("API key")),
                KeyRow(field: "pmKey", label: trKey("Premiumize API key"), desc: "premiumize.me/account", placeholder: trKey("API key")),
                KeyRow(field: "dlKey", label: trKey("Debrid-Link API key"), desc: "debrid-link.com/webapp/apikey", placeholder: trKey("API key")),
            ]),
            SettingsSection(title: trKey("Usenet"), subtitle: trKey("Faster and quieter than P2P if you already pay for Usenet. Configure on the addon page, paste the manifest URL it returns."),
                            rows: [toggle("usenet.easynews", "Easynews+")], view: .usenet),
            SettingsSection(title: trKey("Streaming catalogs"), subtitle: trKey("Top titles per service. Toggle off the ones you don't pay for."),
                            rows: [toggle("streaming", trKey("Streaming catalogs"))], view: .streamingCatalogs),
        ]),
        homeServers,
        SettingsTab(id: "filters", label: trKey("Filters"), sections: [
            SettingsSection(title: trKey("Stream safety filter"), subtitle: trKey("Choose which addon results appear when you pick a stream."),
                            rows: [toggle("streamFilterLevel", trKey("Stream safety filter"))], view: .choices("streamFilterLevel", [
                SettingsChoice(value: "strict", label: trKey("Strict"),
                               desc: trKey("Hide suspicious files, mismatched releases, likely camera recordings and trailers. Also check file sizes and season packs."), tag: trKey("Default")),
                SettingsChoice(value: "balanced", label: trKey("Balanced"),
                               desc: trKey("Keep the suspicious-file and release checks, but allow more results, including larger files and season packs.")),
                SettingsChoice(value: "off", label: trKey("Off"), desc: trKey("Show all results returned by addons, including releases that do not match or may be suspicious.")),
            ])),
            SettingsSection(rows: [
                toggle("animePreferImdbStreams", trKey("Prefer IMDb IDs for anime"),
                       trKey("Use IMDb IDs for anime stream searches when a verified mapping is available. Otherwise, use the usual anime IDs.")),
                SettingsRow(id: "addonTimeoutSec", label: trKey("Addon wait time"), desc: trKey("How long Harbor waits for each addon to return results."), control: .menu { _ in
                    [15, 30, 45, 60, 90].map {
                        SettingsOption(value: JSON($0), label: $0 == 30 ? tr("30 seconds (default)") : tr("{seconds} seconds", ["seconds": $0]), plain: true)
                    }
                }, says: { _ in
                    tr("How long Harbor waits for each addon to return results.") + " " + tr("Results appear as they arrive. Increase the wait time if an addon often needs a refresh before its results appear.")
                }),
            ]),
        ]),
        SettingsTab(id: "sorting", label: trKey("Sorting"), sections: [
            SettingsSection(title: trKey("Result order"),
                            subtitle: trKey("Harbor ranking puts the best-scoring sources first. Addon order keeps each addon's results in the order it returned them, as Stremio does. Stream priority below decides which addon leads, in both modes."),
                            rows: [toggle("streamSort", trKey("Result order"))], view: .choices("streamSort", [
                SettingsChoice(value: "harbor", label: trKey("Harbor ranking"), desc: trKey("Harbor parses and scores every source and surfaces the best quality first.")),
                SettingsChoice(value: "addon", label: trKey("Addon order"), desc: trKey("Show each addon's results in the order it returned them, grouped by your addon list, as Stremio does."), tag: trKey("Default")),
            ])),
            SettingsSection(title: trKey("Stream priority"),
                            subtitle: trKey("Results from addons higher in this list come first. If one finds nothing, the next fills in."),
                            rows: [toggle("streamPriority", trKey("Stream priority"))], view: .streamPriority),
            SettingsSection(title: trKey("Aggregator addons"),
                            subtitle: trKey("Using AIOStreams or another aggregator addon? Its own sorting and filtering happen inside the addon before Harbor ever sees the results, then Harbor applies the stream filter and result order above on top. If results look thinner than expected, keep one side permissive: either relax the addon's internal filters or set Harbor's stream filter to Balanced or Off.")),
        ]),
        SettingsTab(id: "picker", label: trKey("Picker"), sections: [
            SettingsSection(title: trKey("Picker layout"),
                            subtitle: trKey("Condensed shows a top pick, quality tiles, and a drawer. Stremio is a flat list grouped by addon, no scoring."), rows: [
                segments("pickerLayout", trKey("Picker layout"), trKey("Table puts the picture and the filters at the side and every source in one list you sort by its headings."), [("condensed", trKey("Condensed")), ("stremio", trKey("Stremio")), ("modern", trKey("Table"))]),
            ]),
            SettingsSection(title: trKey("Source mode"), rows: [
                segments("streamMode", trKey("Prefer these sources"),
                         trKey("Both shows direct, debrid, and peer-to-peer results together. Direct/debrid keeps P2P results out of the way unless nothing else is available. P2P puts them first."), [("both", trKey("Both")), ("addons", trKey("Direct/debrid")), ("p2p", trKey("P2P"))]),
            ]),
            SettingsSection(title: trKey("Picker details"), rows: [
                toggle("pickerRefreshNextToBack", trKey("Move Refresh next to Back"), trKey("Groups Refresh beside Back at the start of the picker header. Off keeps it at the far end, across from Back.")),
                toggle("pickerShowFilename", trKey("Show release name"), trKey("Show release filenames in the Condensed picker.")),
                SettingsRow(id: "fullStreamDescription", label: trKey("Show full descriptions"), says: { _ in
                    tr("Show complete addon descriptions in the Stremio picker and downloads.") + " " + tr("In Table it shows file names in full, and the addon's whole description where there is no file name.")
                }),
                toggle("pickerModernBackdrop", trKey("Artwork behind the picker"), trKey("Shows the title's artwork behind the whole picker. Table only.")),
            ]),
        ]),
    ])

    // MARK: Appearance

    private static let appearance = SettingsPage(id: "appearance", label: trKey("Appearance"), symbol: "paintpalette", tabs: [
        SettingsTab(id: "home", label: trKey("Home"), sections: [
            heroSection,
            heroPicture,
            heroTrailers,
            homeStyle,
            SettingsSection(title: trKey("Rows"), rows: [toggle("homeRows", trKey("Rows"))], view: .homeRows),
            SettingsSection(rows: [
                SettingsRow(id: addonNamesKey, label: trKey("Show addon names"), get: { .bool($0.homeArrangement.addonNames) }, set: { model, v in
                    model.arrangeHome { $0[addonNamesKey] = v }
                }),
                toggle("hideWatchedInCatalogs", trKey("Hide watched titles in catalogs"),
                       trKey("Movies you've watched and shows you've made progress on stop appearing in the built-in catalog rows, using your local watch history (and Trakt if connected). Continue Watching is never touched.")),
                toggle("hideUnreleased", trKey("Hide unreleased titles"),
                       trKey("Movies and shows with a future release date stop appearing in the built-in home catalog rows, so Home only shows what you can watch right now.")),
                savedOnly,
            ] + homeRowExtras),
            continueRows,
            continueSources,
            continuePictures,
            keptFrames,
            liveSection,
        ]),
        SettingsTab(id: "cards", label: trKey("Cards"), sections: [
            SettingsSection(rows: [toggle("cards.sample", trKey("Preview"))], view: .made { AnyView(CardSamples(model: $0)) }), cardTags, cardScores, cardTitles,
        ]),
        SettingsTab(id: "detail", label: trKey("Title pages"), sections: [
            SettingsSection(title: trKey("Title pages"), subtitle: trKey("How a show or movie detail page behaves when you open it."), rows: [
                toggle("showWatchedButton", trKey("Mark watched button"),
                       trKey("Show a button on the detail page to mark a title or episode as watched. Syncs to Trakt and Simkl if connected.")),
                toggle("resumeDetailScroll", trKey("Remember your place on show pages"), trKey("Reopen a show at the position where you left it, including its episode list.")),
                toggle("heroBackdropCarousel", trKey("Cycle the backdrop"), trKey("Fade between available backdrops. A pinned backdrop or reduced-motion preference keeps the image still.")),
                toggle("streamBackdropBlur", trKey("Blur stream backdrop"), trKey("Soften the artwork behind the stream picker.")),
            ]),
            SettingsSection(title: trKey("Spoilers"), rows: [
                toggle("hideSpoilers", trKey("Blur spoilers"), trKey("Hides spoiler-prone episode details in episode lists until you have watched them.")),
                toggle("spoilerHideThumbnails", trKey("Blur thumbnails"), trKey("Frosts the still image on each unwatched episode in the list."), shown: { $0.flag("hideSpoilers") }),
                toggle("spoilerHideTitles", trKey("Blur titles"), trKey("Hides the episode name, which often gives the twist away on its own."), shown: { $0.flag("hideSpoilers") }),
                toggle("spoilerHideDescriptions", trKey("Blur descriptions"), trKey("Hides the synopsis text under each unwatched episode."), shown: { $0.flag("hideSpoilers") }),
                toggle("blurEpisodes", trKey("Blur episode images on detail page"), trKey("Blurs the hero image and stills on the episode detail page until you click reveal."), shown: { $0.flag("hideSpoilers") }),
                toggle("spoilerSkipNext", trKey("Keep the next episode visible"), trKey("Leave the episode you are up to clear and only blur the ones after it."), shown: { $0.flag("hideSpoilers") }),
            ]),
            episodeCards, episodeBrowsing,
        ]),
        SettingsTab(id: "interface", label: trKey("Interface"), sections: [
            cardPreviews, cardStyle, cardBehaviour,
            SettingsSection(title: trKey("Customize pages"), subtitle: trKey("Reorder, hide and rename the rows on a page. The page opens ready to edit; choose Done editing when you have finished."),
                            rows: [toggle("pageRows", trKey("Customize pages"))], view: .pageLayouts),
            SettingsSection(title: trKey("Title text"),
                            subtitle: trKey("Resize row headings, titles under poster cards, and the player title independently. You can also lead the player title with the series name instead of the episode."), rows: [
                slider("rowTitleScale", trKey("Row titles"), trKey("Headings above every row on Home."), 0.8...1.6, step: 0.05, unit: .percent),
                slider("cardTitleScale", trKey("Card title size"), trKey("Movie and TV show titles beneath poster cards."), 0.8...1.6, step: 0.05, unit: .percent),
                slider("playerTitleScale", trKey("Player title"), trKey("The title shown at the top of the player."), 0.8...1.6, step: 0.05, unit: .percent),
                toggle("playerTitleSeriesFirst", trKey("Show series name first in the player"),
                       trKey("Lead with the show name instead of the episode title at the top of the player.")),
                toggle("playerTitleLogo", trKey("Use title artwork in the player"),
                       trKey("Show the movie or show logo instead of its name at the top of the player when artwork is available.")),
            ]),
            soundEffects,
        ]),
        iconTab,
    ])

    // MARK: Shortcuts

    private static let shortcuts = SettingsPage(id: "shortcuts", label: trKey("Shortcuts"), symbol: "keyboard", tabs: [
        SettingsTab(id: "keys", label: trKey("Shortcuts"), sections: [
            SettingsSection(rows: Hotkeys.everything.map { toggle("key.\($0.id)", $0.label) }, view: .shortcuts),
        ]),
        SettingsTab(id: "behaviour", label: trKey("Behavior"), sections: [
            keyboardMoves,
            SettingsSection(title: trKey("During playback"), subtitle: trKey("How keys behave during playback."), rows: [
                toggle("playerEscExitsFullscreen", trKey("Esc exits fullscreen first"),
                       trKey("When in fullscreen, Esc leaves fullscreen instead of closing the player. Press Esc again to close. Turn off to make Esc always close.")),
                toggle("playerConfirmLeave", trKey("Ask before leaving"),
                       trKey("When Esc would close the player, show a quick confirm first. You can tick \"Don't ask me again\" in that prompt to always leave on Esc.")),
            ]),
            SettingsSection(group: trKey("Seek step"), rows: [
                step("seekBackStepSec", trKey("Back"), trKey("Choose how far the keyboard arrows and player seek buttons jump.")),
                step("seekForwardStepSec", trKey("Forward"), trKey("Choose how far the keyboard arrows and player seek buttons jump.")),
            ]),
            SettingsSection(group: trKey("Short seek (Shift + arrows)"), rows: [
                step("seekBackStepShortSec", trKey("Back"), trKey("A shorter jump on Shift plus the arrow keys, for nudging a few seconds at a time.")),
                step("seekForwardStepShortSec", trKey("Forward"), trKey("A shorter jump on Shift plus the arrow keys, for nudging a few seconds at a time.")),
            ]),
        ]),
    ])

    // MARK: Advanced

    private static let advanced = SettingsPage(id: "advanced", label: trKey("Advanced"), symbol: "gearshape.2", tabs: [
        SettingsTab(id: "metadata", label: trKey("Metadata"), sections: [
            keySection(trKey("Metadata providers"), [
                KeyRow(field: "tmdbKey", label: trKey("TMDB · catalogs and rails"), desc: trKey("Trending, Popular, In Theaters, and the per service rails."), placeholder: trKey("v3 API key")),
                KeyRow(field: "omdbKey", label: trKey("OMDb · Rotten Tomatoes scores"), desc: trKey("Real IMDb and Rotten Tomatoes scores."), placeholder: trKey("8-character key")),
                KeyRow(field: "tvdbKey", label: trKey("TheTVDB · episode data"), desc: trKey("Episode titles, network info, and the alternate orderings."), placeholder: trKey("subscriber API key")),
                KeyRow(field: "mdblistKey", label: trKey("MDBList · Letterboxd and Trakt scores"), desc: trKey("Letterboxd, Trakt, Metacritic, and audience scores."), placeholder: trKey("mdblist api key")),
                KeyRow(field: "fanartKey", label: trKey("Fanart.tv · logos and backdrops"), desc: trKey("Logos and backdrops where TMDB comes up empty."), placeholder: trKey("personal key")),
                KeyRow(field: "rpdbKey", label: trKey("RPDB · scores baked into posters"), desc: trKey("Paid. Bakes scores into the poster image itself."), placeholder: trKey("rpdb key")),
            ], subtitle: trKey("Add TMDB for more catalogs and artwork. Other providers add the features listed below. You can use Harbor with Cinemeta without adding a key.")),
            SettingsSection(rows: [
                SettingsRow(id: "posterBaseUrl", label: trKey("Custom poster service"), desc: trKey("Swap in Better Posters, PostersPlus, or your own URL template."), control: .text("https://btttr.cc")),
            ]),
            searchSection,
            strictSection,
            sourceOrderSection,
            SettingsSection(title: trKey("Episode order"), rows: [
                SettingsRow(id: "episodeOrderProvider", label: trKey("Episode ordering"),
                            desc: trKey("How episodes are grouped for shows and anime. TVDB is the default: it gives the arc, DVD, and absolute orderings anime fans expect, with no key needed. TMDB keeps the plain aired order. Either way, every episode still plays and marks watched the same."),
                            control: .segments([SettingsOption(value: "tvdb", label: "TVDB"), SettingsOption(value: "tmdb", label: "TMDB")]),
                            // The menu of orders beside a show's episodes comes and goes with it.
                            set: { m, v in m.change("tvdbOrderPanel", .bool(v.string == "tvdb")); m.change("episodeOrderProvider", v) }),
                toggle("tvdbSeasonExplorer", trKey("Season explorer"), trKey("Shows a season shelf with posters, names, and synopses above the episode list. Anime uses Harbor's TVDB service without a key. Regular shows use your TVDB key when set, otherwise their TMDB metadata. Turn this off to hide the shelf and stop its metadata requests.")),
                toggle("tvdbOrderPanel", trKey("Rich season and order panel"), trKey("Turns the season button into a full panel: order tabs (Aired, DVD, Absolute, and any the show has) plus a season table with air-date ranges and episode counts. On by default for anime through Harbor's TVDB service, no key needed. Add your own TVDB key to use it for regular shows too."), shown: { $0.setting("episodeOrderProvider")?.string != "tmdb" }),
                SettingsRow(id: "tvdbSeasonType", label: trKey("Which order"), control: .segments([
                    SettingsOption(value: "aired", label: trKey("Aired")), SettingsOption(value: "official", label: trKey("Official")), SettingsOption(value: "dvd", label: trKey("DVD")),
                    SettingsOption(value: "absolute", label: trKey("Absolute")), SettingsOption(value: "alternate", label: trKey("Alternate")),
                ]), shown: { $0.setting("episodeOrderProvider")?.string != "tmdb" && !$0.flag("tvdbOrderPanel") }),
            ]),
            SettingsSection(title: trKey("API budget"), rows: [toggle("omdb.budget", trKey("OMDB daily budget"))], view: .made { AnyView(OmdbBudgetPart(model: $0)) }),
        ] + sports + localLibrary),
        SettingsTab(id: "ai", label: trKey("AI search"), sections: aiSearch),
        SettingsTab(id: "privacy", label: trKey("Privacy"), sections: [webPages] + discord),
        SettingsTab(id: "backup", label: trKey("Backup & restore"), sections: [
            SettingsSection(rows: [toggle("backup.export", trKey("Export your setup")), toggle("backup.restore", trKey("Restore from a backup"))], view: .backup),
        ]),
        SettingsTab(id: "repair", label: trKey("Repair"), sections: [
            SettingsSection(title: trKey("Stremio library repair"), rows: [toggle("repair.library", trKey("Repair library")), toggle("repair.anime", trKey("Fix corrupted anime"))], view: .repair),
        ]),
        SettingsTab(id: "about", label: trKey("About"), sections: [
            SettingsSection(title: trKey("About"), subtitle: trKey("Build identity. Useful when filing a bug report."),
                            rows: [toggle("about", trKey("Version")), toggle("about", trKey("Build")), toggle("about", trKey("Get beta updates")), toggle("about", trKey("Roll back to an earlier build"))], view: .about),
            onboardingSection,
            SettingsSection(rows: [toggle("about.made", trKey("Know more"))], view: .made { _ in AnyView(Signature()) }),
        ]),
    ])

    // MARK: Report a bug

    private static let bugReport = SettingsPage(id: "bug", label: trKey("Report a bug"), symbol: "ladybug", more: true, tabs: [
        SettingsTab(id: "report", label: trKey("Report a bug"), sections: [
            SettingsSection(rows: [toggle("bug.summary", trKey("What broke?")), toggle("bug.playerLog", trKey("Export player log")), toggle("bug.requestLog", trKey("Request timing log")), toggle("bug.sent", trKey("What gets sent"))],
                            view: .made { AnyView(BugReportPart(model: $0)) }),
        ]),
    ])

    // MARK: Licences

    private static let licences = SettingsPage(id: "licenses", label: trKey("Licenses & attribution"), symbol: "doc.text", more: true, tabs: [
        SettingsTab(id: "texts", label: trKey("Licence texts"), sections: [
            SettingsSection(rows: [toggle("licences.source", trKey("Source code for this version")), toggle("licences.terms", trKey("Terms of Use")), toggle("licences.privacy", trKey("Privacy Policy"))],
                            view: .licences),
        ]),
        SettingsTab(id: "credits", label: trKey("Acknowledgements"), sections: [SettingsSection(rows: [toggle("licences.credits", trKey("Acknowledgements"))], view: .credits)]),
    ])

    // MARK: Video tuning

    private static let tuning = SettingsPage(id: "mpv", label: trKey("Video tuning"), symbol: "slider.horizontal.3", more: true, tabs: [
        quality,
        SettingsTab(id: "picture", label: trKey("Picture"), sections: [
            SettingsSection(title: trKey("Picture adjustments"), subtitle: trKey("Choose a look or adjust each setting. Reset picture restores the original values."),
                            rows: PictureDial.all.map { toggle("mpvTweaks.\($0.key)", $0.label) }, view: .dials),
            SettingsSection(title: trKey("Color & HDR"), subtitle: trKey("Adjust how HDR video appears on your screen. Auto is recommended."), rows: [
                toggle("mpvTweaks.tone-mapping", trKey("Tone-mapping curve")),
            ], view: .made { AnyView(ToneCurvePart(model: $0)) }),
        ]),
        SettingsTab(id: "network", label: trKey("Network"), sections: [
            SettingsSection(title: trKey("Slow or unstable connection"),
                            subtitle: trKey("Download more of a video ahead of playback to help prevent pauses on an unstable connection."),
                            rows: [toggle("mpvBufferSize", trKey("Buffer size"))], view: .made { AnyView(BufferPart(model: $0)) }),
            diskCache,
        ]),
        SettingsTab(id: "advanced", label: trKey("mpv.conf"), sections: [
            SettingsSection(title: trKey("Advanced (mpv.conf)"),
                            subtitle: trKey("Enter one mpv option per line, such as brightness=5. These override the video settings on other pages. Incorrect options can affect playback. Restart playback to apply changes."),
                            rows: [toggle("mpvExtraOptions", trKey("Advanced (mpv.conf)"))], view: .mpvOptions),
        ]),
    ])

    private static let streamFilters = SettingsPage(id: "streamFilters", label: trKey("Stream filters"), symbol: "line.3.horizontal.decrease.circle", more: true, tabs: [
        SettingsTab(id: "filters", label: trKey("Stream filters"), sections: [
            SettingsSection(title: trKey("Saved stream filters"),
                            subtitle: trKey("Save the stream quality you prefer. Streams must match every category you set; leave a category blank to accept any value. If nothing matches, Harbor uses the next best available source."),
                            rows: [toggle("customStreamFilters", trKey("New filter"))], view: .streamFilters),
        ]),
    ])

    // MARK: Search

    struct Hit: Identifiable {
        let page: SettingsPage
        let tab: SettingsTab
        let row: SettingsRow
        var id: String { "\(page.id).\(tab.id).\(row.id).\(row.label)" }
    }

    static func hits(_ model: AppModel) -> [Hit] {
        pages.flatMap { p in p.tabs.filter { $0.shown(model) }.flatMap { t in t.sections.flatMap { s in s.rows.map { Hit(page: p, tab: t, row: $0) } } } }
    }

    /// Rows and their descriptions in the picked language and in English, so either finds them.
    static func search(_ hits: [Hit]) -> SettingsSearch {
        SettingsSearch(hits.map { h in
            SettingsSearch.Entry(label: tr(h.row.label), words: [h.row.label, h.row.desc, h.tab.label, h.page.label].compactMap { $0 }
                + [h.row.desc, h.tab.label, h.page.label].compactMap { $0.map { tr($0) } })
        })
    }
}
