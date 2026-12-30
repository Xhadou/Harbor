import CMpv
import Foundation
import HarborKit
import os

/// What mpv reports, copied off its thread.
public enum MPVEvent: Sendable, Equatable {
    public enum EndReason: String, Sendable {
        case eof, stop, quit, error, redirect, other
    }

    case property(String, MPVValue)
    case startFile(entry: Int64)
    case fileLoaded
    case playbackRestart
    case seek
    /// The file is read and no track picked yet; mpv waits for `begin`.
    case preloaded(hook: UInt64, tracks: MPVValue)
    case endFile(entry: Int64, reason: EndReason, error: String?)
    case log(level: String, prefix: String, text: String)
    case shutdown
}

/// One mpv instance. Every libmpv call except the render API happens on `queue`, so nothing here
/// blocks the caller: commands are queued in order and events come back through `sink` in batches.
public final class MPVCore: @unchecked Sendable {
    /// Properties the player follows. Everything is read as a node so each arrives typed.
    public static let observed = [
        "time-pos", "duration", "pause", "eof-reached", "paused-for-cache", "demuxer-cache-duration",
        "seeking", "idle-active", "speed", "volume", "mute", "track-list", "chapter-list",
        "dwidth", "dheight", "path", "hwdec-current", "width", "height", "video-params/primaries", "video-params/gamma", "sub-delay", "audio-delay",
        "ab-loop-a", "ab-loop-b", "sub-text", "secondary-sub-text",
    ]

    private static let log = Logger(subsystem: "Harbor", category: "mpv")

    let queue = DispatchQueue(label: "harbor.mpv.core", qos: .userInitiated)
    // Touched only on `queue`.
    private var handle: OpaquePointer?
    private var renderer: VideoRenderer?
    private var wakeup: Unmanaged<WakeupBox>?
    private var held: UInt64?
    /// The most the app itself wants to hear; the rest is for the log alone.
    private var wanted = "warn"
    private var kept: PlayerLog?
    /// What the next files are counted as, and the one that is open, if it counts.
    private var label: Meter.Label?
    private var counting: (label: Meter.Label, bytes: Bool, read: ReadCount, at: Double)?
    private var looks: (any DispatchSourceTimer)?
    private let meter: Meter
    private let sink: @Sendable ([MPVEvent]) -> Void
    private let drainPending = OSAllocatedUnfairLock(initialState: false)
    private let rejected = OSAllocatedUnfairLock(initialState: [String]())

    /// Sets mpv up on its queue. `sink` is called on that queue with every batch of events.
    public init(_ configuration: PlayerConfiguration, meter: Meter = .shared, sink: @escaping @Sendable ([MPVEvent]) -> Void) {
        self.sink = sink; self.meter = meter
        let options = configuration.options, asks = configuration.asksForTracks
        queue.async { self.start(options, asks: asks) }
    }

    deinit {
        // Normally `shutdown` already ran. If not, finish it off the caller's thread: destroying
        // mpv waits for its threads to stop.
        guard handle != nil || renderer != nil else { return }
        let left = Leftovers(handle: handle, renderer: renderer, wakeup: wakeup)
        DispatchQueue.global(qos: .utility).async {
            MPVCore.destroy(handle: left.handle, renderer: left.renderer, wakeup: left.wakeup)
        }
    }

    /// Options mpv refused at start; empty when every one was taken.
    public var rejectedOptions: [String] { rejected.withLock { $0 } }

    private func start(_ options: [(String, String)], asks: Bool) {
        guard let h = mpv_create() else {
            Self.log.error("mpv_create failed")
            sink([.endFile(entry: 0, reason: .error, error: "mpv could not start")])
            return
        }
        for (key, value) in options where mpv_set_option_string(h, key, value) < 0 {
            rejected.withLock { $0.append(key) }
            Self.log.warning("mpv rejected option \(key, privacy: .public)")
        }
        let status = mpv_initialize(h)
        guard status >= 0 else {
            Self.log.error("mpv_initialize failed: \(String(cString: mpv_error_string(status)), privacy: .public)")
            mpv_terminate_destroy(h)
            sink([.endFile(entry: 0, reason: .error, error: String(cString: mpv_error_string(status)))])
            return
        }
        handle = h
        mpv_request_log_messages(h, wanted)
        for (i, name) in Self.observed.enumerated() {
            mpv_observe_property(h, UInt64(i + 1), name, MPV_FORMAT_NODE)
        }
        if asks { mpv_hook_add(h, 0, "on_preloaded", 0) }
        let box = Unmanaged.passRetained(WakeupBox(self))
        wakeup = box
        mpv_set_wakeup_callback(h, { ctx in
            // mpv's thread: no libmpv calls and no waiting here, only a hop to the queue.
            Unmanaged<WakeupBox>.fromOpaque(ctx!).takeUnretainedValue().core?.scheduleDrain()
        }, box.toOpaque())
        scheduleDrain()
    }

