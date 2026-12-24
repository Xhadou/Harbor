import HarborKit
import SwiftUI

// The rows of what goes on around playback: trailers, downloads, torrents, the caches, shaders, the
// player's layout and Watch Together, each in the released app's place and words.
@MainActor
extension SettingsCatalog {
    // MARK: General

    static let pipStyle = segments(
        "pipBehavior", trKey("Picture in picture style"),
        trKey("Resize shrinks the Harbor window itself, so the app goes with it. Detached moves the video into its own floating window and hands Harbor back to you, so you can keep browsing while it plays."),
        [("resize", trKey("Resize")), ("native", trKey("Detached"))])

    static let pipOnLeave = toggle(
        "pipOnLeave", trKey("Start when you leave Harbor"),
        trKey("Switch to another app or desktop and the film goes on in the small window. Come back and it returns to Harbor."))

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
        SettingsSection(group: trKey("Casting"), rows: [
            SettingsRow(id: "cast.compatibility", label: trKey("Device compatibility"),
                        desc: trKey("Harbor checks the receiving device and uses ffmpeg when the stream needs conversion."), control: .value(trKey("Automatic"))),
        ]),
    ] + bandwidth)

    static let volumePopUp = SettingsSection(title: trKey("Volume pop-up"), rows: [
        toggle("playerVolumeHud", trKey("Volume pop-up while watching"), trKey("Show the volume level when you adjust it with the player controls hidden.")),
        menu("playerVolumeHudPosition", trKey("Pop-up position"), nil,
             [("center", trKey("Center")), ("top", trKey("Top")), ("top-left", trKey("Top left")), ("top-right", trKey("Top right"))], shown: { $0.flag("playerVolumeHud") }),
    ])

    private static let trailerSizes: [(JSON, String)] = [("auto", trKey("Auto")), ("360p", "360p"), ("720p", "720p"), ("1080p", "1080p"), ("best", trKey("Best"))]

    static let trailerTab = SettingsTab(id: "trailers", label: trKey("Trailers"), sections: [
        SettingsSection(title: trKey("Trailer quality"), subtitle: trKey("Choose trailer playback quality."), rows: [
            menu("trailerQuality", trKey("Playback quality"),
                 trKey("How sharp trailers play. Auto follows your connection speed, and the Watch Trailer button targets 1080p. Pick 1080p or Best (up to 4K when the source has it) to force higher. 1080p and Best merge separate video and audio with the bundled ffmpeg, so they take a beat longer to start."), trailerSizes),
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
    private static let stepped: @MainActor (AppModel) -> Bool = { $0.setting("playerSmartStepDown")?.object?.contains { ($0.1.int ?? 0) > 0 } ?? false }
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
                            control: .button(trKey("Reset")) { $0.change("playerSmartStepDown", .object([:])) },
                            says: { stepped($0) ? tr("Playback stuttered before, so Smart picture now runs lighter for that kind of video on this computer.")
                                : tr("If a video stutters, Smart picture runs lighter for that kind of video and remembers it.") },
                            rests: { !stepped($0) }),
            ], shown: smart),
            SettingsSection(group: trKey("Finishing"), rows: [
                toggle("playerSmartSharpen", trKey("Sharpen"), trKey("Adaptive sharpening, tuned for each resolution.")),
                toggle("playerSmartLineThinner", trKey("Thinner anime lines"), trKey("Makes line art finer after upscaling. Anime only, with the faithful look.")),
            ], shown: smart),
            SettingsSection(rows: [], view: .made { _ in AnyView(SmartCreditPart()) }),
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
                    toggle("playerAnime4kIndicator", trKey("Show Anime4K indicator"), trKey("Show a badge and frame rate while Anime4K is running."), shown: { $0.flag("playerAnime4k") }),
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

    static let isStrictRemote: @MainActor (AppModel) -> Bool = { RemoteServer(settings: $0.settings)?.strict == true }

    static let strictRemote = toggle("remoteStreamServerStrict", trKey("Use exclusively (never fall back to local)"),
                                     trKey("If the remote server is unavailable, stop playback instead of streaming over P2P from this device."), shown: { RemoteServer(settings: $0.settings) != nil })

    private static let p2pConsent: SettingsRow = {
        var r = toggle("p2pAutoConsent", trKey("Auto-confirm peer-to-peer streaming"), trKey("Start eligible peer-to-peer streams without asking for confirmation each time."))
        r.says = { $0.flag("torrentsDisabled") ? tr("Nothing left to confirm while P2P is disabled.") : nil }
        return r
    }()

    static let torrents = SettingsPage(id: "p2p", label: trKey("P2P & servers"), symbol: "point.3.connected.trianglepath.dotted", more: true, tabs: [
        SettingsTab(id: "engine", label: trKey("Engine"), sections: [
            SettingsSection(title: trKey("Local engine"), subtitle: trKey("Built-in peer-to-peer streaming, served from your own machine."), rows: [
                toggle("p2p.status", trKey("Engine status")), toggle("p2p.restart", trKey("Restart engine")), toggle("p2p.clear", trKey("Clear & restart")),
                toggle("p2p.test", trKey("Run self-test")), toggle("p2p.copy", trKey("Copy diagnostics")), toggle("p2p.folder", trKey("Reveal engine folder")),
            ], view: .torrentEngine),
            SettingsSection(view: .note(trKey("P2P is disabled. Uncached streams will not play unless they come from a debrid service or a direct link. To use P2P, toggle this off.")),
                            shown: { $0.flag("torrentsDisabled") }),
            SettingsSection(group: trKey("P2P streaming"), rows: [
                toggle("torrentsDisabled", trKey("Disable P2P entirely"),
                       trKey("Harbor will not start the P2P engine, contact trackers, or run DHT. Use this if you only want debrid and direct links. Turn off to re-enable P2P streaming.")),
                locked(locked(toggle("directTorrentStream", trKey("Local P2P streaming"),
                                     trKey("Let Harbor stream over P2P from this device when a debrid link is unavailable. Turn off to prevent local P2P playback. A configured remote server can still stream them.")),
                              trKey("Disabled while strict remote streaming is on"), isStrictRemote),
                       trKey("Disabled because P2P is disabled above")) { $0.flag("torrentsDisabled") },
                p2pConsent,
            ]),
            SettingsSection(group: trKey("Behavior"), rows: [
                toggle("playerP2pChip", trKey("Show P2P status chip"),
                       trKey("Peers, speed and progress on the player while a P2P stream plays. Sits top left, clear of the exit button.")),
                toggle("keepStreamDownloadsInBackground", trKey("Keep downloading after you leave"),
                       trKey("When off, a P2P transfer stops the moment you close or switch the stream, so nothing keeps downloading in the background. Turn on to let it keep going after you leave; manage or pause those from the Downloads tab.")),
                toggle("deferTorrentEngine", trKey("Only start the P2P engine when needed"),
                       trKey("Harbor normally starts its P2P engine at launch so the first P2P stream connects faster. That keeps a DHT node running and talking to the network even when you are not watching anything. Turn this on if you are on a metered or limited connection: the engine then starts the first time you actually play a P2P stream. Takes effect next launch.")),
            ]),
        ]),
        SettingsTab(id: "server", label: trKey("Server"), sections: [
            SettingsSection(title: trKey("Your streaming server address"),
                            subtitle: trKey("To stream from this computer on another device, copy its local network address and enter it in Remote streaming server on that device."),
                            rows: [toggle("server.state", trKey("Streaming server")), toggle("server.address", trKey("Addresses"))], view: .made { AnyView(ServerAddressPart(model: $0)) }),
            SettingsSection(title: trKey("Remote streaming server"),
                            subtitle: trKey("Point Harbor at a streaming server on another machine, like the Stremio service on a home server. P2P streams download and play from that machine instead of this one."),
                            rows: [toggle("remoteStreamServerUrl", trKey("Server address")), strictRemote, toggle("remote.test", trKey("Test connection"))], view: .made { AnyView(RemoteServerPart(model: $0)) }),
        ]),
    ])

    // MARK: Storage

    static let storage = SettingsPage(id: "storage", label: trKey("Storage"), symbol: "internaldrive", more: true, tabs: [
        SettingsTab(id: "overview", label: trKey("Overview"), sections: [
            SettingsSection(title: trKey("Storage overview"),
                            subtitle: trKey("Review local app data and caches. Cached pages rebuild as you browse; temporary video files are managed separately."),
                            rows: [toggle("storage.used", trKey("Space in use"))], view: .made { AnyView(StorageOverviewPart(model: $0)) }),
        ]),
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
                toggle("deleteWatchedDownloads", trKey("Delete after I finish watching"),
                       trKey("When you finish an episode or movie, remove its downloaded file right away. Something you stop partway through is kept so you can resume.")),
            ]),
            SettingsSection(group: trKey("Where files live"), rows: [
                SettingsRow(id: "streamCacheDir", label: trKey("Cache location"), desc: trKey("Pick a drive with room to spare. Files already cached stay where they are."),
                            control: .folder { AppPaths.caches.appending(path: "engine").path(percentEncoded: false) }),
                SettingsRow(id: "streamCache.clear", label: trKey("Clear cache now"), desc: trKey("Deletes every cached stream file and restarts the engine."),
                            control: .button(trKey("Clear cache now"), danger: true) { $0.clearStreamCache() }),
            ]),
            liveCaches,
        ]),
        SettingsTab(id: "caches", label: trKey("Caches"), sections: [
            SettingsSection(title: trKey("Caches"), subtitle: trKey("Safe to clear anytime. Nothing here touches your watch history, library, themes, or sign-ins."),
                            rows: [toggle("cache.pages", trKey("App data cache")), toggle("cache.pictures", trKey("Poster thumbnails"))], view: .caches([.pages, .pictures])),
            SettingsSection(rows: [toggle("cache.sources", trKey("Stream picker cache")), toggle("cache.dead", trKey("Dead stream marks")), toggle("cache.continue", trKey("Continue Watching suggestions cache"))],
                            view: .made { AnyView(RememberedPart(model: $0)) }),
            SettingsSection(title: trKey("Temporary files"), rows: [toggle("cache.temporary", trKey("Clear temporary files"))], view: .caches([.temporary])),
            SettingsSection(view: .note(trKey("Video downloads are managed on the Downloads page."))),
        ]),
    ])

    // MARK: Player layout

    static let playerLayout = SettingsPage(id: "playerLayout", label: trKey("Player layout"), symbol: "rectangle.3.group", more: true, tabs: [
        SettingsTab(id: "layout", label: trKey("Player layout"), sections: layoutHead + [
            SettingsSection(title: trKey("Control bar"), subtitle: trKey("How the on-screen controls read while you watch."), rows: [
                SettingsRow(id: "layout.timeFormat", label: trKey("Time format"), control: .menu { _ in
                    [("start-end", trKey("Elapsed and total")), ("remaining", trKey("Elapsed and remaining")), ("elapsed-only", trKey("Elapsed only"))]
                        .map { SettingsOption(value: $0.0, label: $0.1) }
                }, get: { .string($0.playerLayout.timeFormat.rawValue) }, set: { model, v in
                    if let t = v.string.flatMap(PlayerLayout.TimeFormat.init(rawValue:)) { model.playerLayout.timeFormat = t }
                }, says: { tr($0.playerLayout.timeFormat.means) }),
                SettingsRow(id: "layout.volumeStyle", label: trKey("Volume control"), control: .menu { _ in
                    [("slider", trKey("Slider")), ("vertical", trKey("Vertical")), ("stepper", trKey("Stepper")), ("icon-only", trKey("Icon only"))]
                        .map { SettingsOption(value: $0.0, label: $0.1) }
                }, get: { .string($0.playerLayout.volumeStyle.rawValue) }, set: { model, v in
                    if let s = v.string.flatMap(PlayerLayout.VolumeStyle.init(rawValue:)) { model.playerLayout.volumeStyle = s }
                }, says: { tr($0.playerLayout.volumeStyle.means) }),
                SettingsRow(id: "layout.reset", label: trKey("Reset layout"), desc: trKey("Every control back in its usual place. Edit the layout itself in the player, from its More menu."),
                            control: .button(trKey("Reset")) { $0.askToResetLayout() }, shown: { $0.playerLayout != .standard($0.layoutStyle) }),
            ]),
        ] + advisory + filmClock + seekBar),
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

    static let webPages = SettingsSection(rows: [
        SettingsRow(id: "blockTrackers", label: trKey("Block ads & trackers"), says: {
            ($0.flag("blockTrackers") ? tr("Watching for ad, analytics, and tracking requests. Harbor itself sends zero telemetry.") : tr("Ad, analytics, and tracking requests pass through untouched."))
                + " " + tr("This is about the web pages addons are set up on, the only ones shown inside Harbor.")
        }),
    ])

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

/// Whether a download is played before anything is asked or streamed. Two of the released app's
/// settings say it between them: where Play looks first, and `localPlaybackMode`.
enum PlaysFirst: String { case ask, stream, local }

extension AppModel {
    var playsFirst: PlaysFirst {
        switch playbackPlace {
        case .ask: .ask
        case .homeServer: .stream
        case .online, .local: setting("localPlaybackMode") == "stream" ? .stream : .local
        }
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
