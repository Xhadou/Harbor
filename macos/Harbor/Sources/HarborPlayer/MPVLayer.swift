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

    public func makeCoordinator() -> Coordinator { Coordinator(renderer: player.renderer) }

    public func makeNSView(context: Context) -> NSView {
        let view = VideoHostView()
        view.wantsLayer = true
        view.layer = player.videoLayer ?? CALayer()
        view.layer?.backgroundColor = NSColor.black.cgColor
        context.coordinator.renderer?.show(in: player.videoLayer)
        return view
    }

    public func updateNSView(_ view: NSView, context: Context) {}

    public static func dismantleNSView(_ view: NSView, coordinator: Coordinator) {
        coordinator.renderer?.show(in: nil)
    }

    public final class Coordinator {
        let renderer: VideoRenderer?
        init(renderer: VideoRenderer?) { self.renderer = renderer }
    }
}

/// Keeps the layer's pixel scale in step with the screen the window is on.
private final class VideoHostView: NSView {
    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        layer?.contentsScale = window?.backingScaleFactor ?? 2
    }
}