    // MARK: Events

    fileprivate func scheduleDrain() {
        let already = drainPending.withLock { pending in
            defer { pending = true }
            return pending
        }
        if !already { queue.async { self.drain() } }
    }

    private func drain() {
        drainPending.withLock { $0 = false }
        guard let h = handle else { return }
        var batch: [MPVEvent] = []
        while let raw = mpv_wait_event(h, 0)?.pointee, raw.event_id != MPV_EVENT_NONE {
            if raw.event_id == MPV_EVENT_HOOK, let hook = raw.data?.assumingMemoryBound(to: mpv_event_hook.self).pointee.id {
                held = hook
                batch.append(.preloaded(hook: hook, tracks: node("track-list")))
                // Never a film that doesn't start because the choice is late.
                queue.asyncAfter(deadline: .now() + 2) { self.letGo(hook) }
            } else if let event = Self.translate(raw) {
                switch event {
                case .startFile: startCounting()
                case .endFile, .shutdown: stopCounting()
                default: break
                }
                if let kept, case .log(let level, let from, let text) = event {
                    kept.add(level: level, from: from, text)
                    if !PlayerLog.says(level, at: wanted) { continue }
                }
                batch.append(event)
            }
        }
        if !batch.isEmpty { sink(batch) }
    }

    private func node(_ name: String) -> MPVValue {
        var node = mpv_node()
        guard let h = handle, mpv_get_property(h, name, MPV_FORMAT_NODE, &node) >= 0 else { return .none }
        defer { mpv_free_node_contents(&node) }
        return MPVValue(node)
    }

    private func letGo(_ hook: UInt64) {
        guard let h = handle, held == hook else { return }
        held = nil
        mpv_hook_continue(h, hook)
    }

    /// Goes on with a file that waits since `preloaded`, in these tracks ("auto", "no" or a number).
    func begin(_ hook: UInt64, audio: String, text: String) {
        queue.async {
            guard let h = self.handle, self.held == hook else { return }
            mpv_set_property_string(h, "aid", audio)
            mpv_set_property_string(h, "sid", text)
            self.letGo(hook)
        }
    }

    /// The device sound goes to, or the system's when it is no longer there. Written only when it is another:
    /// writing it opens the output anew.
    func setAudioDevice(_ name: String) {
        queue.async {
            guard let h = self.handle else { return }
            var name = name
            if name != "auto", let there = self.node("audio-device-list").array, !there.isEmpty, !there.contains(where: { $0["name"].string == name }) {
                Self.log.notice("the chosen audio device is gone; using the system's")
                name = "auto"
            }
            if self.node("audio-device").string != name { mpv_set_property_string(h, "audio-device", name) }
        }
    }

