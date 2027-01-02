import AVFoundation
import CMpv
import HarborKit
import os
import SwiftUI
import UIKit

/// One playback on a phone: the Mac app's mpv core and state behind the same commands, drawing through Metal,
/// on the screen or in iOS's small window. `FilmAudience` decides which, and when the film rests.
@MainActor
public final class PhonePlayer {
    public let state = PlayerState()
    /// The film is in the small window.
    public private(set) var windowOn = false { didSet { if windowOn != oldValue { windowChanged?(windowOn) } } }
    public var windowPossible: Bool { window?.possible ?? false }

    /// What the page over it does: told as the window opens and closes, before a film goes back to its page, when
    /// its place has to be kept, and when its window was closed with no page behind it.
    public var windowChanged: ((Bool) -> Void)?
    public var comesBack: (() async -> Bool)?
    public var keepsPlace: (() -> Void)?
    public var ends: (() -> Void)?
    /// Play, pause and skip in the window go where the page's own buttons go.
    public var windowPlays: ((Bool) -> Void)?
    public var windowSkips: ((Double) -> Void)?

    let layer = VideoLayer()
    let sample = AVSampleBufferDisplayLayer()
    /// Under the sample layer, over the last picture mpv left on its own.
    let black = CALayer()
    private let core: MPVCore
    private let sound: FilmSound
    private let draws: Bool
    private let pictures: WindowPictures
    private let software: SoftwareFrames
    private var window: FilmWindow?
    private var audience = FilmAudience()
    private var watches: [any NSObjectProtocol] = []
    private var shaping: Task<Void, Never>?
    private var softwareOn = PhonePlayer.simulated, closing = false
    private var decoder = DecoderCare(), readAhead = ReadAhead(), waiting: Task<Void, Never>?, mending: Task<Void, Never>?
    /// The simulator's Metal driver now and then ends the app where libplacebo asks for a buffer to share (subtitles,
    /// screenshots). There mpv draws in software from the first picture, always on the window's layer; never on a phone.
    #if targetEnvironment(simulator)
    nonisolated static let simulated = true
    #else
    nonisolated static let simulated = false
    #endif
    /// What was asked for on the screen, while the window has its own.
    private var panscan = "0", underscan: (margins: String, scale: String) = ("yes", "1")
    private var nudge: Task<Void, Never>?
    private var usual: String?
    private static let log = Logger(subsystem: "app.harbor.phone", category: "player")

    public convenience init(_ configuration: PlayerConfiguration = PlayerConfiguration()) { self.init(configuration, sound: .shared) }

    init(_ configuration: PlayerConfiguration, sound: FilmSound) {
        self.sound = sound
        draws = configuration.video == .render
        // A frame refused by iOS ends that frame, not the GPU for good.
        setenv("MVK_CONFIG_RESUME_LOST_DEVICE", "1", 1)
        layer.contentsScale = UITraitCollection.current.displayScale
        layer.framebufferOnly = true
        layer.backgroundColor = UIColor.black.cgColor
        layer.contentsGravity = .resizeAspect
        sample.videoGravity = .resizeAspect
        sample.wantsExtendedDynamicRangeContent = true
        black.backgroundColor = UIColor.black.cgColor
        black.zPosition = -1
        let refused = OSAllocatedUnfairLock<(@Sendable () -> Void)?>(initialState: nil)
        pictures = WindowPictures(sample.sampleBufferRenderer) { refused.withLock { $0 }?() }
        software = SoftwareFrames(pictures)
        var c = configuration
        if draws {
            layer.pictures = pictures
            // mpv keeps this pointer; the layer lives as long as the core below it.
            let surface = Int(bitPattern: Unmanaged.passUnretained(layer).toOpaque())
            var own = [("wid", String(surface)), ("vo", "gpu-next"), ("gpu-api", "vulkan"), ("gpu-context", "moltenvk"),
                       ("video-rotate", "no"), ("demuxer-max-bytes", "64MiB"), ("demuxer-max-back-bytes", "16MiB")]
            #if targetEnvironment(simulator)
            // Nor has the simulator a video decoder of its own.
            own = own.filter { !["wid", "vo", "gpu-api", "gpu-context"].contains($0.0) } + [("vo", "libmpv"), ("hwdec", "no")]
            #endif
            c.extra = own + c.extra
        }
        if Quiet.on { c.extra.append(("ao", "null")) }
        core = MPVCore(c) { [state] events in
            DispatchQueue.main.async { MainActor.assumeIsolated { state.apply(events) } }
        }
        if draws { core.attach(VideoRenderer(software)) }
        state.began = { [weak core] hook, t in core?.begin(hook, audio: t?.audio.map(String.init) ?? "auto", text: t?.text.map(String.init) ?? "no") }
        guard draws else { return }
        refused.withLock { $0 = { [weak self] in DispatchQueue.main.async { self?.refusedNow() } } }
        window = FilmWindow(sample, place: { [state] in (state.position, state.duration, state.paused) },
                            play: { [weak self] on in if let act = self?.windowPlays { act(on) } else { on ? self?.play() : self?.pause() } },
                            skip: { [weak self] by in
                                if let act = self?.windowSkips { act(by) } else { self?.seek(by: by) }
                                try? await Task.sleep(for: .milliseconds(200))
                            }, changed: { [weak self] in self?.changed($0) })
        watch()
        // The window is as wide as the film, and iOS asks for its length and whether it runs.
        shaping = Task { [weak self, state] in
            for await _ in Observations({ [state.videoWidth, state.videoHeight, state.paused ? 1 : 0, Int(state.duration ?? 0), state.seeking ? 1 : 0] }) {
                guard let self else { return }
                shaped()
                window?.refresh()
            }
        }
    }

