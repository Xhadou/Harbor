import AVFoundation
import CoreVideo
import Metal
import MetalPerformanceShaders
import QuartzCore
import os

/// Takes finished pictures to the sample buffer layer, the only kind of layer iOS shows in its
/// picture-in-picture window. mpv goes on drawing as ever: where the layer it draws on would hand it a
/// piece of the screen, it is handed a picture of ours, which is made small and passed on.
final class WindowPictures: @unchecked Sendable {
    /// The longest side of a picture for the window.
    static let side = 1280.0
    let renderer: AVSampleBufferVideoRenderer
    /// iOS doesn't let the app draw with the GPU just now.
    private let refused: @Sendable () -> Void
    private static let log = Logger(subsystem: "app.harbor.phone", category: "window")

    private struct State {
        var toWindow = true
        var free: [any MTLTexture] = []
        var aspect: Double?
        var shown: (@Sendable () -> Void)?
        var count = 0
    }
    private let state = OSAllocatedUnfairLock(uncheckedState: State())
    private let line = DispatchQueue(label: "harbor.window.pictures", qos: .userInteractive)
    // Touched only on `line`.
    private var queue: (any MTLCommandQueue)?
    private var scaler: MPSImageLanczosScale?
    private var pool: (CVPixelBufferPool, Int, Int, OSType)?
    private var cache: CVMetalTextureCache?

    init(_ renderer: AVSampleBufferVideoRenderer, refused: @escaping @Sendable () -> Void) {
        self.renderer = renderer
        self.refused = refused
    }

    var toWindow: Bool { state.withLockUnchecked { $0.toWindow } }

    /// From the next picture on. `shown` is called once, when the first one is where it belongs.
    func route(toWindow: Bool, shown: @escaping @Sendable () -> Void) {
        state.withLockUnchecked { $0.toWindow = toWindow; $0.shown = shown; if !toWindow { $0.free = [] } }
    }

    /// Width by height of the film, whatever black mpv draws around it.
    func film(aspect: Double?) { state.withLockUnchecked { $0.aspect = aspect } }

    private func arrived(inWindow: Bool) {
        let told: (@Sendable () -> Void)? = state.withLockUnchecked { s in
            guard s.toWindow == inWindow else { return nil }
            defer { s.shown = nil }
            return s.shown
        }
        told?()
    }

    // MARK: What mpv draws on

    func drawable(for layer: CAMetalLayer) -> (any CAMetalDrawable)? {
        guard let device = layer.device else { return nil }
        let size = layer.drawableSize, w = Int(size.width), h = Int(size.height)
        let kept: (any MTLTexture)? = state.withLockUnchecked { s in
            s.free.removeAll { $0.width != w || $0.height != h || $0.pixelFormat != layer.pixelFormat }
            return s.free.popLast()
        }
        guard let texture = kept ?? Self.texture(device, layer.pixelFormat, w, h) else { return nil }
        return WindowDrawable(texture, layer: layer) { [self] in take(texture, space: layer.colorspace) }
    }

    /// The real one, watched only for when it is on screen.
    func watched(_ real: (any CAMetalDrawable)?) -> (any CAMetalDrawable)? {
        #if targetEnvironment(simulator)
        if real != nil { line.asyncAfter(deadline: .now() + .milliseconds(16)) { [self] in arrived(inWindow: false) } }
        #else
        real?.addPresentedHandler { [self] _ in arrived(inWindow: false) }
        #endif
        return real
    }

