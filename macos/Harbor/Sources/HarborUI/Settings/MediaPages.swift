import HarborKit
import SwiftUI

// The rows of what goes on around playback: trailers, downloads, torrents, the caches, shaders, the
// player's layout and Watch Together, each in the released app's place and words.
@MainActor
extension SettingsCatalog {
    // MARK: General

    /// Two of the released app's settings say it between them: `playbackSourcePreference`, and
    /// `localPlaybackMode`, which is what keeps a download from being played.
    static let whereFirst = SettingsRow(
        id: "playbackSourcePreference", label: trKey("Where Play looks first"),
        desc: trKey("Choose whether Play asks you first, plays the copy on this Mac when there is one, or always streams."),
        control: .menu { _ in
            [("ask", trKey("Ask every time")), ("stream", trKey("Prefer online streams")), ("local", trKey("Prefer this device"))].map { SettingsOption(value: $0.0, label: $0.1) }
        },
        get: { .string($0.playsFirst.rawValue) },
        set: { model, v in
            guard let v = v.string.flatMap(PlaysFirst.init(rawValue:)) else { return }
            model.change(["localPlaybackMode": .string(v.rawValue), "playbackSourcePreference": .string(v == .stream ? "online" : v.rawValue)])
        })

    static let pipStyle = segments(
        "pipBehavior", trKey("Picture in picture style"),
        trKey("Resize shrinks the Harbor window itself, so the app goes with it. Detached moves the video into its own floating window and hands Harbor back to you, so you can keep browsing while it plays."),
        [("resize", trKey("Resize")), ("native", trKey("Detached"))])

    static let downloads = SettingsSection(
        title: trKey("Downloads"), subtitle: trKey("Choose where videos are saved, and how their folders are organized."), rows: [
            SettingsRow(id: "downloadDir", label: trKey("Download folder"), control: .folder { AppPaths.downloads.path(percentEncoded: false).withoutEndSlash }),
            toggle("downloadCreateFolders", trKey("Create folders for movies and shows"),
                   trKey("Files land in a folder named after the movie or series instead of loose in the download folder.")),
        ], shown: { $0.canDownload })

    // MARK: Playback

    static let engine = SettingsTab(id: "engine", label: trKey("Engine"), sections: [
        SettingsSection(group: trKey("HDR"), rows: [
            toggle("playerHdrToSdr", trKey("HDR-to-SDR tonemapping"), trKey("Maps HDR sources to SDR using bt.2446a. Recommended on SDR displays.")),
            SettingsRow(id: "playerMacEdr", label: trKey("True HDR, embedded"),
                        desc: trKey("Sends HDR films to the display as HDR instead of mapping them down. Needs HDR-to-SDR tonemapping off and a display that can go brighter than white."),
                        rests: { $0.flag("playerHdrToSdr") }),
            segments("playerDisplayPanel", trKey("Display panel"), trKey("Pick OLED for perfect-black panels to unlock shadow detail in tonemapped HDR."),
                     [("auto", trKey("Auto")), ("oled", "OLED"), ("lcd", "LCD")], shown: { $0.flag("playerHdrToSdr") }),
        ]),
    ])

    static let volumePopUp = SettingsSection(title: trKey("Volume pop-up"), rows: [
        toggle("playerVolumeHud", trKey("Volume pop-up while watching"), trKey("Show the volume level when you adjust it with the player controls hidden.")),
        menu("playerVolumeHudPosition", trKey("Pop-up position"), nil,
             [("center", trKey("Center")), ("top", trKey("Top")), ("top-left", trKey("Top left")), ("top-right", trKey("Top right"))], shown: { $0.flag("playerVolumeHud") }),
    ])

    private static let trailerSizes: [(JSON, String)] = [("auto", trKey("Auto")), ("360p", "360p"), ("720p", "720p"), ("1080p", "1080p"), ("best", trKey("Best"))]