    isolated deinit {
        watches.forEach(NotificationCenter.default.removeObserver)
        shaping?.cancel()
        sound.forget(ObjectIdentifier(self))
        core.shutdown(nil)
    }

    // MARK: Playback

    /// What the files opened from here on cost is counted as this (HarborKit's `Meter`); nil, as at first, counts nothing.
    public func count(as label: Meter.Label?) { core.count(as: label) }

    /// Replaces whatever is playing. `start` is in seconds from the beginning.
    /// `share`: where only the part of the whole is known, 0...1; it goes before `start`.
    public func load(_ url: String, start: Double? = nil, share: Double? = nil, paused: Bool = false) {
        dropNext()
        let me = ObjectIdentifier(self)
        if draws { sound.comes(me) }
        guard draws, !sound.isFree(for: me) else { return begin(url, start: start, share: share, paused: paused) }
        nextPaused = paused
        core.set("pause", paused ? "yes" : "no")
        waiting = Task { [weak self, sound] in
            // A film that can't let go doesn't hold the next one for good.
            for _ in 0..<200 where !sound.isFree(for: me) && !Task.isCancelled { try? await Task.sleep(for: .milliseconds(20)) }
            if !Task.isCancelled, let self { begin(url, start: start, share: share, paused: nextPaused ?? paused) }
        }
    }

    /// Whether the film that waits for the one before begins paused: play and pause may still change it.
    private var nextPaused: Bool?
    private func dropNext() { waiting?.cancel(); nextPaused = nil }

    private func begin(_ url: String, start: Double?, share: Double?, paused: Bool) {
        nextPaused = nil
        let paused = audience.loads(paused: paused)
        if readAhead.scarce { fits(scarce: false) }
        var options: [String] = []
        if let share { options.append("start=\(Self.number(share * 100))%") } else if let start, start > 0 { options.append("start=\(Self.number(start))") }
        // Not as the file's own option: mpv would put back what was before once that file goes, and pause the next.
        if paused { core.set("pause", "yes") }
        core.command(["loadfile", url, "replace"] + (options.isEmpty ? [] : ["-1", options.joined(separator: ",")]))
        if !paused { if soundLost { renewSound() }; core.set("pause", "no") }
        // The window's layer has the first picture, so that iOS knows there is a film; then the screen takes over.
        if draws, first, !inWindow { showFirst() }
    }

    private var first = true
    private func showFirst() { pictures.route(toWindow: true) { [weak self] in DispatchQueue.main.async { self?.firstShown() } } }
    private func firstShown() { first = false; if !windowOn, UIApplication.shared.applicationState != .background { toScreen() } }

    public func play() { if nextPaused != nil { nextPaused = false }; obey(audience.hear(.play, playing: !state.paused)) }
    public func pause() { if nextPaused != nil { nextPaused = true }; obey(audience.hear(.pause, playing: !state.paused)) }
    public func togglePause() { state.paused ? play() : pause() }
    public func stop() { dropNext(); core.command(["stop"]) }

