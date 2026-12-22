import AppKit
import QuartzCore
import SwiftUI

/// Shows the player's frames. Drawing is driven by mpv (the renderer calls `display()` from its
/// frame queue when a frame is due), not by Core Animation's clock.
public final class MPVLayer: CAOpenGLLayer {
    private let renderer: VideoRenderer?

    init(renderer: VideoRenderer) {
        self.renderer = renderer
        super.init()
        isAsynchronous = false
        isOpaque = true
        needsDisplayOnBoundsChange = true
        autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        backgroundColor = NSColor.black.cgColor
    }

    // Core Animation's copies for presentation; they never draw.
    override init(layer: Any) {
        renderer = nil
        super.init(layer: layer)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    public override func copyCGLPixelFormat(forDisplayMask mask: UInt32) -> CGLPixelFormatObj {
        guard let renderer else { return super.copyCGLPixelFormat(forDisplayMask: mask) }
        return CGLRetainPixelFormat(renderer.pixelFormat)
    }

    public override func copyCGLContext(forPixelFormat pf: CGLPixelFormatObj) -> CGLContextObj {
        guard let renderer else { return super.copyCGLContext(forPixelFormat: pf) }
        return CGLRetainContext(renderer.glContext)
    }

    public override func releaseCGLContext(_ ctx: CGLContextObj) { CGLReleaseContext(ctx) }
    public override func releaseCGLPixelFormat(_ pf: CGLPixelFormatObj) { CGLReleasePixelFormat(pf) }

    public override func draw(inCGLContext ctx: CGLContextObj, pixelFormat pf: CGLPixelFormatObj, forLayerTime t: CFTimeInterval, displayTime ts: UnsafePointer<CVTimeStamp>?) {
        renderer?.draw()
    }
}

/// The picture, for SwiftUI. Controls go on top of it in a ZStack.
public struct PlayerVideoView: NSViewRepresentable {
    let player: Player

    public init(player: Player) { self.player = player }

    public func makeCoordinator() -> Coordinator { Coordinator(player: player) }

    public func makeNSView(context: Context) -> NSView {
        let place = NSView()
        player.home = place
        player.showVideo(in: place)
        player.renderer?.show(in: player.videoLayer)
        return place
    }

    public func updateNSView(_ view: NSView, context: Context) {}

    public static func dismantleNSView(_ view: NSView, coordinator: Coordinator) {
        coordinator.player?.renderer?.show(in: nil)
    }

    @MainActor public final class Coordinator {
        weak var player: Player?
        init(player: Player) { self.player = player }
    }
}

extension Player {
    /// Moves the picture into another view, in any window: mpv and what it has read stay as they are.
    public func showVideo(in place: NSView) {
        let view = videoView ?? VideoHostView()
        if videoView == nil {
            view.wantsLayer = true
            view.layer = videoLayer ?? CALayer()
            view.layer?.backgroundColor = NSColor.black.cgColor
            view.autoresizingMask = [.width, .height]
            videoView = view
        }
        view.frame = place.bounds
        place.addSubview(view, positioned: .below, relativeTo: nil)
    }

    /// A view on its way out of the window is moved to another parent first, where the video is
    /// black for a moment. With this it goes at once instead, leaving what is behind it.
    public var hidesWhenMoved: Bool {
        get { videoView?.hidesWhenMoved ?? false }
        set { videoView?.hidesWhenMoved = newValue }
    }

    /// Back to the view SwiftUI shows it in.
    public func returnVideo() { if let home { showVideo(in: home) } }
}

/// Keeps the layer's pixel scale in step with the screen the window is on.
final class VideoHostView: NSView {
    var hidesWhenMoved = false

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if hidesWhenMoved { isHidden = true }
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        if let scale = window?.backingScaleFactor { layer?.contentsScale = scale }
    }
}
