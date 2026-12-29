import Foundation

/// A shortcut the player answers to. Its id, name and default are the current app's (hotkeys.ts),
/// so a key picked in one app works in the other.
public struct Hotkey: Sendable, Identifiable {
    public let id: String
    public let group: String
    public let label: String
    public let desc: String
    public let standard: String
}

/// Shortcuts and the keys picked for them, stored as `hotkeys` ("shift+k", "Space", "ArrowLeft").
public enum Hotkeys {
    public static let field = "hotkeys"

    /// Outside the player.
    public static let app: [Hotkey] = [
        .init(id: "globalSearchFocus", group: trKey("Global"), label: trKey("Focus search"), desc: trKey("Jump to the top-bar search from anywhere."), standard: "/"),
        .init(id: "globalSettingsOpen", group: trKey("Global"), label: trKey("Open settings"), desc: trKey("Open Harbor's settings outside playback."), standard: "ctrl+s"),
    ]
    public static let everything = app + all

    /// The player's, those this app has something to do for.
    public static let all: [Hotkey] = [
        .init(id: "playerClose", group: trKey("Playback"), label: trKey("Close player"), desc: trKey("Exit playback and return to the previous view."), standard: "Escape"),
        .init(id: "playerPlayPause", group: trKey("Playback"), label: trKey("Play / pause"), desc: trKey("Toggle playback."), standard: "Space"),
        .init(id: "playerFullscreen", group: trKey("Playback"), label: trKey("Toggle fullscreen"), desc: trKey("Enter or exit fullscreen."), standard: "f"),
        .init(id: "playerPip", group: trKey("Playback"), label: trKey("Picture-in-picture"), desc: trKey("Pop the video into a small always-on-top window, or restore it."), standard: "u"),
        .init(id: "playerScreenLock", group: trKey("Playback"), label: trKey("Lock player controls"), desc: trKey("Block mouse and keyboard input until you unlock the player."), standard: "meta+l"),
        .init(id: "playerStats", group: trKey("Playback"), label: trKey("Toggle stats overlay"), desc: trKey("Show or hide the playback stats overlay."), standard: "i"),
        .init(id: "playerConsole", group: trKey("Playback"), label: trKey("Playback console"), desc: trKey("Show mpv's log over the video and a line to type its options into."), standard: "`"),
        .init(id: "playerSkipSegment", group: trKey("Playback"), label: trKey("Skip intro / credits"), desc: trKey("Skip the intro, recap, credits or ad that is playing now."), standard: "k"),
        .init(id: "playerUndoSkip", group: trKey("Playback"), label: trKey("Undo skip"), desc: trKey("Jump back to where you were before the last skip, while Undo skip is showing."), standard: "shift+k"),
        .init(id: "playerCrop", group: trKey("Playback"), label: trKey("Cycle aspect / crop"), desc: trKey("Cycle aspect and crop modes: Fit, Fill, Zoom, 16:9, 4:3, Original."), standard: "v"),
        .init(id: "playerPanscanDown", group: trKey("Playback"), label: trKey("Zoom out"), desc: trKey("Step zoom out to restore baked-in black bars (Zoom mode)."), standard: "-"),
        .init(id: "playerPanscanUp", group: trKey("Playback"), label: trKey("Zoom in"), desc: trKey("Step zoom in to crop baked-in black bars (Zoom mode)."), standard: "="),
        .init(id: "playerScreenshot", group: trKey("Playback"), label: trKey("Screenshot"), desc: trKey("Save the current frame (video only, no subtitles) as a PNG to Pictures/Harbor."), standard: "p"),
        .init(id: "playerGifRecord", group: trKey("Playback"), label: trKey("Record GIF"), desc: trKey("Start or stop recording a GIF of the video (no subtitles). Saves to Pictures/Harbor."), standard: "o"),
        .init(id: "playerClipRecord", group: trKey("Playback"), label: trKey("Save video clip"), desc: trKey("Save the last 30 seconds as a video clip with audio, choosing subtitles on or off. Saves to Pictures/Harbor."), standard: "c"),
        .init(id: "playerEditLayout", group: trKey("Panels"), label: trKey("Edit player layout"), desc: trKey("Open the layout editor over the video, without leaving playback."), standard: "ctrl+e"),
        .init(id: "playerAnime4kToggle", group: trKey("Playback"), label: trKey("Toggle Anime4K"), desc: trKey("Turn Anime4K upscaling on (auto) or off. Only active when shaders are available."), standard: "a"),
        .init(id: "playerAnime4kOn", group: trKey("Playback"), label: trKey("Anime4K on"), desc: trKey("Turn Anime4K upscaling on. Only active when shaders are available."), standard: "ctrl+1"),
        .init(id: "playerAnime4kOff", group: trKey("Playback"), label: trKey("Anime4K off"), desc: trKey("Turn Anime4K upscaling off."), standard: "ctrl+0"),
        .init(id: "playerSeekBack10", group: trKey("Seeking"), label: trKey("Seek back"), desc: trKey("Jump back by the Back seek step set under Behavior."), standard: "ArrowLeft"),
        .init(id: "playerSeekForward10", group: trKey("Seeking"), label: trKey("Seek forward"), desc: trKey("Jump forward by the Forward seek step set under Behavior."), standard: "ArrowRight"),
        .init(id: "playerSeekBackShort", group: trKey("Seeking"), label: trKey("Short seek back"), desc: trKey("Jump back by the shorter Short seek step set under Behavior."), standard: "shift+ArrowLeft"),
        .init(id: "playerSeekForwardShort", group: trKey("Seeking"), label: trKey("Short seek forward"), desc: trKey("Jump forward by the shorter Short seek step set under Behavior."), standard: "shift+ArrowRight"),
        .init(id: "playerSeekBack30", group: trKey("Seeking"), label: trKey("Seek back 30s"), desc: trKey("Jump back thirty seconds."), standard: ","),
        .init(id: "playerSeekForward30", group: trKey("Seeking"), label: trKey("Seek forward 30s"), desc: trKey("Jump forward thirty seconds."), standard: "."),
        .init(id: "playerFrameBack", group: trKey("Seeking"), label: trKey("Previous frame"), desc: trKey("Step back one frame and pause. Frame-accurate on mpv."), standard: "shift+<"),
        .init(id: "playerFrameForward", group: trKey("Seeking"), label: trKey("Next frame"), desc: trKey("Step forward one frame and pause. Frame-accurate on mpv."), standard: "shift+>"),
        .init(id: "playerStart", group: trKey("Seeking"), label: trKey("Jump to start"), desc: trKey("Seek to the beginning."), standard: "Home"),
        .init(id: "playerEnd", group: trKey("Seeking"), label: trKey("Jump to end"), desc: trKey("Seek to the last half second."), standard: "End"),
        .init(id: "playerLoopStart", group: trKey("Seeking"), label: trKey("Set loop start (A)"), desc: trKey("Mark where the A-B loop starts."), standard: "shift+i"),
        .init(id: "playerLoopEnd", group: trKey("Seeking"), label: trKey("Set loop end (B)"), desc: trKey("Mark where the A-B loop ends; playback then repeats between the two marks."), standard: "shift+o"),
        .init(id: "playerLoopClear", group: trKey("Seeking"), label: trKey("Clear A-B loop"), desc: trKey("Clear the A-B loop and play on normally."), standard: "shift+l"),
        .init(id: "playerVolumeUp", group: trKey("Volume"), label: trKey("Volume up"), desc: trKey("Raise volume (hold Shift for big steps)."), standard: "ArrowUp"),
        .init(id: "playerVolumeDown", group: trKey("Volume"), label: trKey("Volume down"), desc: trKey("Lower volume (hold Shift for big steps)."), standard: "ArrowDown"),
        .init(id: "playerMute", group: trKey("Volume"), label: trKey("Toggle mute"), desc: trKey("Mute or unmute audio."), standard: "m"),
        .init(id: "playerSubtitleCycle", group: trKey("Tracks"), label: trKey("Cycle subtitles"), desc: trKey("Cycle through available subtitle tracks."), standard: "s"),
        .init(id: "playerSubtitleCycleAlt", group: trKey("Tracks"), label: trKey("Cycle subtitles (alt)"), desc: trKey("A second binding for the same action so muscle memory survives."), standard: "c"),
        .init(id: "playerSubtitleCycleBack", group: trKey("Tracks"), label: trKey("Cycle subtitles backward"), desc: trKey("Cycle through subtitle tracks in reverse order."), standard: "shift+s"),
        .init(id: "playerAudioCycle", group: trKey("Tracks"), label: trKey("Cycle audio tracks"), desc: trKey("Switch to the next available audio track."), standard: "d"),
        .init(id: "playerSubSizeDown", group: trKey("Tracks"), label: trKey("Smaller subtitles"), desc: trKey("Decrease the subtitle text size."), standard: "shift+{"),
        .init(id: "playerSubSizeUp", group: trKey("Tracks"), label: trKey("Larger subtitles"), desc: trKey("Increase the subtitle text size."), standard: "shift+}"),
        .init(id: "playerSubDelayDown", group: trKey("Tracks"), label: trKey("Subtitle delay −0.1s"), desc: trKey("Shift subtitle timing earlier (Shift for fine steps)."), standard: "z"),
        .init(id: "playerSubDelayUp", group: trKey("Tracks"), label: trKey("Subtitle delay +0.1s"), desc: trKey("Shift subtitle timing later (Shift for fine steps)."), standard: "x"),
        .init(id: "playerNextEpisode", group: trKey("Navigation"), label: trKey("Next episode"), desc: trKey("Skip to the next episode if available."), standard: "n"),
        .init(id: "playerPrevEpisode", group: trKey("Navigation"), label: trKey("Previous episode"), desc: trKey("Skip to the previous episode if available."), standard: "b"),
        .init(id: "playerPrevChannel", group: trKey("Navigation"), label: trKey("Previous channel"), desc: trKey("Jump back to the last live channel you watched (live TV only)."), standard: "h"),
        .init(id: "playerSpeedDown", group: trKey("Speed"), label: trKey("Speed down"), desc: trKey("Decrease playback speed by 0.25x."), standard: "["),
        .init(id: "playerSpeedUp", group: trKey("Speed"), label: trKey("Speed up"), desc: trKey("Increase playback speed by 0.25x."), standard: "]"),
        .init(id: "playerStreamSwitcher", group: trKey("Panels"), label: trKey("Stream switcher"), desc: trKey("Open or close the in-player stream switcher."), standard: "w"),
        .init(id: "playerEpisodePanel", group: trKey("Panels"), label: trKey("Up next / episodes"), desc: trKey("Open or close the episode panel."), standard: "e"),
        .init(id: "playerTvGuide", group: trKey("Panels"), label: trKey("TV guide"), desc: trKey("Open or close the live TV guide (live channels only)."), standard: "g"),
        .init(id: "playerDvr", group: trKey("Panels"), label: trKey("DVR / record"), desc: trKey("Open or close the live TV recorder (live channels only)."), standard: "r"),
        .init(id: "playerShortcuts", group: trKey("Panels"), label: trKey("Show keyboard shortcuts"), desc: trKey("Show or hide the list of player shortcuts."), standard: "shift+?"),
        .init(id: "playerSleep", group: trKey("Panels"), label: trKey("Sleep at end of episode"), desc: trKey("Toggle a sleep timer that pauses when this episode ends."), standard: "l"),
        .init(id: "playerReloadSource", group: trKey("Recovery"), label: trKey("Reload source"), desc: trKey("Re-open the stream you are watching and pick it back up where you left off."), standard: "ctrl+alt+r"),
        .init(id: "playerRestartServer", group: trKey("Recovery"), label: trKey("Restart streaming server"), desc: trKey("Restart Harbor's own streaming server, then reload the stream once it is back. Desktop only."), standard: "ctrl+alt+s"),
    ]