    /// Seconds from the start; lands on the exact frame, not the nearest keyframe.
    public func seek(to seconds: Double) { core.command(["seek", Self.number(seconds), "absolute+exact"]) }
    public func seek(by seconds: Double) { core.command(["seek", Self.number(seconds), "relative+exact"]) }

    public func setSpeed(_ speed: Double) { core.set("speed", Self.number(speed)) }
    public func setVolume(_ volume: Double) { core.set("volume", Self.number(volume)) }
    public func setMuted(_ muted: Bool) { core.set("mute", muted ? "yes" : "no") }

    /// Picks a track of its kind; nil turns that kind off.
    public func select(_ kind: Track.Kind, number: Int?) {
        let name = switch kind { case .audio: "aid"; case .sub: "sid"; case .video: "vid" }
        core.set(name, number.map(String.init) ?? "no")
    }

    /// Adds a subtitle file or URL to the track list, picked at once when `select` is set.
    public func addSubtitle(_ url: String, select: Bool = true, title: String? = nil, lang: String? = nil) {
        var args = ["sub-add", url, select ? "select" : "auto"]
        if title != nil || lang != nil { args.append(title ?? "") }
        if let lang { args.append(lang) }
        core.command(args)
    }

    /// A phone's sound goes where the phone sends it.
    public func setAudioDevice(_ name: String) {}

    public func set(_ property: String, _ value: String) {
        switch property {
        case "panscan": panscan = value; if inWindow { return }
        case "sub-use-margins": underscan.margins = value; if inWindow { return }
        case "sub-scale": underscan.scale = value; if inWindow { return }
        case "hwdec": decoder.off = value == "no"
        default: break
        }
        core.set(property, readAhead.fits(property, value))
    }

    private func fits(scarce: Bool) {
        readAhead.scarce = scarce
        for (k, v) in readAhead.asked { core.set(k, readAhead.fits(k, v)) }
    }
    public func command(_ args: [String]) { core.command(args) }
    public func run(_ args: [String]) async -> String? { await core.run(args) }
    public func write(_ property: String, _ value: String) async -> String? { await core.write(property, value) }
    public func listen(_ level: String) { core.listen(level) }
    public func keep(_ log: PlayerLog) { core.keep(log) }
    public func property(_ name: String) async -> String? { await core.string(name) }

    /// Ends mpv, keeping what it draws on until it has let go of it. Safe to call more than once.
    public func shutdown() async {
        goes()
        closing = true
        mending?.cancel()
        window?.end()
        window = nil
        windowOn = false
        watches.forEach(NotificationCenter.default.removeObserver)
        watches = []
        shaping?.cancel()
        await core.shutdown()
        withExtendedLifetime((layer, sample)) {}
        state.markClosed()
        // Music that was on before the film goes on.
        if draws { await sound.gone(ObjectIdentifier(self)) }
    }

    private static func number(_ v: Double) -> String { String(format: "%.3f", v) }

    /// The page is closing: `shutdown` follows once it has faded, and the next film waits for that.
    public func goes() { dropNext(); if draws { sound.goes(ObjectIdentifier(self)) } }

    // MARK: Away and back

    /// Into the small window with the app still in front; false where there is none to go to.
    @discardableResult public func openWindow() -> Bool {
        guard windowPossible, !windowOn else { return false }
        hear(.windowAsked)
        return true
    }

    public func closeWindow() { obey([.closeWindow]) }

    /// The film is heard, and nobody has its picture.
    public var soundAlone: Bool { audience.soundAlone }

    /// The page is put away, and the film goes on over the rest of the app.
    public var aside: Bool { get { audience.aside } set { audience.aside = newValue } }

    /// Something happened around the film; what follows from it is done here.
    public func hear(_ e: FilmAudience.Event) {
        guard !closing else { return }
        if e == .callBegan || e == .headphonesOut { soundTaken = true }
        if e == .gone || e == .windowHidden { decoder.away() }
        obey(audience.hear(e, playing: !state.paused && !state.idle))
        if e == .returns || e == .windowSeen || e == .unlocked { mend() }
    }