    static let trailerTab = SettingsTab(id: "trailers", label: trKey("Trailers"), sections: [
        SettingsSection(title: trKey("Trailer quality"), subtitle: trKey("Choose trailer playback quality."), rows: [
            menu("trailerQuality", trKey("Playback quality"), trKey("Auto follows your connection speed."), trailerSizes),
            toggle("detailTrailerAutoplay", trKey("Auto-play trailer on detail pages"),
                   trKey("Plays a muted trailer in the backdrop when you open a title. Click the speaker to unmute. Falls back to the image when no trailer is available.")),
            menu("autoplayTrailerQuality", trKey("Autoplay trailer resolution"),
                 trKey("Resolution for trailers that play automatically on Home and detail pages. Higher resolutions may take longer to start."), trailerSizes,
                 shown: { $0.flag("detailTrailerAutoplay") || $0.flag("heroTrailers") }),
            toggle("detailTrailerAudio", trKey("Start trailers with audio"),
                   trKey("Detail page trailers begin unmuted. Falls back to muted if the browser blocks sound until you interact."), shown: { $0.flag("detailTrailerAutoplay") }),
            toggle("scrollUpTrailer", trKey("Scroll up for the trailer"),
                   trKey("From the very top of a detail page, keep scrolling up to open the trailer. Off by default.")),
        ]),
    ])

    static let heroTrailers = SettingsSection(title: trKey("Hero trailers"), rows: [
        toggle("heroTrailers", trKey("Play trailers in the hero"),
               trKey("After a moment on a slide, the featured title's trailer plays muted in the background. Uses more bandwidth.")),
        toggle("heroTrailerAudio", trKey("Home hero audio"),
               trKey("The home hero trailer plays with sound and a mute button in the corner, then shows a replay button when it ends. Auto-rotation pauses so it stays on the featured title."),
               shown: { $0.flag("heroTrailers") }),
    ])

    // MARK: Subtitles

    static let localSubtitles = SettingsSection(
        title: trKey("Local subtitles"), subtitle: trKey("Choose a folder to automatically load matching subtitles for movies and episodes."),
        rows: [SettingsRow(id: "localSubtitleFolder", label: trKey("Subtitle folder"), control: .folder(usual: nil))])

    static let syncIndicator = SettingsSection(
        title: trKey("Sync indicator"), subtitle: trKey("The small on-screen readout that appears while you nudge subtitle timing with Z and X during playback."), rows: [
            toggle("subOffsetIndicatorEnabled", trKey("Show subtitle sync indicator"),
                   trKey("Puts the current offset on screen while you nudge subtitle timing with Z or X, so you can see how far you have shifted them.")),
            menu("subOffsetIndicatorPosition", trKey("Offset badge position"), nil, [
                ("top-left", trKey("Top left")), ("top", trKey("Top")), ("top-right", trKey("Top right")), ("left", trKey("Left")), ("center", trKey("Center")),
                ("right", trKey("Right")), ("bottom-left", trKey("Bottom left")), ("bottom", trKey("Bottom")), ("bottom-right", trKey("Bottom right")),
            ], shown: { $0.flag("subOffsetIndicatorEnabled") }),
            segments("subOffsetIndicatorSize", trKey("Offset badge size"), nil, [("small", trKey("Smaller")), ("medium", trKey("Default")), ("large", trKey("Larger"))],
                     shown: { $0.flag("subOffsetIndicatorEnabled") }),
        ])

    private static func provider(_ id: String, _ label: String, _ desc: String) -> SettingsRow {
        SettingsRow(id: "subProvidersEnabled.\(id)", label: label, desc: desc,
                    get: { .bool($0.setting("subProvidersEnabled")?[id]?.looseBool ?? true) },
                    set: { model, v in
                        var all = model.setting("subProvidersEnabled")?.object ?? JSON.Object()
                        all[id] = v
                        model.change("subProvidersEnabled", .object(all))
                    })
    }

    static let subtitleSources = SettingsTab(id: "sources", label: trKey("Sources"), sections: [
        SettingsSection(title: trKey("Subtitle sources"),
                        subtitle: trKey("Choose where Harbor searches for subtitles. Results from enabled sources appear together, with duplicates removed.")),
        SettingsSection(group: trKey("Built into Harbor"), rows: [
            provider("opensubtitles", trKey("OpenSubtitles"),
                     trKey("Harbor's built-in OpenSubtitles search, on by default. If you install an OpenSubtitles addon, this steps aside automatically so your results are never duplicated.")),
        ]),
        SettingsSection(group: trKey("From your addons"), rows: [
            provider("addons", trKey("Subtitle addons"), trKey("Any Stremio subtitle addons you have installed are searched here too.")),
        ]),
    ])

