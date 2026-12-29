import Foundation
import HarborKit
import Observation

/// An audio, subtitle or video track as mpv lists it. `number` is mpv's id, unique within a kind.
public struct Track: Hashable, Sendable, Identifiable {
    public enum Kind: String, Sendable { case video, audio, sub }

    public var kind: Kind
    public var number: Int
    public var title: String?
    public var lang: String?
    public var codec: String?
    /// Showing (or heard) as the main track of its kind.
    public var selected: Bool
    /// Shown as the second subtitle, over the first.
    public var second: Bool
    public var isDefault: Bool
    public var forced: Bool
    public var external: Bool
    public var externalFilename: String?
    public var hearingImpaired: Bool
    public var albumArt: Bool
    public var width: Int?
    public var height: Int?
    public var fps: Double?
    public var channels: Int?
    public var sampleRate: Int?

    public var id: String { "\(kind.rawValue)-\(number)" }

    init?(_ v: MPVValue) {
        guard let kind = v["type"].string.flatMap(Kind.init(rawValue:)), let number = v["id"].int else { return nil }
        self.kind = kind
        self.number = number
        title = v["title"].string
        lang = v["lang"].string
        codec = v["codec"].string
        let on = v["selected"].bool ?? false
        second = on && v["main-selection"].int == 1
        selected = on && !second
        isDefault = v["default"].bool ?? false
        forced = v["forced"].bool ?? false
        external = v["external"].bool ?? false
        externalFilename = v["external-filename"].string
        hearingImpaired = v["hearing-impaired"].bool ?? false
        albumArt = v["albumart"].bool ?? false
        width = v["demux-w"].int
        height = v["demux-h"].int
        fps = v["demux-fps"].double
        channels = v["demux-channel-count"].int
        sampleRate = v["demux-samplerate"].int
    }
}

/// The tracks a file starts with, by mpv's numbers; nil: the file's own sound, and no subtitles.
public struct StartTracks: Hashable, Sendable {
    public var audio: Int?
    public var text: Int?
    public init(audio: Int? = nil, text: Int? = nil) { self.audio = audio; self.text = text }
}

public struct PlayerError: Hashable, Sendable {
    public var message: String
    /// What the server answered, when it refused: 403, 404…
    public var httpStatus: Int?

    public init(message: String, httpStatus: Int? = nil) { self.message = message; self.httpStatus = httpStatus }
}

/// What the player is doing, as mpv last said. Changed only by mpv's events, on the main actor;
/// commands never write here, so the picture and these values cannot disagree.
@MainActor
@Observable
public final class PlayerState {
    /// Seconds into the file.
    public private(set) var position: Double = 0
    /// Nil until the file says how long it is (and for some live streams, ever).
    public private(set) var duration: Double?
    public private(set) var paused = false
    /// Between asking for a file and its first frame.
    public private(set) var loading = false
    /// Stalled waiting for the network.
    public private(set) var buffering = false
    public private(set) var seeking = false
    /// Seconds read ahead of the position.
    public private(set) var bufferedAhead: Double = 0
    public private(set) var speed: Double = 1
    /// mpv's scale: 100 is unchanged, up to `volume-max`.
    public private(set) var volume: Double = 100
    public private(set) var muted = false
    public private(set) var tracks: [Track] = []
    public private(set) var chapters: [Chapter] = []
    /// The file played to its end.
    public private(set) var ended = false
    public private(set) var error: PlayerError?
    public private(set) var idle = true
    /// How many files mpv has opened, so a caller can tell the one it asked for from the one before.
    public private(set) var files = 0
    /// The file now open has shown its first frame.
    public private(set) var started = false
    public private(set) var path: String?
    /// The picture's display size (after aspect correction), once video is decoding.
    public private(set) var videoWidth: Int?
    public private(set) var videoHeight: Int?
    /// Its size as filmed, before aspect and scaling.
    public private(set) var sourceWidth: Int?
    public private(set) var sourceHeight: Int?
    /// The transfer curve ("pq", "hlg", "bt.1886"), which says whether the film is HDR.
    public private(set) var gamma: String?
    public private(set) var primaries: String?
    public private(set) var hwdec: String?
    /// Seconds the subtitles and the sound are moved by.
    public private(set) var subtitleDelay: Double = 0
    public private(set) var audioDelay: Double = 0
    /// What the second subtitle says now, and how many lines the first has on screen.
    public private(set) var secondText = ""
    public private(set) var subtitleLines = 0
    /// What is said now, for whoever has to know how much room it takes.
    public private(set) var subtitleText = ""
    /// The marks of an A-B loop.
    public private(set) var loopStart: Double?
    public private(set) var loopEnd: Double?
    /// Set once mpv is gone; nothing will change after it.
    public private(set) var closed = false

    public var isHDR: Bool { gamma == "pq" || gamma == "hlg" }

    /// mpv couldn't build one of the shaders it was given. Only its log says so: the names of what it
    /// drew with (vo-passes) aren't told through the render interface.
    public var shadersFailed = false
    /// mpv's own messages, for the playback console. Off the observed state: nothing redraws for them.
    @ObservationIgnored public var heard: ((_ level: String, _ from: String, _ text: String) -> Void)?