    private func watch() {
        func on(_ n: Notification.Name, _ e: FilmAudience.Event) {
            watches.append(NotificationCenter.default.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.hear(e) } })
        }
        on(UIApplication.willResignActiveNotification, .leaves)
        on(UIApplication.didEnterBackgroundNotification, .gone)
        on(UIApplication.willEnterForegroundNotification, .returns)
        on(UIApplication.didBecomeActiveNotification, .front)
        on(UIApplication.protectedDataWillBecomeUnavailableNotification, .locked)
        on(UIApplication.protectedDataDidBecomeAvailableNotification, .unlocked)
        watches.append(NotificationCenter.default.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.soundReset() } })
        watches.append(NotificationCenter.default.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.fits(scarce: true) } })
        for (n, e) in [(UIScene.didEnterBackgroundNotification, FilmAudience.Event.windowHidden), (UIScene.willEnterForegroundNotification, .windowSeen)] {
            watches.append(NotificationCenter.default.addObserver(forName: n, object: nil, queue: .main) { [weak self] note in
                nonisolated(unsafe) let note = note
                MainActor.assumeIsolated {
                    guard let s = note.object as? UIScene, s.session.role.rawValue.contains("PictureInPicture") else { return }
                    self?.hear(e)
                }
            })
        }
    }

    private func changed(_ c: FilmWindow.Change) {
        switch c {
        case .willStart: hear(.windowOpens); windowOn = true
        case .started: break
        case .failed(let why): Self.log.notice("the window did not open: \(why, privacy: .public)"); hear(.windowFailed); if windowOn { windowOn = false } else { windowChanged?(false) }
        case .willStop: hear(.windowClosing)
        case .restore(let done):
            hear(.windowRestores)
            Task {
                let there = await comesBack?() ?? true
                if !there { hear(.pageMissing) }
                done(there)
            }
        case .stopped: windowOn = false; hear(.windowClosed)
        }
    }

    /// The GPU is refused. A phone just locked refuses it too, and says a moment later that the window is out of sight.
    private var asking = false
    private func refusedNow() {
        guard !asking else { return }
        asking = true
        Task {
            try? await Task.sleep(for: .milliseconds(400))
            asking = false
            hear(.drawingRefused)
        }
    }

    private func obey(_ orders: [FilmAudience.Order]) {
        for o in orders {
            switch o {
            case .showInWindow: toWindow()
            case .showOnScreen: toScreen()
            case .openWindow: inWindow ? window?.start() : toWindow { [weak self] in self?.window?.start() }
            case .closeWindow: window?.stop()
            case .play: takeSound(); core.set("pause", "no")
            case .pause: core.set("pause", "yes")
            case .save: keepsPlace?()
            case .soundOnly: core.set("vid", "no")
            case .pictureBack: core.set("vid", "auto")
            case .drawInSoftware: draw(software: true)
            case .drawOnGPU: draw(software: false)
            case .renewDecoder: renew()
            case .end: ends?()
            }
        }
    }

    /// iOS took the sound for a call, and gives it back only when asked.
    private var soundTaken = false
    private func takeSound() {
        if soundLost { return renewSound() }
        guard soundTaken else { return }
        soundTaken = false
        try? AVAudioSession.sharedInstance().setActive(true)
    }

    /// iOS started its sound service again, and what mpv plays through is dead. A film that rests gets a new one only as
    /// it goes on: opening it takes the sound from other apps.
    private var soundLost = false
    private func soundReset() {
        soundLost = true
        if !state.paused, !state.idle { renewSound() }
    }

    /// mpv sets the session up and switches it on as it opens its output, and goes on at the same place.
    private func renewSound() {
        (soundLost, soundTaken) = (false, false)
        core.command(["ao-reload"])
    }

    // MARK: Where the pictures go

    private var inWindow = false

    private func toWindow(then: (@Sendable @MainActor () -> Void)? = nil) {
        guard draws else { return }
        inWindow = true
        core.set("sub-use-margins", "no")
        core.set("sub-scale", "1.35")
        if panscan != "0" { core.set("panscan", "0") }
        // The window opens in the shape its layer has at that moment.
        if Self.simulated { shaped(); sample.superlayer?.layoutIfNeeded() }
        pictures.route(toWindow: true) { [weak self] in DispatchQueue.main.async {
            guard let self, self.inWindow else { return }
            self.first = false
            self.over(self.sample)
            then?()
        } }
        if state.paused { again() }
    }

    private func toScreen() {
        guard draws else { return }
        inWindow = false
        core.set("sub-use-margins", underscan.margins)
        core.set("sub-scale", underscan.scale)
        if panscan != "0" { core.set("panscan", panscan) }
        // Loaded while nobody watched, it has shown none yet: that one goes to the window's layer still.
        if first, !Self.simulated { showFirst(); if state.paused { again() }; return }
        guard !Self.simulated else { shaped(); over(sample); if state.paused { again() }; return }
        // The window's last picture stays till there is one on the screen.
        pictures.route(toWindow: false) { [weak self] in DispatchQueue.main.async {
            guard let self, !self.inWindow else { return }
            self.over(self.layer)
        } }
        if state.paused { again() }
    }

    /// A film that rests draws nothing by itself.
    fileprivate func again() { core.command(["seek", "0", "relative+exact"]) }

    /// The same decoder under its other name: mpv makes a new one and draws the frame it is at once more, without
    /// ever falling to its own on the CPU.
    private func renew() {
        guard draws, !softwareOn else { return }
        #if targetEnvironment(simulator)
        again()
        #else
        if let name = decoder.another() { core.set("hwdec", name) }
        #endif
    }

    /// Seen again: the decoder may be lost all the same, and mpv then goes on with its own, which costs a phone its battery.
    private func mend() {
        mending?.cancel()
        guard draws, !Self.simulated else { return }
        mending = Task { [weak self] in
            for _ in 0..<2 {
                try? await Task.sleep(for: .seconds(1))
                guard let self, !Task.isCancelled, !audience.unseen, !softwareOn else { return }
                let now = await core.string("hwdec-current")
                guard !Task.isCancelled, decoder.isLost(now) else { return }
                Self.log.notice("the decoder was lost; asked for again")
                renew()
            }
        }
    }

    private func draw(software on: Bool) {
        guard draws, on != softwareOn, !Self.simulated else { return }
        softwareOn = on
        #if !targetEnvironment(simulator)
        if let name = decoder.drawing(software: on) { core.set("hwdec", name) }
        #endif
        core.set("vo", on ? "libmpv" : "gpu-next")
    }

    private func over(_ top: CALayer) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.zPosition = top === layer ? 1 : 0
        black.zPosition = top === sample ? 2 : -1
        sample.zPosition = top === sample ? 3 : 0
        CATransaction.commit()
    }

    fileprivate func shaped() {
        guard let w = state.videoWidth, let h = state.videoHeight, w > 0, h > 0 else { return }
        let a = Double(w) / Double(h)
        pictures.film(aspect: a)
        software.film(aspect: onSample ?? a)
        sample.superlayer?.setNeedsLayout()
        fit()
    }

    /// In the simulator the window's layer is the screen's too, and then as large as that.
    var onSample: Double? {
        guard Self.simulated, !inWindow, let b = layer.superlayer?.bounds, b.width > 0, b.height > 0 else { return nil }
        return b.width / b.height
    }

    /// mpv asks how large its surface is only when a picture of a new shape comes. Where it has the
    /// size wrong, after a turn or one that wasn't over when the film began, it is given such a
    /// picture: a hair wider, then as it was.
    func fit() {
        guard state.started, !Self.simulated else { return }
        nudge?.cancel()
        nudge = Task { [core, layer] in
            guard let w = await core.string("osd-width").flatMap(Double.init), let h = await core.string("osd-height").flatMap(Double.init) else { return }
            let real = layer.drawableSize
            guard abs(w - real.width) > 1 || abs(h - real.height) > 1, !Task.isCancelled, let wide = state.videoWidth, let high = state.videoHeight, wide > 0, high > 0 else { return }
            if usual == nil { usual = await core.string("video-aspect-override") }
            guard let usual, !Task.isCancelled else { return }
            core.set("video-aspect-override", String(format: "%.5f", Double(wide) / Double(high) * 1.0004))
            try? await Task.sleep(for: .milliseconds(120))
            // Also when another change came in between: that one looks again.
            core.set("video-aspect-override", usual)
        }
    }

    // MARK: Colours

    public private(set) var isHDR = false
    /// Shaders are drawn on the Mac's own layer only.
    public var videoLayer: CALayer? { nil }

    /// An HDR film as it is, where the screen goes brighter than white: `peak` in nits.
    public func showHDR(_ on: Bool, peak: Int) {
        isHDR = on
        layer.wantsExtendedDynamicRangeContent = on
        core.set("target-colorspace-hint", on ? "yes" : "no")
        core.set("target-peak", on ? String(peak) : "auto")
    }
}