    // MARK: Video tuning

    static let diskCache = SettingsSection(
        title: trKey("Disk cache"),
        subtitle: trKey("Buffer streams in a folder on disk instead of memory. Useful on low-memory computers or for big remuxes. Off keeps buffering in memory."), rows: [
            toggle("playerDiskCache", trKey("Cache streams on disk"),
                   trKey("mpv writes buffered video to the cache folder, up to the size limit. The folder is emptied when Harbor closes and removed when you turn this off. Applies when playback restarts.")),
            SettingsRow(id: "playerDiskCacheMaxGb", label: trKey("Cache size limit"), desc: trKey("Maximum disk space used for one video's cache, ahead and behind."),
                        control: .menu { _ in [2, 5, 10, 20, 50].map(gigabytes) }, shown: { $0.flag("playerDiskCache") }),
            SettingsRow(id: "playerDiskCacheDir", label: trKey("Disk cache folder"), desc: trKey("Pick a drive with room to spare. Harbor only writes inside its own subfolder."),
                        control: .folder { AppPaths.caches.appending(path: "mpv-cache").path(percentEncoded: false) }, shown: { $0.flag("playerDiskCache") }),
        ])

    private static func gigabytes(_ n: Int) -> SettingsOption { SettingsOption(value: JSON(n), label: tr("{n} GB", ["n": n]), plain: true) }

    // MARK: Shaders

    private static let smart: @MainActor (AppModel) -> Bool = { $0.flag("playerSmartPicture") }
    private static let restNote = trKey("Smart picture is on and picks the shaders. The choices here rest until you switch it off.")

    static let shaders = SettingsPage(id: "shaders", label: trKey("Shaders"), symbol: "wand.and.stars", more: true, tabs: [
        SettingsTab(id: "smart", label: trKey("Smart picture"), sections: [
            SettingsSection(
                title: trKey("Smart picture"),
                subtitle: trKey("Harbor picks the shaders for each video by itself: one set for anime, one for films and series, matched to the video's resolution."), rows: [
                    SettingsRow(id: "playerSmartPicture", label: trKey("Enable Smart picture"),
                                desc: trKey("Downloads the shader files it needs once. Your own Anime4K and shader choices rest while this is on."),
                                set: { model, v in
                                    model.change("playerSmartPicture", v)
                                    if v == true { Task { _ = await model.extras.shaders.fetchSmart() } }
                                },
                                says: { model in
                                    let desk = model.extras.shaders
                                    if desk.busy.contains("smart") { return tr("Downloading the shader files...") }
                                    if desk.failed.contains("smart") { return tr("Download failed. Check your connection and try again.") }
                                    return smart(model) && model.setting("mpvQuality") == "performance" ? tr("Resting: the mpv profile is set to Smooth on weak PCs.") : nil
                                }),
                ]),
            SettingsSection(group: trKey("Anime look"), rows: [toggle("playerSmartLook", trKey("Anime look"))], view: .choices("playerSmartLook", [
                SettingsChoice(value: "faithful", label: trKey("Faithful"), desc: trKey("Keeps the drawing as it is: a neural upscaler, a gentle restore and thinner lines."), recommended: true),
                SettingsChoice(value: "stylized", label: trKey("Stylized"), desc: trKey("Hands anime to Anime4K, with the preset chosen under Anime Shaders. Sharper and more processed.")),
            ]), shown: smart),
            SettingsSection(group: trKey("Strength"), rows: [toggle("playerSmartStrength", trKey("Strength"))], view: .choices("playerSmartStrength", [
                SettingsChoice(value: "light", label: trKey("Light"), desc: trKey("No neural upscaler. For laptops and older graphics cards.")),
                SettingsChoice(value: "balanced", label: trKey("Balanced"), desc: trKey("A lighter neural upscaler. Runs on most graphics cards."), recommended: true),
                SettingsChoice(value: "maximum", label: trKey("Maximum"), desc: trKey("The full chain. Needs a strong graphics card.")),
            ]), shown: smart),
            SettingsSection(rows: [
                SettingsRow(id: "playerSmartStepDown", label: trKey("Automatic step-down"),
                            desc: trKey("Playback stuttered before, so Smart picture now runs lighter for that kind of video on this computer."),
                            control: .button(trKey("Reset")) { $0.change("playerSmartStepDown", .object([:])) }),
            ], shown: { model in smart(model) && (model.setting("playerSmartStepDown")?.object?.contains { ($0.1.int ?? 0) > 0 } ?? false) }),
            SettingsSection(group: trKey("Finishing"), rows: [
                toggle("playerSmartSharpen", trKey("Sharpen"), trKey("Adaptive sharpening, tuned for each resolution.")),
                toggle("playerSmartLineThinner", trKey("Thinner anime lines"), trKey("Makes line art finer after upscaling. Anime only, with the faithful look.")),
            ], shown: smart),
        ]),
        SettingsTab(id: "anime4k", label: trKey("Anime Shaders"), sections: [
            SettingsSection(view: .note(restNote), shown: smart),
            SettingsSection(
                title: trKey("Anime4K upscaling"),
                subtitle: trKey("Sharpen lines and clean up color gradients in anime. Enable Anime4K to download its shader pack and choose a preset."), rows: [
                    SettingsRow(id: "playerAnime4k", label: trKey("Enable Anime4K"), desc: trKey("Processes video while it plays. Uses extra graphics power."),
                                set: { model, v in
                                    model.change("playerAnime4k", v)
                                    if v == true, model.setting("playerAnime4kFolder")?.string?.isEmpty != false { model.fetchAnime4K() }
                                }),
                    toggle("playerAnime4kAnimeOnly", trKey("Only on anime"), trKey("Skip live-action video. Turn this off to apply Anime4K to all videos."), shown: { $0.flag("playerAnime4k") }),
                ]),
            SettingsSection(group: trKey("Anime4K presets"), rows: [toggle("playerAnime4kMode", trKey("Anime4K presets"))], view: .anime4k, shown: { $0.flag("playerAnime4k") }),
            SettingsSection(title: trKey("Anime upscalers"), rows: packRows(["fsrcnnx", "ravu", "nnedi3"]), view: .shaderPacks(["fsrcnnx", "ravu", "nnedi3"])),
        ]),
        SettingsTab(id: "more", label: trKey("More shaders"), sections: [
            SettingsSection(view: .note(restNote), shown: smart),
            SettingsSection(title: trKey("More picture shaders"),
                            subtitle: trKey("Optional video effects downloaded from their authors. Harbor applies enabled shaders in the order shown below.")),
        ] + ShaderText.stages.map { SettingsSection(group: $0.label, rows: packRows($0.packs), view: .shaderPacks($0.packs)) }),
    ])