    /// The film's curve or colours became known: what it is shown on may have to change.
    @ObservationIgnored public var colorsChanged: (() -> Void)?

    /// The tracks a file starts with, asked before its first sound and picture. Nil: as the file has it.
    @ObservationIgnored public var startsWith: ((_ tracks: [Track]) -> StartTracks?)?
    @ObservationIgnored var began: ((_ hook: UInt64, _ tracks: StartTracks?) -> Void)?

    private var entry: Int64?
    private var refused: Int?

    public init() {}

    public var audioTracks: [Track] { tracks.filter { $0.kind == .audio } }
    public var subtitleTracks: [Track] { tracks.filter { $0.kind == .sub } }
    public var videoTracks: [Track] { tracks.filter { $0.kind == .video && !$0.albumArt } }
    public var waiting: Bool { loading || buffering || seeking }

    /// For the watching rules, which count in milliseconds.
    public var positionMs: Int { Int((position * 1000).rounded()) }
    public var durationMs: Int? { duration.map { Int(($0 * 1000).rounded()) } }

    /// Nothing plays: what the bars show stands still, whatever mpv says.
    private var posing = false

    public func pose(position: Double, duration: Double, chapters: [Chapter]) {
        posing = true
        self.position = position; self.duration = duration; self.chapters = chapters
        volume = 70; paused = false; muted = false
    }

    func apply(_ events: [MPVEvent]) {
        if posing { return }
        let before = (gamma, primaries)
        for event in events { apply(event) }
        if before != (gamma, primaries) { colorsChanged?() }
    }

    private func apply(_ event: MPVEvent) {
        switch event {
        case .property(let name, let value): apply(name, value)
        case .startFile(let id):
            entry = id
            position = 0
            duration = nil
            tracks = []
            chapters = []
            ended = false
            error = nil
            refused = nil
            files += 1
            started = false
            loading = true
        case .fileLoaded: break
        case .playbackRestart:
            loading = false
            started = true
        case .seek: break
        case .preloaded(let hook, let list): began?(hook, startsWith?((list.array ?? []).compactMap(Track.init)))
        case .endFile(let id, let reason, let message):
            // A stop or a replacement is ours; only the file now playing can end or fail.
            guard id == entry || id == 0 else { return }
            loading = false
            switch reason {
            case .eof: ended = true
            case .error: error = PlayerError(message: message ?? "playback failed", httpStatus: refused)
            default: break
            }
        case .log(let level, let from, let text):
            heard?(level, from, text)
            if level == "error", from == "libmpv_render", text.contains("shader"), !shadersFailed { shadersFailed = true }
            if let m = text.firstMatch(of: /HTTP error (\d{3})/) { refused = Int(m.1) }
        case .shutdown: closed = true
        }
    }

    private func apply(_ name: String, _ value: MPVValue) {
        switch name {
        // Kept through gaps (between files, at the end) so the last position stays readable.
        case "time-pos": if let v = value.double { position = v }
        case "duration": if let v = value.double { duration = v }
        case "pause": paused = value.bool ?? paused
        case "eof-reached": if value.bool == true { ended = true }
        case "paused-for-cache": buffering = value.bool ?? false
        case "demuxer-cache-duration": bufferedAhead = value.double ?? 0
        case "seeking": seeking = value.bool ?? false
        case "idle-active": idle = value.bool ?? false
        case "speed": if let v = value.double { speed = v }
        case "volume": if let v = value.double { volume = v }
        case "mute": muted = value.bool ?? muted
        case "track-list": tracks = (value.array ?? []).compactMap(Track.init)
        case "chapter-list": chapters = Self.chapters(value)
        case "dwidth": videoWidth = value.int
        case "dheight": videoHeight = value.int
        case "path": path = value.string
        case "width": sourceWidth = value.int
        case "height": sourceHeight = value.int
        case "video-params/gamma": gamma = value.string
        case "video-params/primaries": primaries = value.string
        case "hwdec-current": hwdec = value.string
        case "sub-delay": subtitleDelay = value.double ?? 0
        case "audio-delay": audioDelay = value.double ?? 0
        case "secondary-sub-text": secondText = (value.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        case "sub-text":
            let text = (value.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines), lines = text.split(separator: "\n").count
            if text != subtitleText { subtitleText = text }
            if lines != subtitleLines { subtitleLines = lines }
        case "ab-loop-a": loopStart = value.double
        case "ab-loop-b": loopEnd = value.double
        default: break
        }
    }

    /// Same reading as the React player: untitled chapters keep an empty title, bad times are dropped.
    static func chapters(_ value: MPVValue) -> [Chapter] {
        (value.array ?? []).compactMap { c -> Chapter? in
            guard let time = c["time"].double, time.isFinite, time >= 0 else { return nil }
            return Chapter(Int((time * 1000).rounded()), c["title"].string ?? "")
        }
        .sorted { $0.startMs < $1.startMs }
    }

    func markClosed() { closed = true }
}