    private static func translate(_ e: mpv_event) -> MPVEvent? {
        switch e.event_id {
        case MPV_EVENT_PROPERTY_CHANGE:
            guard let p = e.data?.assumingMemoryBound(to: mpv_event_property.self).pointee else { return nil }
            let name = String(cString: p.name)
            guard p.format == MPV_FORMAT_NODE, let data = p.data else { return .property(name, .none) }
            return .property(name, MPVValue(data.assumingMemoryBound(to: mpv_node.self).pointee))
        case MPV_EVENT_START_FILE:
            let id = e.data?.assumingMemoryBound(to: mpv_event_start_file.self).pointee.playlist_entry_id ?? 0
            return .startFile(entry: id)
        case MPV_EVENT_FILE_LOADED: return .fileLoaded
        case MPV_EVENT_PLAYBACK_RESTART: return .playbackRestart
        case MPV_EVENT_SEEK: return .seek
        case MPV_EVENT_END_FILE:
            guard let end = e.data?.assumingMemoryBound(to: mpv_event_end_file.self).pointee else { return nil }
            let reason: MPVEvent.EndReason = switch end.reason {
            case MPV_END_FILE_REASON_EOF: .eof
            case MPV_END_FILE_REASON_STOP: .stop
            case MPV_END_FILE_REASON_QUIT: .quit
            case MPV_END_FILE_REASON_ERROR: .error
            case MPV_END_FILE_REASON_REDIRECT: .redirect
            default: .other
            }
            let error = end.error < 0 ? String(cString: mpv_error_string(end.error)) : nil
            return .endFile(entry: end.playlist_entry_id, reason: reason, error: error)
        case MPV_EVENT_LOG_MESSAGE:
            guard let m = e.data?.assumingMemoryBound(to: mpv_event_log_message.self).pointee else { return nil }
            let text = String(cString: m.text).trimmingCharacters(in: .newlines)
            return .log(level: String(cString: m.level), prefix: String(cString: m.prefix), text: text)
        case MPV_EVENT_SHUTDOWN: return .shutdown
        default: return nil
        }
    }

    // MARK: Counting

    /// What files opened from here on are counted as; nil counts nothing.
    public func count(as label: Meter.Label?) { queue.async { self.label = label } }