    private static func packRows(_ ids: [String]) -> [SettingsRow] {
        ShaderPack.all.filter { ids.contains($0.id) }.map { toggle("shader.\($0.id)", $0.name) }
    }

    // MARK: P2P

    static let torrents = SettingsPage(id: "p2p", label: trKey("P2P & servers"), symbol: "point.3.connected.trianglepath.dotted", more: true, tabs: [
        SettingsTab(id: "engine", label: trKey("Engine"), sections: [
            SettingsSection(title: trKey("Local engine"), subtitle: trKey("Built-in peer-to-peer streaming, served from your own machine."), rows: [
                toggle("p2p.status", trKey("Engine status")), toggle("p2p.restart", trKey("Restart engine")), toggle("p2p.clear", trKey("Clear & restart")),
            ], view: .torrentEngine),
            SettingsSection(group: trKey("P2P streaming"), rows: [
                toggle("torrentsDisabled", trKey("Disable P2P entirely"),
                       trKey("Harbor will not start the P2P engine, contact trackers, or run DHT. Use this if you only want debrid and direct links. Turn off to re-enable P2P streaming.")),
                toggle("directTorrentStream", trKey("Local P2P streaming"),
                       trKey("Let Harbor stream over P2P from this device when a debrid link is unavailable. Turn off to prevent local P2P playback. A configured remote server can still stream them."),
                       shown: { !$0.flag("torrentsDisabled") }),
                toggle("p2pAutoConsent", trKey("Auto-confirm peer-to-peer streaming"),
                       trKey("Start eligible peer-to-peer streams without asking for confirmation each time."), shown: { !$0.flag("torrentsDisabled") && $0.flag("directTorrentStream") }),
                toggle("playerP2pChip", trKey("Show P2P status chip"),
                       trKey("Peers, speed and progress on the player while a P2P stream plays. Sits top left, clear of the exit button."), shown: { !$0.flag("torrentsDisabled") }),
            ]),
        ]),
    ])

