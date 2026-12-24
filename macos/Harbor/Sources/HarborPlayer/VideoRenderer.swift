import CMpv
import Foundation
import OpenGL.GL3
import QuartzCore
import os

/// The OpenGL side of the player: its own GL context, the mpv render context made on it, and the
/// queue frames are drawn from. The core creates and frees the render context; the layer only
/// draws into whatever framebuffer Core Animation hands it.
///
/// Every mpv_render_* call holds the GL context's lock with the context current, so calls from
/// the frame queue, a resize on the main thread and the core's create/free never overlap.
final class VideoRenderer: @unchecked Sendable {
    let pixelFormat: CGLPixelFormatObj
    let glContext: CGLContextObj
    private let frames = DispatchQueue(label: "harbor.mpv.frames", qos: .userInteractive)
    private let framePending = OSAllocatedUnfairLock(initialState: false)
    // Guarded by the GL context lock.
    private var render: OpaquePointer?
    private weak var layer: CALayer?
    /// The display's own clock tells mpv when a frame was shown (motion smoothing); else each draw does.
    private var clocked = false

    /// The float surface of an HDR layer, made the first time a film needs it; nil on graphics
    /// without one.
    private(set) lazy var floatFormat = Self.format([kCGLPFAColorSize, CGLPixelFormatAttribute(64), kCGLPFAColorFloat])

    private static func format(_ color: [CGLPixelFormatAttribute]) -> CGLPixelFormatObj? {
        var attributes: [CGLPixelFormatAttribute] = [
            kCGLPFAOpenGLProfile, CGLPixelFormatAttribute(kCGLOGLPVersion_3_2_Core.rawValue),
            kCGLPFAAccelerated, kCGLPFADoubleBuffer,
        ] + color + [kCGLPFAAllowOfflineRenderers, CGLPixelFormatAttribute(0)]
        var format: CGLPixelFormatObj?
        var count: GLint = 0
        CGLChoosePixelFormat(&attributes, &format, &count)
        return format
    }

    init?() {
        // 8 bits, as the current app uses outside HDR. Core Animation reads a float surface as
        // linear light, which would encode mpv's output a second time.
        guard let format = Self.format([kCGLPFAColorSize, CGLPixelFormatAttribute(24)]) else { return nil }
        var context: CGLContextObj?
        guard CGLCreateContext(format, nil, &context) == kCGLNoError, let context else {
            CGLReleasePixelFormat(format)
            return nil
        }
        pixelFormat = format
        glContext = context
    }

    deinit {
        CGLReleaseContext(glContext)
        CGLReleasePixelFormat(pixelFormat)
        if let floatFormat { CGLReleasePixelFormat(floatFormat) }
    }

    /// The layer that shows the frames; `display()` on it draws the next one.
    func show(in layer: CALayer?) {
        withContext { self.layer = layer }
        requestFrame()
    }

    var isAttached: Bool { withContext { render != nil } }

    private func withContext<R>(_ body: () -> R) -> R {
        CGLLockContext(glContext)
        let previous = CGLGetCurrentContext()
        CGLSetCurrentContext(glContext)
        defer {
            CGLSetCurrentContext(previous)
            CGLUnlockContext(glContext)
        }
        return body()
    }

    // MARK: Called by the core, on its queue

    func create(for handle: OpaquePointer) -> Bool {
        withContext {
            var initParams = mpv_opengl_init_params(get_proc_address: { _, name in
                guard let name else { return nil }
                return CFBundleGetFunctionPointerForName(
                    CFBundleGetBundleWithIdentifier("com.apple.opengl" as CFString),
                    CFStringCreateWithCString(nil, name, CFStringBuiltInEncodings.ASCII.rawValue))
            }, get_proc_address_ctx: nil)
            var ctx: OpaquePointer?
            let status = MPV_RENDER_API_TYPE_OPENGL.withCString { api in
                withUnsafeMutablePointer(to: &initParams) { initPointer in
                    var params = [
                        mpv_render_param(type: MPV_RENDER_PARAM_API_TYPE, data: UnsafeMutableRawPointer(mutating: api)),
                        mpv_render_param(type: MPV_RENDER_PARAM_OPENGL_INIT_PARAMS, data: initPointer),
                        mpv_render_param(),
                    ]
                    return mpv_render_context_create(&ctx, handle, &params)
                }
            }
            guard status >= 0, let ctx else {
                Logger(subsystem: "Harbor", category: "mpv").error("render context: \(String(cString: mpv_error_string(status)), privacy: .public)")
                return false
            }
            // Set right away: mpv may wait on the first update otherwise.
            mpv_render_context_set_update_callback(ctx, { pointer in
                // mpv's thread: no libmpv calls here, only a hop to the frame queue.
                Unmanaged<VideoRenderer>.fromOpaque(pointer!).takeUnretainedValue().requestFrame()
            }, Unmanaged.passUnretained(self).toOpaque())
            render = ctx
            return true
        }
    }

    func free() {
        withContext {
            guard let ctx = render else { return }
            // No callback can start once this returns, and the free below waits for mpv to let go.
            mpv_render_context_set_update_callback(ctx, nil, nil)
            mpv_render_context_free(ctx)
            render = nil
        }
        requestFrame()
    }

    // MARK: Frames

    /// Whether `swapped()` is called at every refresh of the display.
    func clocked(_ on: Bool) { withContext { clocked = on } }

    /// The display took what was drawn last.
    func swapped() { withContext { if let ctx = render { mpv_render_context_report_swap(ctx) } } }

    private func requestFrame() {
        let already = framePending.withLock { pending in
            defer { pending = true }
            return pending
        }
        // The pending block holds the renderer, so it cannot go away under the callback.
        if !already { frames.async { self.pump() } }
    }

    private func pump() {
        framePending.withLock { $0 = false }
        let (wantsFrame, layer) = withContext { () -> (Bool, CALayer?) in
            guard let ctx = render else { return (true, self.layer) }
            return (mpv_render_context_update(ctx) & UInt64(MPV_RENDER_UPDATE_FRAME.rawValue) != 0, self.layer)
        }
        guard wantsFrame, let layer else { return }
        layer.display()
        CATransaction.flush()
    }

    /// Draws into the framebuffer Core Animation bound, at the viewport's size. The context is
    /// already current; the (recursive) lock is taken again so `render` is read under it.
    func draw(float: Bool) {
        CGLLockContext(glContext)
        defer { CGLUnlockContext(glContext) }
        var fbo: GLint = 0
        glGetIntegerv(GLenum(GL_DRAW_FRAMEBUFFER_BINDING), &fbo)
        var viewport = [GLint](repeating: 0, count: 4)
        glGetIntegerv(GLenum(GL_VIEWPORT), &viewport)
        guard let ctx = render else {
            glClearColor(0, 0, 0, 1)
            glClear(GLbitfield(GL_COLOR_BUFFER_BIT))
            glFlush()
            return
        }
        var target = mpv_opengl_fbo(fbo: fbo, w: viewport[2], h: viewport[3], internal_format: float ? GL_RGBA16F : 0)
        var flip: CInt = 1
        withUnsafeMutablePointer(to: &target) { target in
            withUnsafeMutablePointer(to: &flip) { flip in
                var params = [
                    mpv_render_param(type: MPV_RENDER_PARAM_OPENGL_FBO, data: target),
                    mpv_render_param(type: MPV_RENDER_PARAM_FLIP_Y, data: flip),
                    mpv_render_param(),
                ]
                _ = mpv_render_context_render(ctx, &params)
            }
        }
        glFlush()
        if !clocked { mpv_render_context_report_swap(ctx) }
    }
}
