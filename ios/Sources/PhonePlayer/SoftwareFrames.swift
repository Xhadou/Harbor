import CMpv
import CoreVideo
import Foundation
import QuartzCore

/// The other road to the window: mpv's own software drawing into picture buffers, no GPU in it.
final class SoftwareFrames: @unchecked Sendable {
    private let pictures: WindowPictures
    private let line = DispatchQueue(label: "harbor.window.software", qos: .userInteractive)
    private var context: OpaquePointer?
    private var pool: (CVPixelBufferPool, Int, Int)?
    private var aspect = 16.0 / 9
    static let side = PhonePlayer.simulated ? 1748 : 960

    init(_ pictures: WindowPictures) { self.pictures = pictures }

    func film(aspect: Double) { line.async { self.aspect = aspect } }

    func create(for handle: OpaquePointer) -> Bool {
        let kind = strdup("sw")
        defer { free(kind) }
        var made: OpaquePointer?
        var params = [mpv_render_param(type: MPV_RENDER_PARAM_API_TYPE, data: kind), mpv_render_param()]
        guard mpv_render_context_create(&made, handle, &params) >= 0, let made else { return false }
        context = made
        mpv_render_context_set_update_callback(made, { me in
            let me = Unmanaged<SoftwareFrames>.fromOpaque(me!).takeUnretainedValue()
            me.line.async { me.draw() }
        }, Unmanaged.passUnretained(self).toOpaque())
        return true
    }

    func release() {
        line.sync {
            guard let c = context else { return }
            context = nil
            mpv_render_context_set_update_callback(c, nil, nil)
            mpv_render_context_free(c)
        }
    }

    private func draw() {
        guard let context, mpv_render_context_update(context) & UInt64(MPV_RENDER_UPDATE_FRAME.rawValue) != 0 else { return }
        let w = (aspect >= 1 ? Self.side : Int(Double(Self.side) * aspect)) & ~1, h = (aspect >= 1 ? Int(Double(Self.side) / aspect) : Self.side) & ~1
        if pool.map({ $0.1 != w || $0.2 != h }) ?? true { pool = WindowPictures.pool(w, h, kCVPixelFormatType_32BGRA).map { ($0, w, h) } }
        var made: CVPixelBuffer?
        if let pool { CVPixelBufferPoolCreatePixelBuffer(nil, pool.0, &made) }
        guard let made else { return }
        CVPixelBufferLockBaseAddress(made, [])
        var size: [Int32] = [Int32(w), Int32(h)], stride = CVPixelBufferGetBytesPerRow(made), wait: Int32 = 0
        let format = strdup("bgr0")
        defer { free(format) }
        let status = size.withUnsafeMutableBufferPointer { size in
            withUnsafeMutablePointer(to: &stride) { stride in
                withUnsafeMutablePointer(to: &wait) { wait in
                    var params = [mpv_render_param(type: MPV_RENDER_PARAM_SW_SIZE, data: size.baseAddress), mpv_render_param(type: MPV_RENDER_PARAM_SW_FORMAT, data: format),
                                  mpv_render_param(type: MPV_RENDER_PARAM_SW_STRIDE, data: stride), mpv_render_param(type: MPV_RENDER_PARAM_SW_POINTER, data: CVPixelBufferGetBaseAddress(made)),
                                  mpv_render_param(type: MPV_RENDER_PARAM_BLOCK_FOR_TARGET_TIME, data: wait), mpv_render_param()]
                    return mpv_render_context_render(context, &params)
                }
            }
        }
        CVPixelBufferUnlockBaseAddress(made, [])
        mpv_render_context_report_swap(context)
        if status >= 0 {
            CVBufferSetAttachment(made, kCVImageBufferCGColorSpaceKey, CGColorSpace(name: CGColorSpace.sRGB)!, .shouldPropagate)
            pictures.show(made)
        }
    }
}