    // MARK: Storage

    static let storage = SettingsPage(id: "storage", label: trKey("Storage"), symbol: "internaldrive", more: true, tabs: [
        SettingsTab(id: "video", label: trKey("Video files"), sections: [
            SettingsSection(
                title: trKey("Stream cache"),
                subtitle: trKey("Downloaded peer-to-peer stream files are kept on disk so reopening a title resumes instantly instead of starting over. Control how long they stay and where they live.")),
            SettingsSection(group: trKey("How long files stay"), rows: [
                SettingsRow(id: "streamCacheRetentionHours", label: trKey("Keep cached files for"),
                            desc: trKey("Reopening a title within this window resumes instead of re-downloading."), control: .menu { _ in
                    [SettingsOption(value: 0, label: trKey("Off")), SettingsOption(value: 12, label: tr("{n} hours", ["n": 12]), plain: true)]
                        + [(24, trKey("1 day")), (72, trKey("3 days")), (168, trKey("1 week")), (876_000, trKey("Forever"))].map { SettingsOption(value: JSON($0.0), label: $0.1) }
                }),
                SettingsRow(id: "streamCacheMaxGb", label: trKey("Keep at most"), desc: trKey("Over the cap, the oldest files are deleted first."), control: .menu { _ in
                    [SettingsOption(value: 0, label: trKey("Unlimited"))] + [10, 20, 25, 50, 100].map(gigabytes)
                }),
            ]),
            SettingsSection(group: trKey("Where files live"), rows: [
                SettingsRow(id: "streamCacheDir", label: trKey("Cache location"), desc: trKey("Pick a drive with room to spare. Files already cached stay where they are."),
                            control: .folder { AppPaths.caches.appending(path: "engine").path(percentEncoded: false) }),
                SettingsRow(id: "streamCache.clear", label: trKey("Clear cache now"), desc: trKey("Deletes every cached stream file and restarts the engine."),
                            control: .button(trKey("Clear cache now"), danger: true) { $0.clearStreamCache() }),
            ]),
        ]),
        SettingsTab(id: "caches", label: trKey("Caches"), sections: [
            SettingsSection(title: trKey("Caches"), subtitle: trKey("Safe to clear anytime. Nothing here touches your watch history, library, themes, or sign-ins."),
                            rows: [toggle("cache.pages", trKey("App data cache")), toggle("cache.pictures", trKey("Poster thumbnails"))], view: .caches([.pages, .pictures])),
            SettingsSection(title: trKey("Temporary files"), rows: [toggle("cache.temporary", trKey("Clear temporary files"))], view: .caches([.temporary])),
        ]),
    ])

    // MARK: Player layout

    static let playerLayout = SettingsPage(id: "playerLayout", label: trKey("Player layout"), symbol: "rectangle.3.group", more: true, tabs: [
        SettingsTab(id: "layout", label: trKey("Player layout"), sections: [
            SettingsSection(title: trKey("Control bar"), subtitle: trKey("How the on-screen controls read while you watch."), rows: [
                SettingsRow(id: "layout.timeFormat", label: trKey("Time format"), control: .menu { _ in
                    [("start-end", trKey("Elapsed and total")), ("remaining", trKey("Elapsed and remaining")), ("elapsed-only", trKey("Elapsed only"))]
                        .map { SettingsOption(value: $0.0, label: $0.1) }
                }, get: { .string($0.playerLayout.timeFormat.rawValue) }, set: { model, v in
                    if let t = v.string.flatMap(PlayerLayout.TimeFormat.init(rawValue:)) { model.playerLayout.timeFormat = t }
                }),
                SettingsRow(id: "layout.volumeStyle", label: trKey("Volume control"), desc: trKey("How the volume widget behaves on click and hover."), control: .menu { _ in
                    [("slider", trKey("Slider")), ("vertical", trKey("Vertical")), ("stepper", trKey("Stepper")), ("icon-only", trKey("Icon only"))]
                        .map { SettingsOption(value: $0.0, label: $0.1) }
                }, get: { .string($0.playerLayout.volumeStyle.rawValue) }, set: { model, v in
                    if let s = v.string.flatMap(PlayerLayout.VolumeStyle.init(rawValue:)) { model.playerLayout.volumeStyle = s }
                }),
                toggle("playerScreenLockEnabled", trKey("Player screen lock"),
                       trKey("Show a lock control in the player that blocks mouse, keyboard, remote, and media-key input until you unlock it.")),
                SettingsRow(id: "layout.reset", label: trKey("Reset layout"), desc: trKey("Every control back in its usual place. Edit the layout itself in the player, from its More menu."),
                            control: .button(trKey("Reset")) { $0.playerLayout = .standard }, shown: { $0.playerLayout != .standard }),
            ]),
            SettingsSection(title: trKey("Seek bar"), rows: [
                toggle("seekPreviewEnabled", trKey("Show thumbnail preview on hover"),
                       trKey("Generates a frame on the fly as you scrub the seek bar. Works on debrid streams and local files.")),
            ]),
        ]),
    ])

