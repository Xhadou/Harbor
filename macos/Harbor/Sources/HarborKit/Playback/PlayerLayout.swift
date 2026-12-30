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

        /// What it can look like, for a picture of one's own; empty where it always looks the same.
        public var states: [String] {
            switch self {
            case .play: ["playing", "paused"]
            case .fullScreen: ["fullscreen", "windowed"]
            case .cast: ["connected", "idle"]
            case .pip: ["active", "inactive"]
            case .download: ["idle", "downloading", "complete", "error"]
            default: []
            }
        }

        public static let drawable: Set<Control> = [.back, .play, .seekBack, .seekForward, .previous, .next, .sources, .download, .pip, .cast, .fullScreen]

        /// The play button stays: a bar without it would leave a mouse nothing to press.
        public var canHide: Bool { self != .play && self != .back }
    }

    public enum Slot: String, CaseIterable, Sendable {
        case topLeft = "top-left", topRight = "top-right", seekLeading = "seek-leading", seekTrailing = "seek-trailing"
        case bottomLeft = "bottom-left", bottomCenter = "bottom-center", bottomRight = "bottom-right"

        public var label: String {
            switch self {
            case .topLeft: trKey("Top · left")
            case .topRight: trKey("Top · right")
            case .seekLeading: trKey("Above bar · left")
            case .seekTrailing: trKey("Above bar · right")
            case .bottomLeft: trKey("Bottom · left")
            case .bottomCenter: trKey("Bottom · center")
            case .bottomRight: trKey("Bottom · right")
            }
        }
    }

    public enum VolumeStyle: String, CaseIterable, Sendable { case slider, vertical, stepper, iconOnly = "icon-only" }
    public enum TimeFormat: String, CaseIterable, Sendable { case startEnd = "start-end", remaining, elapsedOnly = "elapsed-only" }

    /// What floats over the film beside the bars, and where: the left and the right are the screen's.
    public enum Panel: String, CaseIterable, Sendable {
        case avatars, chat, episodes

        public var label: String {
            switch self {
            case .avatars: trKey("Viewer avatars")
            case .chat: trKey("Chat")
            case .episodes: trKey("Next-up episodes tab")
            }
        }

        /// The episodes stand at an edge, not in a corner.
        public var atEdge: Bool { self == .episodes }
        public var usual: Slot { self == .chat ? .bottomLeft : .topRight }
        public static let corners: [Slot] = [.topLeft, .topRight, .bottomLeft, .bottomRight]
    }

    public struct Placement: Hashable, Sendable {
        public var corner: Slot
        public var hidden = false
        public var isLeft: Bool { corner == .topLeft || corner == .bottomLeft }
        public var isTop: Bool { corner == .topLeft || corner == .topRight }
    }

    private var panels: [Panel: Placement] = [:]

    public subscript(_ p: Panel) -> Placement {
        get { panels[p] ?? Placement(corner: p.usual) }
        set { panels[p] = newValue == Placement(corner: p.usual) ? nil : newValue }
    }

    /// Previous and next with their word beside the arrow, or without it.
    public enum Size: String, CaseIterable, Sendable { case auto, full, condensed }
    public private(set) var sizes: [Control: Size] = [:]
    public static let sized: Set<Control> = [.previous, .next]
    public mutating func setSize(_ c: Control, _ s: Size) { if Self.sized.contains(c) { sizes[c] = s == .auto ? nil : s } }

    /// Harbor's own order, or Stremio's.
    public enum Style: String, CaseIterable, Sendable { case standard = "default", stremio }
    public private(set) var style = Style.standard

    /// Pictures of the viewer's own as data addresses, by control or "control:state".
    public private(set) var icons: [String: String] = [:]

    public func icon(_ c: Control, _ state: String? = nil) -> String? { state.flatMap { icons["\(c.rawValue):\($0)"] } ?? icons[c.rawValue] }

    public mutating func setIcon(_ c: Control, _ state: String?, _ address: String?) {
        icons[state.map { "\(c.rawValue):\($0)" } ?? c.rawValue] = address.flatMap { Self.isIcon($0) ? $0 : nil }
    }

    mutating func drop(icon key: String) { icons[key] = nil }

    static func isIcon(_ s: String) -> Bool { s.contains(/^data:image\/(png|jpe?g|webp|gif|svg\+xml)[;,]/.ignoresCase()) }

    /// The control of an icon's key, where it is one of ours.
    private static func drawn(_ key: String) -> Bool {
        let parts = key.split(separator: ":", maxSplits: 1).map(String.init)
        guard let c = parts.first.flatMap(Control.init(rawValue:)) else { return false }
        return parts.count == 1 || c.states.contains(parts[1])
    }

    /// In order, by place; what is in none of them is hidden.
    public private(set) var slots: [Slot: [Control]]
    public var volumeStyle = VolumeStyle.slider
    public var timeFormat = TimeFormat.startEnd

    public static let standard = PlayerLayout()
    public static func standard(_ style: Style) -> PlayerLayout { PlayerLayout(style: style) }

    public init(style: Style = .standard) {
        self.style = style
        // More stays on Stremio's bar too: it holds what neither bar shows.
        slots = style == .stremio ? [
            .topLeft: [.back, .title], .topRight: [.fullScreen, .clock], .bottomLeft: [.play, .volume, .elapsed, .remaining],
            .bottomCenter: [.previous, .seekBack, .seekForward, .next], .bottomRight: [.speed, .audio, .subtitles, .cast, .sources, .pip, .more],
        ] : [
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

    /// At an end of the seek bar.
    public func isBeside(_ c: Control) -> Bool { [.seekLeading, .seekTrailing].contains(slot(of: c)) }
    public func slot(of c: Control) -> Slot? { slots.first { $0.value.contains(c) }?.key }

    /// The title at its usual place is drawn over the timeline, clear of the window's own buttons; what is kept says
    /// "top-left", which the React edition reads too. Moved anywhere else it stands there.
    public var titleOverLine: Bool { self[.topLeft].contains(.title) }
    /// Where a control is seen to stand.
    public func place(of c: Control) -> Slot? { c == .title && titleOverLine ? .seekLeading : slot(of: c) }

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

    public init?(json: JSON?, style: Style = .standard) {
        self.init(style: style)
        guard let o = json?.object else { return nil }
        for (k, v) in o.object("customIcons") ?? [:] { if let v = v.string, Self.isIcon(v), Self.drawn(k) { icons[k] = v } }
        if let v = o["options"]?["volumeStyle"]?.string.flatMap(VolumeStyle.init(rawValue:)) { volumeStyle = v }
        if let t = o["options"]?["timeFormat"]?.string.flatMap(TimeFormat.init(rawValue:)) { timeFormat = t }
        for p in Panel.allCases {
            guard let kept = o["panels"]?[p.rawValue]?.object else { continue }
            let corner = kept.string("corner").flatMap(Slot.init(rawValue:)).flatMap { Panel.corners.contains($0) ? $0 : nil }
            self[p] = Placement(corner: corner ?? p.usual, hidden: kept["hidden"]?.bool == true)
        }
        guard let list = o["controls"]?.array, !Self.isStock(list) else { return }
        for item in list { if let c = item["id"]?.string.flatMap(Control.init(rawValue:)), let s = item["variant"]?.string.flatMap(Size.init(rawValue:)) { setSize(c, s) } }
        var found: [Slot: [(order: Double, control: Control)]] = [:]
        var seen = Set<Control>()
        for item in list {
            guard let c = item["id"]?.string.flatMap(Control.init(rawValue:)), seen.insert(c).inserted else { continue }
            guard item["hidden"]?.bool != true || !c.canHide, let slot = item["slot"]?.string.flatMap(Slot.init(rawValue:)) else { continue }
            found[slot, default: []].append((item["order"]?.double ?? 0, c))
        }
        // A control newer than the saved layout keeps its usual place.
        let usual = Self.standard(style)
        slots = found.mapValues { $0.sorted { $0.order < $1.order }.map(\.control) }
        for c in Control.allCases where !seen.contains(c) { if let s = usual.slot(of: c) { slots[s, default: []].append(c) } }
    }

    /// The bar as it was before it had a More menu, kept only because the time was tapped once: nobody arranged it.
    private static func isStock(_ list: [JSON]) -> Bool {
        let was = """
            back top-left 0,title-info top-left 10,local-time top-right 90,time-start seek-leading 0,time-end seek-trailing 0,volume bottom-left 0,dvr bottom-left 10,\
            download bottom-left 20,prev-episode bottom-center 0,seek-back bottom-center 10,play-pause bottom-center 20,seek-forward bottom-center 30,\
            next-episode bottom-center 40,pick-another bottom-right 0,home-server-quality bottom-right 5,audio-menu bottom-right 10,subtitle-menu bottom-right 20,\
            chapter-menu bottom-right 22 hidden,aspect-menu bottom-right 25 hidden,anime4k-menu bottom-right 27,hdr-toggle bottom-right 28 hidden,\
            shader-menu bottom-right 30 hidden,speed-menu bottom-right 30,draw-toggle bottom-right 40,screenshot bottom-right 45 hidden,pip bottom-right 50,\
            cast bottom-right 60,fullscreen bottom-right 70
            """
        let now = list.map { c in "\(c["id"]?.string ?? "") \(c["slot"]?.string ?? "") \(Int(c["order"]?.double ?? -1))" + (c["hidden"]?.bool == true ? " hidden" : "") }
        return Set(now) == Set(was.split(separator: ",").map(String.init)) && !list.contains { ($0["variant"]?.string ?? "auto") != "auto" }
    }

    public var json: JSON { json(over: nil) }

    /// Written over what was kept before, so controls, panels and sizes only the released app knows stay.
    public func json(over old: JSON.Object?) -> JSON {
        let before = old?["controls"]?.array ?? []
        func control(_ c: Control, _ slot: Slot, _ order: Int, hidden: Bool) -> JSON {
            var o = before.first { $0["id"]?.string == c.rawValue }?.object ?? JSON.Object()
            o["id"] = .string(c.rawValue); o["slot"] = .string(slot.rawValue); o["order"] = JSON(order); o["hidden"] = hidden ? .bool(true) : nil
            if Self.sized.contains(c) { o["variant"] = sizes[c].map { .string($0.rawValue) } }
            return .object(o)
        }
        var list = Slot.allCases.flatMap { slot in self[slot].enumerated().map { control($1, slot, $0 * 10, hidden: false) } }
        list += hidden.map { control($0, Self.standard(style).slot(of: $0) ?? .bottomRight, 90, hidden: true) }
        list += before.filter { $0["id"]?.string.flatMap(Control.init(rawValue:)) == nil }
        var out = old ?? JSON.Object()
        out["controls"] = .array(list)
        var pictures = JSON.Object()
        for (k, v) in old?.object("customIcons") ?? [:] where !Self.drawn(k) && v.string.map(Self.isIcon) == true { pictures[k] = v }
        for (k, v) in icons.sorted(by: { $0.key < $1.key }) { pictures[k] = .string(v) }
        out["customIcons"] = pictures.isEmpty ? nil : .object(pictures)
        var places = old?.object("panels") ?? JSON.Object()
        for p in Panel.allCases {
            let now = self[p]
            if places[p.rawValue] == nil, now == Placement(corner: p.usual) { continue }
            var o = places.object(p.rawValue) ?? JSON.Object()
            o["corner"] = .string(now.corner.rawValue); o["hidden"] = now.hidden ? .bool(true) : nil
            places[p.rawValue] = .object(o)
        }
        out["panels"] = places.isEmpty ? nil : .object(places)
        var options = old?.object("options") ?? JSON.Object()
        options["volumeStyle"] = .string(volumeStyle.rawValue); options["timeFormat"] = .string(timeFormat.rawValue)
        out["options"] = .object(options)
        return .object(out)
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