    private func startCounting() {
        stopCounting()
        guard let h = handle, let label else { return }
        // A path without a scheme is a file on this device.
        let outside = label.source == .proxy || (label.source == .address && node("path").string.map { meter.takes(URL(string: $0)) } ?? false)
        guard outside || label.source == .engine else { return }
        counting = (label, outside, ReadCount(), Self.clock(h))
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now() + 0.05)
        t.setEventHandler { [weak self, weak t] in
            guard let self else { return }
            look()
            // Closer at first: what opening the film took is known by when mpv first says so.
            let near = counting.map { $0.bytes && !$0.read.began } ?? false
            t?.schedule(deadline: .now() + (near ? 0.05 : 0.25), leeway: .milliseconds(near ? 10 : 40))
        }
        looks = t
        t.resume()
    }

    private func look() {
        guard let h = handle, var c = counting else { return }
        let at = Self.clock(h), plays = !(node("core-idle").bool ?? true)
        var read: Int64 = 0
        if c.bytes {
            let s = node("demuxer-cache-state")
            read = c.read.next(.init(time: at, rate: Int64(s["raw-input-rate"].double ?? 0), end: s["cache-end"].double, idle: s["idle"].bool ?? false))
        }
        // Longer than that, the app itself stood still.
        let seconds = plays ? min(at - c.at, 1) * (node("speed").double ?? 1) : 0
        c.at = at
        counting = c
        meter.add(c.label.kind, received: read, seconds: c.label.use == nil ? 0 : seconds, for: c.label.use)
    }

    private func stopCounting() {
        guard let h = handle, var c = counting else { return }
        looks?.cancel(); looks = nil
        counting = nil
        if c.bytes { meter.add(c.label.kind, received: c.read.finish(at: Self.clock(h)), for: c.label.use) }
    }

    /// mpv's own clock, by which it takes speeds.
    private static func clock(_ h: OpaquePointer) -> Double { Double(mpv_get_time_ns(h)) / 1e9 }

    // MARK: Commands

    /// Runs an mpv command (`loadfile`, `seek`, `sub-add`…) after everything queued before it.
    public func command(_ args: [String]) {
        queue.async {
            guard let h = self.handle else { return }
            let status = Self.withCStrings(args) { mpv_command(h, $0) }
            if status < 0 {
                Self.log.warning("mpv \(args.first ?? "", privacy: .public) failed: \(String(cString: mpv_error_string(status)), privacy: .public)")
            }
        }
    }

    public func set(_ name: String, _ value: String) {
        queue.async {
            guard let h = self.handle else { return }
            let status = mpv_set_property_string(h, name, value)
            if status < 0 {
                Self.log.warning("mpv set \(name, privacy: .public) failed: \(String(cString: mpv_error_string(status)), privacy: .public)")
            }
        }
    }

    /// `command` that says what came of it: nil, or mpv's reason.
    public func run(_ args: [String]) async -> String? {
        await withCheckedContinuation { done in
            queue.async {
                guard let h = self.handle else { return done.resume(returning: "closed") }
                let status = Self.withCStrings(args) { mpv_command(h, $0) }
                done.resume(returning: status < 0 ? String(cString: mpv_error_string(status)) : nil)
            }
        }
    }

    /// `set` that says what came of it: nil, or mpv's reason.
    public func write(_ name: String, _ value: String) async -> String? {
        await withCheckedContinuation { done in
            queue.async {
                guard let h = self.handle else { return done.resume(returning: "closed") }
                let status = mpv_set_property_string(h, name, value)
                done.resume(returning: status < 0 ? String(cString: mpv_error_string(status)) : nil)
            }
        }
    }

    /// Everything mpv says from here on goes to `log` too, for somebody who reports a problem.
    func keep(_ log: PlayerLog) {
        queue.async {
            self.kept = log
            if let h = self.handle { mpv_request_log_messages(h, "v") }
        }
    }

    /// How much mpv says: "warn" as a rule, "v" while the console is open.
    public func listen(_ level: String) {
        queue.async {
            self.wanted = level
            if let h = self.handle, self.kept == nil { mpv_request_log_messages(h, level) }
        }
    }

    /// mpv's own name for itself ("mpv v0.41.0"). Waits for an instance made only to be asked.
    public static let version: String? = {
        guard let h = mpv_create() else { return nil }
        defer { mpv_terminate_destroy(h) }
        for (k, v) in [("config", "no"), ("terminal", "no"), ("vo", "null"), ("ao", "null"), ("idle", "yes")] { mpv_set_option_string(h, k, v) }
        guard mpv_initialize(h) >= 0, let c = mpv_get_property_string(h, "mpv-version") else { return nil }
        defer { mpv_free(c) }
        return String(cString: c)
    }()

    /// Reads a property as mpv formats it, for diagnostics. Mpv's own state reaches the UI by
    /// observation, not by asking.
    public func string(_ name: String) async -> String? {
        await withCheckedContinuation { done in
            queue.async {
                guard let h = self.handle, let c = mpv_get_property_string(h, name) else { return done.resume(returning: nil) }
                defer { mpv_free(c) }
                done.resume(returning: String(cString: c))
            }
        }
    }

    static func withCStrings<R>(_ args: [String], _ body: (UnsafeMutablePointer<UnsafePointer<CChar>?>) -> R) -> R {
        let owned = args.map { strdup($0) }
        defer { owned.forEach { free($0) } }
        var pointers: [UnsafePointer<CChar>?] = owned.map { UnsafePointer($0) } + [nil]
        return pointers.withUnsafeMutableBufferPointer { body($0.baseAddress!) }
    }

    // MARK: Video

    /// Creates the render context on the core's queue, after mpv started and before anything queued
    /// later (a `loadfile` right after this finds video ready).
    func attach(_ renderer: VideoRenderer) {
        queue.async {
            guard let h = self.handle, self.renderer == nil else { return }
            if renderer.create(for: h) { self.renderer = renderer }
        }
    }

    // MARK: Shutdown

    /// Frees the render context, then mpv. Safe to call more than once; `done` runs on the queue.
    public func shutdown(_ done: (@Sendable () -> Void)? = nil) {
        queue.async {
            self.stopCounting()
            let handle = self.handle, renderer = self.renderer, wakeup = self.wakeup
            self.handle = nil
            self.renderer = nil
            self.wakeup = nil
            MPVCore.destroy(handle: handle, renderer: renderer, wakeup: wakeup)
            done?()
        }
    }

    public func shutdown() async {
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in shutdown { done.resume() } }
    }

    /// The render context goes first: mpv must not be destroyed while one is alive.
    private static func destroy(handle: OpaquePointer?, renderer: VideoRenderer?, wakeup: Unmanaged<WakeupBox>?) {
        renderer?.free()
        if let handle {
            mpv_set_wakeup_callback(handle, nil, nil)
            mpv_terminate_destroy(handle)
        }
        wakeup?.release()
    }
}

/// A core's handles on their way to being destroyed elsewhere; nothing else holds them by then.
private struct Leftovers: @unchecked Sendable {
    let handle: OpaquePointer?
    let renderer: VideoRenderer?
    let wakeup: Unmanaged<WakeupBox>?
}

/// What the wakeup callback points at; outlives the core until mpv is gone.
private final class WakeupBox: @unchecked Sendable {
    weak var core: MPVCore?
    init(_ core: MPVCore) { self.core = core }
}
