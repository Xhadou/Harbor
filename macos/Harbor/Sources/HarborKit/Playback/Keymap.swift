import Foundation

/// What a key does in the player (hotkeys.ts). The raw values are the names Settings keeps a
/// viewer's own keys under.
public enum PlayerAction: String, CaseIterable, Sendable {
    case close = "playerClose"
    case playPause = "playerPlayPause"
    case fullScreen = "playerFullscreen"
    case pictureInPicture = "playerPip"
    case lock = "playerScreenLock"
    case stats = "playerStats"
    case console = "playerConsole"
    case skip = "playerSkipSegment"
    case undoSkip = "playerUndoSkip"
    case crop = "playerCrop"
    case zoomOut = "playerPanscanDown"
    case zoomIn = "playerPanscanUp"
    case screenshot = "playerScreenshot"
    case gif = "playerGifRecord"
    case clip = "playerClipRecord"
    case editLayout = "playerEditLayout"
    case anime4kToggle = "playerAnime4kToggle"
    case anime4kOn = "playerAnime4kOn"
    case anime4kOff = "playerAnime4kOff"
    case seekBack = "playerSeekBack10"
    case seekForward = "playerSeekForward10"
    case seekBackShort = "playerSeekBackShort"
    case seekForwardShort = "playerSeekForwardShort"
    case seekBack30 = "playerSeekBack30"
    case seekForward30 = "playerSeekForward30"
    case frameBack = "playerFrameBack"
    case frameForward = "playerFrameForward"
    case toStart = "playerStart"
    case toEnd = "playerEnd"
    case loopStart = "playerLoopStart"
    case loopEnd = "playerLoopEnd"
    case loopClear = "playerLoopClear"
    case volumeUp = "playerVolumeUp"
    case volumeDown = "playerVolumeDown"
    case mute = "playerMute"
    case subtitles = "playerSubtitleCycle"
    case subtitlesAlt = "playerSubtitleCycleAlt"
    case subtitlesBack = "playerSubtitleCycleBack"
    case audio = "playerAudioCycle"
    case subtitlesSmaller = "playerSubSizeDown"
    case subtitlesLarger = "playerSubSizeUp"
    case subtitlesEarlier = "playerSubDelayDown"
    case subtitlesLater = "playerSubDelayUp"
    case nextEpisode = "playerNextEpisode"
    case previousEpisode = "playerPrevEpisode"
    case slower = "playerSpeedDown"
    case faster = "playerSpeedUp"
    case switchSource = "playerStreamSwitcher"
    case episodes = "playerEpisodePanel"
    case shortcuts = "playerShortcuts"
    case sleepAtEnd = "playerSleep"
    case reload = "playerReloadSource"
    case restartServer = "playerRestartServer"
    case previousChannel = "playerPrevChannel"
    case guide = "playerTvGuide"
    case record = "playerDvr"
}

/// One row of the shortcuts list.
public struct PlayerShortcut: Hashable, Sendable, Identifiable {
    public var action: PlayerAction
    public var group: String
    public var label: String
    public var binding: String
    public var id: String { action.rawValue }
}

/// A key press, spelled the way Settings keeps bindings: "ctrl+shift+k", "ArrowLeft", "Space".
public struct KeyStroke: Hashable, Sendable {
    /// As the web names it: a character with Shift already in it, or a name.
    public var key: String
    /// The character this key gives on a US keyboard, without and with Shift; nil for named keys.
    public var us: (String, String)?
    public var ctrl = false, shift = false, alt = false, meta = false

    public init(key: String, us: (String, String)? = nil, ctrl: Bool = false, shift: Bool = false, alt: Bool = false, meta: Bool = false) {
        self.key = key; self.us = us; self.ctrl = ctrl; self.shift = shift; self.alt = alt; self.meta = meta
    }

    public static func == (a: Self, b: Self) -> Bool { a.binding == b.binding }
    public func hash(into h: inout Hasher) { h.combine(binding) }

    public var binding: String { Self.spell(key, ctrl: ctrl, shift: shift, alt: alt, meta: meta) }

    static func spell(_ key: String, ctrl: Bool, shift: Bool, alt: Bool, meta: Bool) -> String {
        var key = key == " " ? "Space" : key
        // Letters are kept small, so Caps Lock never changes a binding.
        if key.count == 1, let c = key.first, c.isASCII, c.isLetter { key = key.lowercased() }
        return [ctrl ? "ctrl" : nil, shift ? "shift" : nil, alt ? "alt" : nil, meta ? "meta" : nil, key].compactMap { $0 }.joined(separator: "+")
    }