    // MARK: Relay

    static let relay = SettingsPage(id: "relay", label: trKey("Harbor Relay"), symbol: "antenna.radiowaves.left.and.right", more: true, tabs: [
        SettingsTab(id: "relay", label: trKey("Harbor Relay"), sections: [
            SettingsSection(title: trKey("Watch Together"), subtitle: trKey("Synchronizes playback state between participants in the same room."), rows: [
                toggle("relay", trKey("Harbor's public relay")), toggle("relay", trKey("Use an existing relay")), toggle("relay", trKey("Test connection")),
            ], view: .relay),
        ]),
    ])

    // MARK: Privacy

    static let discord: [SettingsSection] = [
        SettingsSection(title: trKey("Discord Rich Presence"), subtitle: trKey("Control what appears on your Discord profile while you use Harbor."), rows: [
            toggle("discordRichPresence", trKey("Show on Discord"), trKey("Display what you are watching on your Discord profile, with the show poster and a live progress bar. Requires the Discord desktop app to be running.")),
            toggle("discordHideTitle", trKey("Hide the title"), trKey("Show 'Watching something' with no show name or poster."), shown: { $0.flag("discordRichPresence") }),
            toggle("discordShowWhenPaused", trKey("Show while paused"), trKey("Keep the presence visible when playback is paused."), shown: { $0.flag("discordRichPresence") }),
            toggle("discordShowWhenBrowsing", trKey("Show while browsing"), trKey("Display 'Browsing Harbor' when nothing is playing."), shown: { $0.flag("discordRichPresence") }),
            toggle("discordShowPoster", trKey("Show poster"), trKey("Reveal the show or movie artwork. Off keeps the title but hides the poster."), shown: { $0.flag("discordRichPresence") && !$0.flag("discordHideTitle") }),
            toggle("discordShowTimestamp", trKey("Show elapsed time"), trKey("Display the live progress bar showing how far into the title you are."), shown: { $0.flag("discordRichPresence") && !$0.flag("discordHideTitle") }),
        ]),
        SettingsSection(view: .note(trKey("Activity from adult addons is never shown on Discord.")), shown: { $0.flag("discordRichPresence") }),
    ]
}

/// What Play looks at before it streams.
enum PlaysFirst: String { case ask, stream, local }

extension AppModel {
    var playsFirst: PlaysFirst {
        if setting("playbackSourcePreference") == "ask" { return .ask }
        return setting("localPlaybackMode") == "stream" ? .stream : .local
    }

    var playerLayout: PlayerLayout {
        get { _ = extras.layoutChanged; return PlayerModel.keptLayout(self) }
        set { PlayerModel.keep(newValue, in: self); extras.layoutChanged += 1 }
    }

    func fetchAnime4K(again: Bool = false) {
        Task { if let folder = await extras.shaders.fetch("anime4k", again: again) { change("playerAnime4kFolder", .string(folder)) } }
    }

    func clearStreamCache() {
        center.confirm(tr("Clear cache now"), tr("Everything cached is removed. Anything you reopen downloads again from scratch."), tr("Clear cache now")) { [self] in
            do { _ = try await extras.torrents(evenIfOff: true).reset() } catch { center.say(tr("Could not clear this cache. Try again."), bad: true) }
        }
    }
}
