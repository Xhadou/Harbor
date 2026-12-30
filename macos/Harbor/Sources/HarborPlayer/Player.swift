import AppKit
import HarborKit

/// One playback: mpv, its picture and its state. Commands go to mpv and return at once; the
/// outcome shows up in `state` when mpv reports it.
@MainActor
public final class Player {
    public let state: PlayerState
    /// The picture, for `PlayerVideoView`; nil when playing without video.
    public internal(set) var videoLayer: MPVLayer?
    let renderer: VideoRenderer?
    /// The view that shows the layer, and the place it has in the player's own screen.
    var videoView: VideoHostView?
    weak var home: NSView?
    let core: MPVCore
    var smoothing: Smoothing?

    public init(_ configuration: PlayerConfiguration = PlayerConfiguration(), meter: Meter = .shared) {
        let state = PlayerState()
        self.state = state
        core = MPVCore(configuration, meter: meter) { [weak state] events in
            // mpv's state reaches the UI in batches, in the order mpv sent it.
            DispatchQueue.main.async {
                MainActor.assumeIsolated { state?.apply(events) }
            }
        }
        if configuration.video == .render, let renderer = VideoRenderer() {
            self.renderer = renderer
            videoLayer = MPVLayer(renderer: renderer)
            core.attach(renderer)
        } else {
            renderer = nil
            videoLayer = nil
        }
        state.began = { [weak core] hook, t in
            core?.begin(hook, audio: t?.audio.map(String.init) ?? "auto", text: t?.text.map(String.init) ?? "no")
        }
    }

    deinit {
        core.shutdown(nil)
    }

    // MARK: Playback

    /// Replaces whatever is playing. `start` is in seconds from the beginning.
    /// `share`: where only the part of the whole is known, 0...1; it goes before `start`.
    public func load(_ url: String, start: Double? = nil, share: Double? = nil, paused: Bool = false) {
        var options: [String] = []
        if let share { options.append("start=\(Self.number(share * 100))%") } else if let start, start > 0 { options.append("start=\(Self.number(start))") }
        if paused { options.append("pause=yes") }
        var args = ["loadfile", url, "replace"]
        if !options.isEmpty { args += ["-1", options.joined(separator: ",")] }
        core.command(args)
        if !paused { core.set("pause", "no") }
    }

    /// What the files opened from here on cost is counted as this (HarborKit's `Meter`); nil, as at first, counts nothing.
    public func count(as label: Meter.Label?) { core.count(as: label) }

    public func play() { core.set("pause", "no") }
    public func pause() { core.set("pause", "yes") }
    public func togglePause() { core.command(["cycle", "pause"]) }
    public func stop() { core.command(["stop"]) }

    /// Seconds from the start; lands on the exact frame, not the nearest keyframe.
    public func seek(to seconds: Double) { core.command(["seek", Self.number(seconds), "absolute+exact"]) }
    public func seek(by seconds: Double) { core.command(["seek", Self.number(seconds), "relative+exact"]) }

    public func setSpeed(_ speed: Double) { core.set("speed", Self.number(speed)) }
    public func setVolume(_ volume: Double) { core.set("volume", Self.number(volume)) }
    public func setMuted(_ muted: Bool) { core.set("mute", muted ? "yes" : "no") }

    /// Picks a track of its kind; nil turns that kind off.
    public func select(_ kind: Track.Kind, number: Int?) {
        let property = switch kind {
        case .audio: "aid"
        case .sub: "sid"
        case .video: "vid"
        }
        core.set(property, number.map(String.init) ?? "no")
    }

    /// Adds a subtitle file or URL to the track list, picked at once when `select` is set.
    public func addSubtitle(_ url: String, select: Bool = true, title: String? = nil, lang: String? = nil) {
        var args = ["sub-add", url, select ? "select" : "auto"]
        if title != nil || lang != nil { args.append(title ?? "") }
        if let lang { args.append(lang) }
        core.command(args)
    }

    /// Where sound goes, by mpv's name; "auto" is the system's output, and so is one that is gone.
    public func setAudioDevice(_ name: String) { core.setAudioDevice(name) }

    /// For anything not covered above (filters, shaders, delays).
    public func set(_ property: String, _ value: String) { core.set(property, value) }
    public func command(_ args: [String]) { core.command(args) }

    /// The same, with mpv's answer: nil when it did it, else why not.
    public func run(_ args: [String]) async -> String? { await core.run(args) }
    public func write(_ property: String, _ value: String) async -> String? { await core.write(property, value) }
    public func listen(_ level: String) { core.listen(level) }
    public func keep(_ log: PlayerLog) { core.keep(log) }

    /// A property as mpv formats it, for diagnostics; the UI reads `state`.
    public func property(_ name: String) async -> String? { await core.string(name) }

    // MARK: Ending

    /// Frees the picture and mpv off the main thread. Safe to call more than once.
    public func shutdown() async {
        smooth(false)
        await core.shutdown()
        state.markClosed()
    }

    private static func number(_ value: Double) -> String { String(format: "%.3f", value) }
}