/// mpv draws here from its own thread.
final class VideoLayer: CAMetalLayer, @unchecked Sendable {
    // MoltenVK sets 1x1 to finish a frame early, which flickers and can stay (mpv #13651).
    override var drawableSize: CGSize {
        get { super.drawableSize }
        set { if newValue.width > 1, newValue.height > 1 { super.drawableSize = newValue } }
    }

    var pictures: WindowPictures?
    override func nextDrawable() -> (any CAMetalDrawable)? {
        guard let pictures else { return super.nextDrawable() }
        return pictures.toWindow ? pictures.drawable(for: self) : pictures.watched(super.nextDrawable())
    }
}

/// Stands where the Mac's renderer is in the shared core: here mpv draws by itself, but for the window's other way.
final class VideoRenderer: @unchecked Sendable {
    private let software: SoftwareFrames
    init(_ software: SoftwareFrames) { self.software = software }
    func create(for handle: OpaquePointer) -> Bool { software.create(for: handle) }
    func free() { software.release() }
}

public struct PhoneVideo: UIViewRepresentable {
    let player: PhonePlayer
    public init(_ player: PhonePlayer) { self.player = player }
    public func makeUIView(context: Context) -> Host { Host(player) }
    public func updateUIView(_ view: Host, context: Context) {}