    public static func picked(_ settings: JSON.Object?) -> [String: String] {
        var out: [String: String] = [:]
        for (id, key) in settings?[field]?.object ?? JSON.Object() { if let k = key.string, !k.isEmpty { out[id] = k } }
        return out
    }

    /// The key an action answers to; "" when its default went to another action.
    public static func binding(_ key: Hotkey, _ picked: [String: String]) -> String {
        if let own = picked[key.id] { return own }
        return picked.contains { $0.key != key.id && $0.value == key.standard } ? "" : key.standard
    }

    /// The stored map with `id` on `key`; its default, or nil, leaves nothing stored for it. Every
    /// other entry stays, those of actions this app doesn't have included.
    public static func setting(_ settings: JSON.Object?, _ id: String, to key: String?) -> JSON.Object {
        var map = settings?[field]?.object ?? JSON.Object()
        map[id] = key == nil || key == everything.first(where: { $0.id == id })?.standard ? nil : key.map(JSON.string)
        return map
    }

    /// "shift+k" from a pressed key by its web name, the modifiers in the stored order.
    public static func name(_ key: String, control: Bool, shift: Bool, option: Bool, command: Bool) -> String {
        let letter = key.count == 1 && key.first!.isASCII && key.first!.isLetter
        let mods = [(control, "ctrl"), (shift, "shift"), (option, "alt"), (command, "meta")].filter(\.0).map(\.1)
        return (mods + [key == " " ? "Space" : letter ? key.lowercased() : key]).joined(separator: "+")
    }
}