    /// Other spellings a default binding also answers to: layouts put punctuation behind Shift or
    /// not, and letters that are not Latin still sit on a key.
    var fallbacks: [String] {
        guard key.count == 1, let c = key.first else { return [] }
        func both(_ k: String) -> [String] {
            [false, true].map { Self.spell(k, ctrl: ctrl, shift: $0, alt: alt, meta: meta) }
        }
        var out: [String] = []
        if c.isNumber || c.isPunctuation || c.isSymbol { out += both(key) }
        if !c.isASCII, let us {
            if let digit = c.wholeNumberValue, c.isNumber { out += both(String(digit)) }
            out.append(Self.spell(shift ? us.1 : us.0, ctrl: ctrl, shift: shift, alt: alt, meta: meta))
        }
        return out
    }
}

/// The player's keys with the viewer's own on top (the `hotkeys` setting).
public struct Keymap: Sendable {
    private let own: [String: String]

    public init(settings: JSON.Object? = nil) {
        var own: [String: String] = [:]
        for (id, v) in settings?.object("hotkeys") ?? JSON.Object() {
            if let v = v.string, !v.isEmpty { own[id] = v }
        }
        self.own = own
    }

    /// The key an action answers to; empty when the viewer gave its default to something else.
    public func binding(_ action: PlayerAction) -> String {
        if let mine = own[action.rawValue] { return mine }
        let usual = Self.table.first { $0.action == action }?.binding ?? ""
        return own.contains { $0.key != action.rawValue && $0.value == usual } ? "" : usual
    }

    /// These read Shift as "a different step", so they answer with it held too.
    private static let steps: Set<PlayerAction> = [.volumeUp, .volumeDown, .subtitlesEarlier, .subtitlesLater]

    public func action(for stroke: KeyStroke) -> PlayerAction? {
        let exact = stroke.binding
        let all = PlayerAction.allCases
        if let hit = all.first(where: { binding($0) == exact }) { return hit }
        if stroke.shift {
            let plain = KeyStroke.spell(stroke.key, ctrl: stroke.ctrl, shift: false, alt: stroke.alt, meta: stroke.meta)
            if let hit = all.first(where: { Self.steps.contains($0) && binding($0) == plain }) { return hit }
        }
        let others = stroke.fallbacks
        return all.first { own[$0.rawValue] == nil && others.contains(binding($0)) && !binding($0).isEmpty }
    }

    /// The list the player shows on ?, grouped as in Settings, without the actions left out.
    public func groups(without hidden: Set<PlayerAction> = []) -> [(name: String, rows: [PlayerShortcut])] {
        var out: [(name: String, rows: [PlayerShortcut])] = []
        for var row in Self.table where !hidden.contains(row.action) {
            row.binding = binding(row.action)
            if row.binding.isEmpty { continue }
            if let i = out.firstIndex(where: { $0.name == row.group }) { out[i].rows.append(row) } else { out.append((row.group, [row])) }
        }
        return out
    }

    /// "⌃⇧K": the way a Mac writes a shortcut.
    public static func display(_ binding: String) -> String {
        guard !binding.isEmpty else { return "" }
        // The key itself can be "+".
        var parts = binding.split(separator: "+", omittingEmptySubsequences: false).map(String.init)
        if binding.hasSuffix("+") { parts = parts.dropLast(2) + ["+"] }
        let key = parts.last ?? "", mods = parts.dropLast()
        let signs: [String: String] = [
            "Escape": "esc", "Space": tr("Space"), "ArrowUp": "↑", "ArrowDown": "↓", "ArrowLeft": "←", "ArrowRight": "→",
            "Home": "↖", "End": "↘", "Enter": "↩", "Tab": "⇥", "Backspace": "⌫", "Delete": "⌦", "PageUp": "⇞", "PageDown": "⇟",
        ]
        // Shift is already in the character: "?", not "⇧?".
        let typed = key.count == 1 && !(key.first?.isLetter ?? false)
        let order = [("ctrl", "⌃"), ("alt", "⌥"), ("shift", "⇧"), ("meta", "⌘")]
        return order.filter { mods.contains($0.0) && !($0.0 == "shift" && typed) }.map(\.1).joined() + (signs[key] ?? key.uppercased())
    }

    /// In the order of the shortcuts list, which Settings has with more words (Hotkeys.all).
    static let table: [PlayerShortcut] = Hotkeys.all.compactMap { k in
        PlayerAction(rawValue: k.id).map { PlayerShortcut(action: $0, group: k.group, label: k.label, binding: k.standard) }
    }
}