    private static func texture(_ device: any MTLDevice, _ format: MTLPixelFormat, _ w: Int, _ h: Int) -> (any MTLTexture)? {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: max(1, w), height: max(1, h), mipmapped: false)
        d.usage = [.renderTarget, .shaderRead, .shaderWrite, .pixelFormatView]
        d.storageMode = .private
        return device.makeTexture(descriptor: d)
    }

    private func take(_ texture: any MTLTexture, space: CGColorSpace?) {
        // Presented means its drawing was handed to the GPU, not that it is over, and MoltenVK keeps the
        // command buffer to itself. A frame's drawing takes a few milliseconds; this leaves it 24.
        line.asyncAfter(deadline: .now() + .milliseconds(24)) { [self] in
            pass(texture, space: space) { [self] in state.withLockUnchecked { if $0.toWindow, $0.free.count < 4 { $0.free.append(texture) } } }
        }
    }

    // MARK: Smaller, and on

    private func pass(_ texture: any MTLTexture, space: CGColorSpace?, done: @escaping @Sendable () -> Void) {
        let device = texture.device
        if queue == nil {
            queue = device.makeCommandQueue()
            scaler = MPSImageLanczosScale(device: device)
            CVMetalTextureCacheCreate(nil, nil, device, nil, &cache)
        }
        let whole = CGSize(width: texture.width, height: texture.height)
        let film = AVMakeRect(aspectRatio: CGSize(width: state.withLockUnchecked { $0.aspect } ?? whole.width / whole.height, height: 1), insideRect: CGRect(origin: .zero, size: whole)).integral
        let shrink = min(1, Self.side / max(film.width, film.height))
        let w = Int(film.width * shrink) & ~1, h = Int(film.height * shrink) & ~1
        let deep = ![.bgra8Unorm, .bgra8Unorm_srgb, .rgba8Unorm, .rgba8Unorm_srgb].contains(texture.pixelFormat)
        guard let queue, let scaler, let cache, let buffer = buffer(w, h, deep ? kCVPixelFormatType_64RGBAHalf : kCVPixelFormatType_32BGRA) else {
            Self.log.error("no picture of \(w)x\(h) for the window"); return done()
        }
        var made: CVMetalTexture?
        CVMetalTextureCacheCreateTextureFromImage(nil, cache, buffer, nil, deep ? .rgba16Float : .bgra8Unorm, w, h, 0, &made)
        guard let made, let target = CVMetalTextureGetTexture(made), let commands = queue.makeCommandBuffer() else {
            Self.log.error("no texture for the window"); return done()
        }
        let source: any MTLTexture = switch texture.pixelFormat {
        case .bgra8Unorm_srgb: texture.makeTextureView(pixelFormat: .bgra8Unorm) ?? texture
        case .rgba8Unorm_srgb: texture.makeTextureView(pixelFormat: .rgba8Unorm) ?? texture
        default: texture
        }
        var move = MPSScaleTransform(scaleX: Double(w) / film.width, scaleY: Double(h) / film.height,
                                     translateX: -film.minX * Double(w) / film.width, translateY: -film.minY * Double(h) / film.height)
        withUnsafePointer(to: &move) { scaler.scaleTransform = $0; scaler.encode(commandBuffer: commands, sourceTexture: source, destinationTexture: target); scaler.scaleTransform = nil }
        if let space { CVBufferSetAttachment(buffer, kCVImageBufferCGColorSpaceKey, space, .shouldPropagate) }
        nonisolated(unsafe) let kept = (buffer, made)
        commands.addCompletedHandler { [self] c in
            if let e = c.error as NSError? {
                if e.code == Int(MTLCommandBufferError.notPermitted.rawValue) { refused() } else { Self.log.error("a picture for the window failed: \(e.code)") }
            } else { show(kept.0) }
            done()
        }
        commands.commit()
    }

    private func buffer(_ w: Int, _ h: Int, _ format: OSType) -> CVPixelBuffer? {
        if pool.map({ $0.1 != w || $0.2 != h || $0.3 != format }) ?? true {
            pool = Self.pool(w, h, format).map { ($0, w, h, format) }
        }
        var b: CVPixelBuffer?
        if let pool { CVPixelBufferPoolCreatePixelBuffer(nil, pool.0, &b) }
        return b
    }

    static func pool(_ w: Int, _ h: Int, _ format: OSType) -> CVPixelBufferPool? {
        var p: CVPixelBufferPool?
        let of: [CFString: Any] = [kCVPixelBufferPixelFormatTypeKey: format, kCVPixelBufferWidthKey: w, kCVPixelBufferHeightKey: h,
                                   kCVPixelBufferIOSurfacePropertiesKey: [:] as [String: Any], kCVPixelBufferMetalCompatibilityKey: true]
        CVPixelBufferPoolCreate(nil, [kCVPixelBufferPoolMinimumBufferCountKey: 4] as CFDictionary, of as CFDictionary, &p)
        return p
    }

    /// Shown the moment it comes: mpv already waited for the picture's time.
    func show(_ buffer: CVPixelBuffer) {
        var kind: CMVideoFormatDescription?, sample: CMSampleBuffer?
        CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: buffer, formatDescriptionOut: &kind)
        guard let kind else { return }
        var time = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()), decodeTimeStamp: .invalid)
        CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: buffer, formatDescription: kind, sampleTiming: &time, sampleBufferOut: &sample)
        guard let sample else { return }
        if let all = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: true) as? [NSMutableDictionary] {
            all.first?[kCMSampleAttachmentKey_DisplayImmediately] = true
        }
        if renderer.status == .failed || renderer.requiresFlushToResumeDecoding {
            renderer.flush()
        }
        renderer.enqueue(sample)
        arrived(inWindow: true)
    }
}

/// Stands where a piece of the screen would: MoltenVK draws in its texture and presents it.
private final class WindowDrawable: NSObject, CAMetalDrawable, @unchecked Sendable {
    let texture: any MTLTexture
    let layer: CAMetalLayer
    private(set) var presentedTime: CFTimeInterval = 0
    let drawableID: Int
    private let presented: () -> Void
    private var handlers: [MTLDrawablePresentedHandler] = []
    private static let numbers = OSAllocatedUnfairLock(initialState: 1 << 20)

    init(_ texture: any MTLTexture, layer: CAMetalLayer, presented: @escaping () -> Void) {
        self.texture = texture
        self.layer = layer
        self.presented = presented
        drawableID = Self.numbers.withLock { $0 += 1; return $0 }
    }

    func present() {
        presentedTime = CACurrentMediaTime()
        presented()
        let all = handlers
        handlers = []
        all.forEach { $0(self) }
    }
    func present(at time: CFTimeInterval) { present() }
    func present(afterMinimumDuration duration: CFTimeInterval) { present() }
    func addPresentedHandler(_ block: @escaping MTLDrawablePresentedHandler) { handlers.append(block) }
}
