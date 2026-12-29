import AppKit
import QuartzCore

/// Motion smoothing (motion-interp.ts): mpv blends neighbouring frames into the ones a faster
/// display has room for. For that it must know when the display really refreshes: while this is on,
/// the display's clock tells it instead of the drawing. It rests while no screen shows the
/// picture, where no clock would run and mpv would wait for each frame in vain.
@MainActor
final class Smoothing {
    /// What mpv is told, and what takes it back.
    static let on = [("video-sync", "display-resample"), ("interpolation", "yes"), ("tscale", "oversample")]
    static let off = [("interpolation", "no"), ("video-sync", "audio")]

    private weak var player: Player?
    private let renderer: VideoRenderer
    /// Options the viewer typed; they stay as they are.
    private let own: Set<String>
    private var beat: Beat?
    private var watches: [NSObjectProtocol] = []

    init?(_ player: Player, except own: Set<String>) {
        guard let renderer = player.renderer else { return nil }
        self.player = player
        self.renderer = renderer
        self.own = own
        for name in [NSWindow.didChangeOcclusionStateNotification, NSWindow.didChangeScreenNotification, NSApplication.didChangeScreenParametersNotification] {
            watches.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.look() }
            })
        }
        look()
    }

    isolated deinit { watches.forEach(NotificationCenter.default.removeObserver); beat?.stop() }

    var runs: Bool { beat != nil }

    /// Follows the picture to the screen it is on.
    func look() {
        let window = player?.videoView?.window
        let screen = window?.occlusionState.contains(.visible) == true ? window?.screen : nil
        let rate = screen?.refresh
        guard screen?.displayID != beat?.display || rate != beat?.rate else { return }
        beat?.stop()
        beat = nil
        guard let screen, let rate, let id = screen.displayID else { return end() }
        beat = Beat(screen, id, rate, renderer)
        renderer.clocked(true)
        player?.set("display-fps-override", String(format: "%.3f", rate))
        tell(Self.on)
    }

    /// What a film is opened with may have said otherwise.
    func again() { if runs { tell(Self.on) } else { look() } }

    /// As it was before.
    func end() {
        beat?.stop()
        beat = nil
        renderer.clocked(false)
        tell(Self.off)
    }

    private func tell(_ options: [(String, String)]) { for (k, v) in options where !own.contains(k) { player?.set(k, v) } }
}

/// One display's refreshes, told to mpv from a thread of their own: the main one may be busy.
private final class Beat: NSObject, @unchecked Sendable {
    let display: CGDirectDisplayID
    let rate: Double
    private let renderer: VideoRenderer
    private var link: CADisplayLink?

    @MainActor init(_ screen: NSScreen, _ display: CGDirectDisplayID, _ rate: Double, _ renderer: VideoRenderer) {
        self.display = display
        self.rate = rate
        self.renderer = renderer
        super.init()
        let link = screen.displayLink(target: self, selector: #selector(refreshed))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: Float(rate), maximum: Float(rate), preferred: Float(rate))
        self.link = link
        nonisolated(unsafe) let mine = link
        let thread = Thread {
            mine.add(to: .current, forMode: .common)
            while RunLoop.current.run(mode: .default, before: .distantFuture), !Thread.current.isCancelled {}
        }
        thread.name = "harbor.mpv.display"
        thread.qualityOfService = .userInteractive
        thread.start()
        self.thread = thread
    }

    private var thread: Thread?

    @objc private func refreshed() { renderer.swapped() }

    /// The link holds this; without it the run loop has nothing left to wait for, and the thread ends.
    func stop() {
        thread?.cancel()
        link?.invalidate()
        link = nil
    }
}

private extension NSScreen {
    var displayID: CGDirectDisplayID? { deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID }

    /// Refreshes a second, 59.94 where it is that; built-in displays only know the whole number.
    var refresh: Double {
        let mode = displayID.flatMap(CGDisplayCopyDisplayMode)?.refreshRate ?? 0
        return mode > 0 ? mode : Double(max(maximumFramesPerSecond, 1))
    }
}

extension Player {
    /// Whether movement is smoothed. `own` are mpv options the viewer set, which this leaves alone.
    public func smooth(_ on: Bool, except own: Set<String> = []) {
        if on { if let smoothing { smoothing.again() } else { smoothing = Smoothing(self, except: own) } }
        if !on { smoothing?.end(); smoothing = nil }
    }

    /// It is on, and the picture is on a screen.
    public var smooths: Bool { smoothing?.runs ?? false }
}