    public final class Host: UIView {
        private let player: PhonePlayer
        /// Looks again once a turn has had its time.
        private var settles: Task<Void, Never>?
        init(_ player: PhonePlayer) {
            self.player = player
            super.init(frame: .zero)
            backgroundColor = .black
            layer.addSublayer(player.black)
            layer.addSublayer(player.sample)
            layer.addSublayer(player.layer)
        }
        required init?(coder: NSCoder) { fatalError("not from a nib") }

        public override func layoutSubviews() {
            super.layoutSubviews()
            let video = player.layer
            // Another page of the same film has it now.
            guard video.superlayer === layer else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            if video.frame != bounds {
                video.frame = bounds
                size(turning: true)
                settles?.cancel()
                // Still upright after that: iOS did not turn the screen, and the picture is not to be drawn for one that lies.
                if traitCollection.userInterfaceIdiom == .phone, bounds.height > bounds.width {
                    settles = Task { [weak self] in
                        guard (try? await Task.sleep(for: .milliseconds(1_200))) != nil else { return }
                        self?.size(turning: false)
                    }
                }
            }
            player.black.frame = bounds
            // Only as large as the film: iOS grows and shrinks its window from here.
            let w = player.state.videoWidth ?? 16, h = player.state.videoHeight ?? 9
            player.sample.frame = player.onSample == nil ? AVMakeRect(aspectRatio: CGSize(width: max(1, w), height: max(1, h)), insideRect: bounds) : bounds
            CATransaction.commit()
        }

        private func size(turning: Bool) {
            let video = player.layer
            guard video.superlayer === layer else { return }
            let size = PhoneVideo.surface(page: bounds.size, screen: window?.screen.bounds.size ?? bounds.size, phone: traitCollection.userInterfaceIdiom == .phone, turning: turning)
            // Said outright: once a frame was drawn the layer no longer follows its own bounds.
            video.drawableSize = CGSize(width: size.width * video.contentsScale, height: size.height * video.contentsScale)
            player.fit()
            player.shaped()
            if PhonePlayer.simulated, player.state.paused { player.again() }
        }
    }

    /// A phone's film lies down over the whole screen: it has that size from the first frame, though the page passes
    /// through others while it turns, and mpv would keep one of those.
    static func surface(page: CGSize, screen: CGSize, phone: Bool, turning: Bool) -> CGSize {
        guard phone, turning || page.width > page.height else { return page }
        return CGSize(width: max(screen.width, screen.height), height: min(screen.width, screen.height))
    }
}
