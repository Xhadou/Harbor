import Foundation

/// Where the player's controls sit (player-chrome.ts): the Mac's own bar, with its extras in one
/// More menu, until the viewer moves things in the layout editor.
public struct PlayerLayout: Hashable, Sendable {
    public enum Control: String, CaseIterable, Sendable {
        case back, volume, download, cast, pip, screenshot
        case fullScreen = "fullscreen"
        case title = "title-info"
        case clock = "local-time"
        case elapsed = "time-start"
        case remaining = "time-end"
        case previous = "prev-episode"
        case seekBack = "seek-back"
        case play = "play-pause"
        case seekForward = "seek-forward"
        case next = "next-episode"
        case sources = "pick-another"
        case audio = "audio-menu"
        case subtitles = "subtitle-menu"
        case speed = "speed-menu"
        case chapters = "chapter-menu"
        case picture = "aspect-menu"
        case shaders = "shader-menu"
        case hdr = "hdr-toggle"
        case more = "more-menu"

        public var label: String {
            switch self {
            case .back: trKey("Back")
            case .title: trKey("Title & info")
            case .clock: trKey("Local time")
            case .elapsed: trKey("Time elapsed")
            case .remaining: trKey("Time remaining or duration")
            case .volume: trKey("Volume")
            case .download: trKey("Download")
            case .previous: trKey("Previous episode")
            case .seekBack: trKey("Seek back")
            case .play: trKey("Play / Pause")
            case .seekForward: trKey("Seek forward")
            case .next: trKey("Next episode")
            case .sources: trKey("Switch stream")
            case .audio: trKey("Audio tracks")
            case .subtitles: trKey("Subtitles")
            case .speed: trKey("Playback speed")
            case .chapters: trKey("Chapters")
            case .picture: trKey("Picture (adjustments & aspect)")
            case .shaders: trKey("Shaders (Anime4K + installed)")
            case .hdr: trKey("HDR to SDR toggle")
            case .screenshot: trKey("Screenshot")
            case .pip: trKey("Picture-in-picture")
            case .cast: trKey("Cast")
            case .more: trKey("More")
            case .fullScreen: trKey("Fullscreen")
            }
        }

        /// The play button stays: a bar without it would leave a mouse nothing to press.
        public var canHide: Bool { self != .play && self != .back }
    }

    public enum Slot: String, CaseIterable, Sendable {
        case topLeft = "top-left", topRight = "top-right", seekLeading = "seek-leading", seekTrailing = "seek-trailing"
        case bottomLeft = "bottom-left", bottomCenter = "bottom-center", bottomRight = "bottom-right"
    }

    public enum VolumeStyle: String, CaseIterable, Sendable { case slider, vertical, stepper, iconOnly = "icon-only" }
    public enum TimeFormat: String, CaseIterable, Sendable { case startEnd = "start-end", remaining, elapsedOnly = "elapsed-only" }

    /// In order, by place; what is in none of them is hidden.
    public private(set) var slots: [Slot: [Control]]
    public var volumeStyle = VolumeStyle.slider
    public var timeFormat = TimeFormat.startEnd

    public static let standard = PlayerLayout()

    public init() {
        slots = [
            .topLeft: [.back, .title], .topRight: [.clock], .seekLeading: [.elapsed], .seekTrailing: [.remaining],
            .bottomLeft: [.volume], .bottomCenter: [.previous, .seekBack, .play, .seekForward, .next],
            .bottomRight: [.sources, .audio, .subtitles, .speed, .pip, .cast, .more, .fullScreen],
        ]
    }

    public subscript(_ slot: Slot) -> [Control] { slots[slot] ?? [] }

    public var hidden: [Control] {
        let shown = Set(slots.values.flatMap { $0 })
        return Control.allCases.filter { !shown.contains($0) }
    }

    public func slot(of c: Control) -> Slot? { slots.first { $0.value.contains(c) }?.key }

    /// Puts a control into a place, before another or at its end; nil hides it.
    public mutating func move(_ c: Control, to slot: Slot?, before: Control? = nil) {
        if slot == nil, !c.canHide { return }
        guard before != c else { return }
        for k in slots.keys { slots[k]?.removeAll { $0 == c } }
        guard let slot else { return }
        var list = slots[slot] ?? []
        list.insert(c, at: before.flatMap { list.firstIndex(of: $0) } ?? list.count)
        slots[slot] = list
    }

    /// What More lists: the extras the bar doesn't show, so hiding one never makes it unreachable.
    public static let extras: [Control] = [.chapters, .picture, .shaders, .screenshot, .download]
    public var moreRows: [Control] { Self.extras.filter { slot(of: $0) == nil } }

    // MARK: Kept as the current app keeps it

    public init?(json: JSON?) {
        self.init()
        guard let o = json?.object, let list = o["controls"]?.array else { return nil }
        var found: [Slot: [(order: Double, control: Control)]] = [:]
        var seen = Set<Control>()
        for item in list {
            guard let c = item["id"]?.string.flatMap(Control.init(rawValue:)), seen.insert(c).inserted else { continue }
            guard item["hidden"]?.bool != true || !c.canHide, let slot = item["slot"]?.string.flatMap(Slot.init(rawValue:)) else { continue }
            found[slot, default: []].append((item["order"]?.double ?? 0, c))
        }
        // A control newer than the saved layout keeps its usual place.
        let usual = Self.standard
        slots = found.mapValues { $0.sorted { $0.order < $1.order }.map(\.control) }
        for c in Control.allCases where !seen.contains(c) { if let s = usual.slot(of: c) { slots[s, default: []].append(c) } }
        if let v = o["options"]?["volumeStyle"]?.string.flatMap(VolumeStyle.init(rawValue:)) { volumeStyle = v }
        if let t = o["options"]?["timeFormat"]?.string.flatMap(TimeFormat.init(rawValue:)) { timeFormat = t }
    }

    public var json: JSON {
        var list: [JSON] = []
        for slot in Slot.allCases {
            for (i, c) in self[slot].enumerated() { list.append(["id": .string(c.rawValue), "slot": .string(slot.rawValue), "order": JSON(i * 10)]) }
        }
        for c in hidden { list.append(["id": .string(c.rawValue), "slot": .string((Self.standard.slot(of: c) ?? .bottomRight).rawValue), "order": 90, "hidden": true]) }
        return ["controls": .array(list), "options": ["volumeStyle": .string(volumeStyle.rawValue), "timeFormat": .string(timeFormat.rawValue)]]
    }
}

/// The name of a picture taken from the film: "Show S01E02 - 20261222_101500_123 - 12m05s.png".
public func captureName(title: String, season: Int?, episode: Int?, at positionSec: Double, date: Date = .now, timeZone: TimeZone = .current) -> String {
    let s = Int(max(0, positionSec).rounded())
    return "\(captureName(title: title, season: season, episode: episode, date: date, timeZone: timeZone)) - \(s / 60)m\(String(format: "%02d", s % 60))s.png"
}

public func captureName(title: String, season: Int?, episode: Int?, date: Date = .now, timeZone: TimeZone = .current) -> String {
    var name = title
    if let season, let episode { name += String(format: " S%02dE%02d", season, episode) }
    name = String(name.replacing(/[<>:"\/\\|?*\x00-\x1F]/, with: "_").prefix(80))
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.timeZone = timeZone
    f.dateFormat = "yyyyMMdd_HHmmss_SSS"
    return "\(name.isEmpty ? "Harbor" : name) - \(f.string(from: date))"
}
