import AppKit
import QuartzCore
import SwiftUI

/// Shows the player's frames. Drawing is driven by mpv (the renderer calls `display()` from its
/// frame queue when a frame is due), not by Core Animation's clock.
public final class MPVLayer: CAOpenGLLayer {
    private let renderer: VideoRenderer?
    /// The colours it is drawn in when it goes past an ordinary picture's brightness.
    let hdr: HDRSpace?

    init(renderer: VideoRenderer, hdr: HDRSpace? = nil) {
        self.renderer = renderer
        self.hdr = hdr
        super.init()
        if let hdr {
            colorspace = CGColorSpace(name: hdr == .bt2020 ? CGColorSpace.itur_2100_PQ : CGColorSpace.displayP3_PQ)
            contentsFormat = .RGBA16Float
            wantsExtendedDynamicRangeContent = true
        }
        isAsynchronous = false
        isOpaque = true
        needsDisplayOnBoundsChange = true
        autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        backgroundColor = NSColor.black.cgColor
    }

    // Core Animation's copies for presentation; they never draw.
    override init(layer: Any) {
        renderer = nil
        hdr = nil
        super.init(layer: layer)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    public override func copyCGLPixelFormat(forDisplayMask mask: UInt32) -> CGLPixelFormatObj {
        guard let renderer else { return super.copyCGLPixelFormat(forDisplayMask: mask) }
        return CGLRetainPixelFormat(hdr == nil ? renderer.pixelFormat : renderer.floatFormat ?? renderer.pixelFormat)
    }

    public override func copyCGLContext(forPixelFormat pf: CGLPixelFormatObj) -> CGLContextObj {
        guard let renderer else { return super.copyCGLContext(forPixelFormat: pf) }
        return CGLRetainContext(renderer.glContext)
    }

    public override func releaseCGLContext(_ ctx: CGLContextObj) { CGLReleaseContext(ctx) }
    public override func releaseCGLPixelFormat(_ pf: CGLPixelFormatObj) { CGLReleasePixelFormat(pf) }

    public override func draw(inCGLContext ctx: CGLContextObj, pixelFormat pf: CGLPixelFormatObj, forLayerTime t: CFTimeInterval, displayTime ts: UnsafePointer<CVTimeStamp>?) {
        renderer?.draw(float: hdr != nil)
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

/// The colours of an HDR film, as the display is told of them.
public enum HDRSpace: Sendable { case bt2020, displayP3 }

extension Player {
    /// HDR as it is, on a float surface in the film's own curve; nil for the ordinary 8-bit
    /// picture. A surface can't change its kind, so the layer is another one, on the same mpv.
    /// `peak` is what the display reaches, in nits: brighter parts are brought down to it rather
    /// than cut off, and a display that can take all of the film gets it untouched.
    public func showHDR(_ space: HDRSpace?, peak: Int = 0) {
        guard let renderer, let old = videoLayer, space == nil || renderer.floatFormat != nil else { return }
        for (name, value) in Self.target(space, peak: peak) { set(name, value) }
        guard old.hdr != space else { return }
        let layer = MPVLayer(renderer: renderer, hdr: space)
        layer.contentsScale = old.contentsScale
        layer.frame = old.frame
        videoLayer = layer
        videoView?.layer = layer
        if videoView?.window != nil { renderer.show(in: layer) }
    }

    /// The colours the picture is shown in now, when that is HDR.
    public var hdr: HDRSpace? { videoLayer?.hdr }

    static func target(_ space: HDRSpace?, peak: Int) -> [(String, String)] {
        guard let space else { return [("target-trc", "auto"), ("target-prim", "auto"), ("target-peak", "auto")] }
        return [("target-prim", space == .bt2020 ? "bt.2020" : "display-p3"), ("target-trc", "pq"), ("target-peak", peak > 0 ? String(min(max(peak, 10), 10_000)) : "auto")]
    }

    /// Moves the picture into another view, in any window: mpv and what it has read stay as they are.
    public func showVideo(in place: NSView) {
        let view = videoView ?? VideoHostView()
        if videoView == nil {
            view.wantsLayer = true
            view.layer = videoLayer ?? CALayer()
            view.layer?.backgroundColor = NSColor.black.cgColor
            view.autoresizingMask = [.width, .height]
            view.moved = { [weak self] in self?.smoothing?.look() }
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

    /// The screen the picture is on.
    public var videoScreen: NSScreen? { videoView?.window?.screen }

    /// The picture's corners; square ones, the usual, cost nothing.
    public func round(_ radius: CGFloat) {
        videoView?.layer?.cornerRadius = radius
        videoView?.layer?.masksToBounds = radius > 0
    }

    /// Shows the film in another view, on a surface of its own that has the picture already. The old one keeps its
    /// last picture until what is handed back is taken away, so nothing is black in between.
    public func handVideo(to place: NSView) -> NSView? {
        guard let renderer, let old = videoLayer, let was = videoView else { showVideo(in: place); return nil }
        let layer = MPVLayer(renderer: renderer, hdr: old.hdr)
        layer.contentsScale = old.contentsScale
        videoView = nil
        videoLayer = layer
        showVideo(in: place)
        layer.display()
        renderer.show(in: layer)
        return was
    }

    /// Back to the view SwiftUI shows it in.
    public func returnVideo() -> NSView? { home.flatMap { handVideo(to: $0) } }
}

/// Keeps the layer's pixel scale in step with the screen the window is on.
final class VideoHostView: NSView {
    var hidesWhenMoved = false
    var moved: () -> Void = {}

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        rescale()
        moved()
        if hidesWhenMoved { isHidden = true }
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        rescale()
    }

    override func layout() { super.layout(); rescale() }

    /// The screen's pixels to one of the view's points, which the window may draw larger than its own.
    private func rescale() {
        guard window != nil, let layer else { return }
        let scale = convertToBacking(NSSize(width: 1, height: 1)).width
        if abs(layer.contentsScale - scale) > 0.001 { layer.contentsScale = scale }
    }
}
