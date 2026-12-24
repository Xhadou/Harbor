import CMpv
import HarborKit
import QuartzCore
import SwiftUI
import UIKit

/// One playback on a phone: the Mac app's mpv core and state, drawing through Metal.
@MainActor
public final class PhonePlayer {
    public let state = PlayerState()
    let layer = VideoLayer()
    private let core: MPVCore
    private var watches: [any NSObjectProtocol] = []
    private var nudge: Task<Void, Never>?
    private var usual: String?

    public init(sound: Bool = true) {
        layer.contentsScale = UITraitCollection.current.displayScale
        layer.framebufferOnly = true
        layer.backgroundColor = UIColor.black.cgColor
        // mpv keeps this pointer; the layer lives as long as the core below it.
        let surface = Int(bitPattern: Unmanaged.passUnretained(layer).toOpaque())
        var extra = [("wid", String(surface)), ("vo", "gpu-next"), ("gpu-api", "vulkan"), ("gpu-context", "moltenvk"),
                     ("video-rotate", "no"), ("demuxer-max-bytes", "64MiB"), ("demuxer-max-back-bytes", "16MiB")]
        #if targetEnvironment(simulator)
        extra.append(("hwdec", "no")) // the simulator has no video decoder of its own
        #endif
        core = MPVCore(PlayerConfiguration(audio: sound && !Quiet.on, extra: extra)) { [state] events in
            DispatchQueue.main.async { MainActor.assumeIsolated { state.apply(events) } }
        }
        // Nothing may draw while the app is away: iOS ends one that does. Sound goes on.
        let names: [(Notification.Name, String)] = [(UIApplication.didEnterBackgroundNotification, "no"), (UIApplication.willEnterForegroundNotification, "auto")]
        watches = names.map { name, picture in
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [core] _ in core.set("vid", picture) }
        }
    }

    isolated deinit { watches.forEach(NotificationCenter.default.removeObserver) }

    /// `options`: how this source wants to be fetched (StreamSetup), set before every file so nothing of the last one's stays.
    public func load(_ url: String, start: Double? = nil, options: [(String, String)] = []) {
        for (k, v) in options { core.set(k, v) }
        var args = ["loadfile", url, "replace"]
        if let start, start > 0 { args += ["-1", "start=\(Self.number(start))"] }
        core.command(args)
        core.set("pause", "no")
    }

    /// mpv asks how large its surface is only when a picture of a new shape comes. Where it has the
    /// size wrong, after a turn or one that wasn't over when the film began, it is given such a
    /// picture: a hair wider, then as it was.
    public func fit() {
        guard state.started else { return }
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

    public func addSubtitle(_ url: String, title: String, lang: String) { core.command(["sub-add", url, "auto", title, lang]) }
    public func pause() { core.set("pause", "yes") }
    public func togglePause() { core.command(["cycle", "pause"]) }
    public func seek(to seconds: Double) { core.command(["seek", Self.number(seconds), "absolute+exact"]) }
    public func seek(by seconds: Double) { core.command(["seek", Self.number(seconds), "relative+exact"]) }
    public func select(_ kind: Track.Kind, number: Int?) {
        let name = switch kind { case .audio: "aid"; case .sub: "sid"; case .video: "vid" }
        core.set(name, number.map(String.init) ?? "no")
    }
    public func property(_ name: String) async -> String? { await core.string(name) }
    public func rejected() async -> [String] { core.rejectedOptions }

    /// Ends mpv, keeping the surface until it has let go of it.
    public func close() async {
        await core.shutdown()
        withExtendedLifetime(layer) {}
    }

    private static func number(_ v: Double) -> String { String(format: "%.3f", v) }
}

/// mpv draws here from its own thread.
final class VideoLayer: CAMetalLayer, @unchecked Sendable {
    // MoltenVK sets 1x1 to finish a frame early, which flickers and can stay (mpv #13651).
    override var drawableSize: CGSize {
        get { super.drawableSize }
        set { if newValue.width > 1, newValue.height > 1 { super.drawableSize = newValue } }
    }
}

/// Stands where the Mac's renderer is in the shared core: here mpv draws by itself.
final class VideoRenderer: @unchecked Sendable {
    func create(for handle: OpaquePointer) -> Bool { true }
    func free() {}
}

public struct PhoneVideo: UIViewRepresentable {
    let player: PhonePlayer
    public init(_ player: PhonePlayer) { self.player = player }
    public func makeUIView(context: Context) -> Host { Host(player.layer) { [weak player] in player?.fit() } }
    public func updateUIView(_ view: Host, context: Context) {}

    public final class Host: UIView {
        private let video: VideoLayer
        private let resized: () -> Void
        init(_ video: VideoLayer, resized: @escaping () -> Void) {
            self.video = video
            self.resized = resized
            super.init(frame: .zero)
            backgroundColor = .black
            layer.addSublayer(video)
        }
        required init?(coder: NSCoder) { fatalError("not from a nib") }
        public override func layoutSubviews() {
            super.layoutSubviews()
            guard video.frame != bounds else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            video.frame = bounds
            // Said outright: once a frame was drawn the layer no longer follows its own bounds.
            video.drawableSize = CGSize(width: bounds.width * video.contentsScale, height: bounds.height * video.contentsScale)
            CATransaction.commit()
            resized()
        }
    }
}
