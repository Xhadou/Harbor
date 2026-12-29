import CMpv
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Part of a film written to a file of its own, with an mpv of its own that encodes instead of playing
/// (`mpv_clip_save` in src-tauri/src/mpv.rs, which starts a second program for it).
public struct ClipOrder: Sendable {
    public var url: String, start: Double, length: Double, output: URL
    /// How the player reaches the film, and which of its tracks are heard and read.
    public var options: [(String, String)]
    /// A subtitle that isn't in the film itself.
    public var subtitle: String?

    public init(url: String, start: Double, length: Double, output: URL, options: [(String, String)] = [], subtitle: String? = nil) {
        self.url = url; self.start = start; self.length = length; self.output = output; self.options = options; self.subtitle = subtitle
    }

    var all: [(String, String)] {
        [
            ("terminal", "no"), ("config", "no"), ("load-scripts", "no"), ("ytdl", "no"), ("idle", "once"), ("input-default-bindings", "no"),
            ("cache", "yes"), ("network-timeout", "60"), ("curl-enabled", "no"), ("sub-auto", "no"), ("hwdec", "no"),
            ("start", String(format: "%.3f", start)), ("length", String(format: "%.3f", length)),
            // Ten bits in H.264 is a film no player on this Mac opens.
            ("vf", "format=yuv420p"),
            ("o", output.path(percentEncoded: false)), ("of", "mp4"),
            ("ovc", "libx264"), ("ovcopts", "preset=veryfast,crf=18"), ("oac", "aac"), ("oacopts", "b=192k"),
        ] + options
    }
}

public enum ClipMaker {
    /// Nothing is left behind where it fails or is called off.
    public static func save(_ order: ClipOrder) async -> Bool {
        let off = Flag()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { done in
                DispatchQueue.global(qos: .userInitiated).async {
                    let ok = encode(order, off) && (try? order.output.resourceValues(forKeys: [.fileSizeKey]).fileSize).map { $0 > 0 } == true
                    if !ok { try? FileManager.default.removeItem(at: order.output) }
                    done.resume(returning: ok)
                }
            }
        } onCancel: { off.raise() }
    }

    private static func encode(_ order: ClipOrder, _ off: Flag) -> Bool {
        guard let h = mpv_create() else { return false }
        // Ending mpv is what finishes the file.
        defer { mpv_terminate_destroy(h) }
        for (k, v) in order.all { mpv_set_option_string(h, k, v) }
        guard mpv_initialize(h) >= 0 else { return false }
        if let s = order.subtitle { MPVCore.withCStrings(["change-list", "sub-files", "append", s]) { _ = mpv_command(h, $0) } }
        guard MPVCore.withCStrings(["loadfile", order.url], { mpv_command(h, $0) }) >= 0 else { return false }
        var ok = false
        while !off.up {
            guard let e = mpv_wait_event(h, 0.5)?.pointee else { break }
            if e.event_id == MPV_EVENT_END_FILE, let end = e.data?.assumingMemoryBound(to: mpv_event_end_file.self).pointee {
                ok = end.reason == MPV_END_FILE_REASON_EOF
                break
            }
            if e.event_id == MPV_EVENT_SHUTDOWN { break }
        }
        return ok
    }

    private final class Flag: @unchecked Sendable {
        private let lock = NSLock()
        private var on = false
        var up: Bool { lock.withLock { on } }
        func raise() { lock.withLock { on = true } }
    }
}

/// Pictures of a film as they were taken, made into a GIF. They wait on the disk, small: thirty seconds
/// of them would be half a gigabyte.
public actor GifMaker {
    public static let width = 640, most = 600
    public static let every = Duration.milliseconds(50)
    private let folder = FileManager.default.temporaryDirectory.appending(path: "harbor-gif-\(UUID().uuidString)", directoryHint: .isDirectory)
    private var frames: [(file: URL, at: Double)] = []

    public init() { try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: folder) }

    /// Where the next picture goes.
    public func next() -> URL { folder.appending(path: "shot.jpg") }

    /// Takes the picture that is there now; `at` in seconds since the first.
    public func take(at: Double) {
        let shot = next(), small = folder.appending(path: String(format: "f%05d.jpg", frames.count))
        defer { try? FileManager.default.removeItem(at: shot) }
        guard frames.count < Self.most, let source = CGImageSourceCreateWithURL(shot as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Double, let h = props[kCGImagePropertyPixelHeight] as? Double, w > 0 else { return }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: max(Double(Self.width), Double(Self.width) * h / w),
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              let out = CGImageDestinationCreateWithURL(small as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(out, image, [kCGImageDestinationLossyCompressionQuality: 0.92] as CFDictionary)
        if CGImageDestinationFinalize(out) { frames.append((small, at)) }
    }

    public var count: Int { frames.count }

    /// Each picture stays as long as it did while they were taken.
    public func write(to file: URL) -> Bool {
        guard !frames.isEmpty, let out = CGImageDestinationCreateWithURL(file as CFURL, UTType.gif.identifier as CFString, frames.count, nil) else { return false }
        CGImageDestinationSetProperties(out, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        for (f, delay) in zip(frames, Self.delays(frames.map(\.at))) {
            guard let source = CGImageSourceCreateWithURL(f.file as CFURL, nil) else { continue }
            CGImageDestinationAddImageFromSource(out, source, 0, [kCGImagePropertyGIFDictionary: [
                kCGImagePropertyGIFUnclampedDelayTime: delay, kCGImagePropertyGIFDelayTime: delay,
            ]] as CFDictionary)
        }
        let ok = CGImageDestinationFinalize(out)
        if !ok { try? FileManager.default.removeItem(at: file) }
        return ok
    }

    /// Hundredths of a second, all a GIF knows: what one is rounded by, the next makes good. Two
    /// pictures to thirty a second.
    static func delays(_ at: [Double]) -> [Double] {
        guard at.count > 1, let first = at.first else { return at.map { _ in 0.08 } }
        var said = 0
        var out: [Double] = []
        for i in 1..<at.count {
            let to = Int(((at[i] - first) * 100).rounded())
            let one = min(max(to - said, 3), 50)
            out.append(Double(one) / 100)
            said += one
        }
        return out + [out.last ?? 0.08]
    }
}
