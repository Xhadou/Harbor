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

    /// The ones this app has something to do for.
    public static let all: [Hotkey] = [
        .init(id: "playerClose", group: trKey("Playback"), label: trKey("Close player"), desc: trKey("Exit playback and return to the previous view."), standard: "Escape"),
        .init(id: "playerPlayPause", group: trKey("Playback"), label: trKey("Play / pause"), desc: trKey("Toggle playback."), standard: "Space"),
        .init(id: "playerFullscreen", group: trKey("Playback"), label: trKey("Toggle fullscreen"), desc: trKey("Enter or exit fullscreen."), standard: "f"),
        .init(id: "playerSkipSegment", group: trKey("Playback"), label: trKey("Skip intro / credits"), desc: trKey("Skip the intro, recap, credits or ad that is playing now."), standard: "k"),
        .init(id: "playerUndoSkip", group: trKey("Playback"), label: trKey("Undo skip"), desc: trKey("Jump back to where you were before the last skip, while Undo skip is showing."), standard: "shift+k"),
        .init(id: "playerSeekBack10", group: trKey("Seeking"), label: trKey("Seek back"), desc: trKey("Jump back by the Back seek step set under Behavior."), standard: "ArrowLeft"),
        .init(id: "playerSeekForward10", group: trKey("Seeking"), label: trKey("Seek forward"), desc: trKey("Jump forward by the Forward seek step set under Behavior."), standard: "ArrowRight"),
        .init(id: "playerSeekBackShort", group: trKey("Seeking"), label: trKey("Short seek back"), desc: trKey("Jump back by the shorter Short seek step set under Behavior."), standard: "shift+ArrowLeft"),
        .init(id: "playerSeekForwardShort", group: trKey("Seeking"), label: trKey("Short seek forward"), desc: trKey("Jump forward by the shorter Short seek step set under Behavior."), standard: "shift+ArrowRight"),
        .init(id: "playerSeekBack30", group: trKey("Seeking"), label: trKey("Seek back 30s"), desc: trKey("Jump back thirty seconds."), standard: ","),
        .init(id: "playerSeekForward30", group: trKey("Seeking"), label: trKey("Seek forward 30s"), desc: trKey("Jump forward thirty seconds."), standard: "."),
        .init(id: "playerStart", group: trKey("Seeking"), label: trKey("Jump to start"), desc: trKey("Seek to the beginning."), standard: "Home"),
        .init(id: "playerEnd", group: trKey("Seeking"), label: trKey("Jump to end"), desc: trKey("Seek to the last half second."), standard: "End"),
        .init(id: "playerVolumeUp", group: trKey("Volume"), label: trKey("Volume up"), desc: trKey("Raise volume (hold Shift for big steps)."), standard: "ArrowUp"),
        .init(id: "playerVolumeDown", group: trKey("Volume"), label: trKey("Volume down"), desc: trKey("Lower volume (hold Shift for big steps)."), standard: "ArrowDown"),
        .init(id: "playerMute", group: trKey("Volume"), label: trKey("Toggle mute"), desc: trKey("Mute or unmute audio."), standard: "m"),
        .init(id: "playerSubtitleCycle", group: trKey("Tracks"), label: trKey("Cycle subtitles"), desc: trKey("Cycle through available subtitle tracks."), standard: "s"),
        .init(id: "playerSubtitleCycleBack", group: trKey("Tracks"), label: trKey("Cycle subtitles backward"), desc: trKey("Cycle through subtitle tracks in reverse order."), standard: "shift+s"),
        .init(id: "playerAudioCycle", group: trKey("Tracks"), label: trKey("Cycle audio tracks"), desc: trKey("Switch to the next available audio track."), standard: "d"),
        .init(id: "playerSubDelayDown", group: trKey("Tracks"), label: trKey("Subtitle delay −0.1s"), desc: trKey("Shift subtitle timing earlier (Shift for fine steps)."), standard: "z"),
        .init(id: "playerSubDelayUp", group: trKey("Tracks"), label: trKey("Subtitle delay +0.1s"), desc: trKey("Shift subtitle timing later (Shift for fine steps)."), standard: "x"),
        .init(id: "playerNextEpisode", group: trKey("Navigation"), label: trKey("Next episode"), desc: trKey("Skip to the next episode if available."), standard: "n"),
        .init(id: "playerSpeedDown", group: trKey("Speed"), label: trKey("Speed down"), desc: trKey("Decrease playback speed by 0.25x."), standard: "["),
        .init(id: "playerSpeedUp", group: trKey("Speed"), label: trKey("Speed up"), desc: trKey("Increase playback speed by 0.25x."), standard: "]"),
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

    /// The action a press means. Volume and subtitle delay use Shift for a bigger or finer step, so
    /// they answer to their key with Shift too, unless another action has that.
    public static func action(_ press: String, _ picked: [String: String]) -> String? {
        if let exact = all.first(where: { binding($0, picked) == press }) { return exact.id }
        guard press.contains("shift+") else { return nil }
        let plain = press.replacing("shift+", with: "")
        return all.first { stepped.contains($0.id) && binding($0, picked) == plain }?.id
    }

    private static let stepped: Set<String> = ["playerVolumeUp", "playerVolumeDown", "playerSubDelayDown", "playerSubDelayUp"]

    /// The stored map with `id` on `key`; its default, or nil, leaves nothing stored for it. Every
    /// other entry stays, those of actions this app doesn't have included.
    public static func setting(_ settings: JSON.Object?, _ id: String, to key: String?) -> JSON.Object {
        var map = settings?[field]?.object ?? JSON.Object()
        map[id] = key == nil || key == all.first(where: { $0.id == id })?.standard ? nil : key.map(JSON.string)
        return map
    }

    /// "shift+k" from a pressed key by its web name, the modifiers in the stored order.
    public static func name(_ key: String, control: Bool, shift: Bool, option: Bool, command: Bool) -> String {
        let letter = key.count == 1 && key.first!.isASCII && key.first!.isLetter
        let mods = [(control, "ctrl"), (shift, "shift"), (option, "alt"), (command, "meta")].filter(\.0).map(\.1)
        return (mods + [key == " " ? "Space" : letter ? key.lowercased() : key]).joined(separator: "+")
    }

    /// As a Mac writes it: the modifiers' symbols, then the key.
    public static func label(_ binding: String) -> String {
        guard !binding.isEmpty else { return "" }
        var rest = binding, held: Set<String> = []
        while let mod = ["ctrl", "shift", "alt", "meta"].first(where: { rest.hasPrefix($0 + "+") && rest.count > $0.count + 1 }) {
            held.insert(mod)
            rest.removeFirst(mod.count + 1)
        }
        let symbols = [("ctrl", "⌃"), ("alt", "⌥"), ("shift", "⇧"), ("meta", "⌘")].filter { held.contains($0.0) }.map(\.1).joined()
        return symbols + (names[rest] ?? (rest.count == 1 ? rest.uppercased() : rest))
    }

    private static let names = [
        "Escape": "esc", "Enter": "↩", "Backspace": "⌫", "Tab": "⇥", "ArrowUp": "↑", "ArrowDown": "↓", "ArrowLeft": "←", "ArrowRight": "→",
    ]
}
