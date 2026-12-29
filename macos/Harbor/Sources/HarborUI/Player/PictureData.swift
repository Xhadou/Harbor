import AppKit
import HarborKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

// Pictures the viewer brings for the player: on the seek bar and on its buttons. They are kept in
// settings as data addresses, as the released app keeps them.

/// A picture from a data address, with every frame of one that moves.
@MainActor
final class PictureData {
    let frames: [CGImage]
    /// When each frame gives way to the next.
    private let ends: [Double]
    var moves: Bool { frames.count > 1 }

    private static let kept: NSCache<NSString, PictureData> = { let c = NSCache<NSString, PictureData>(); c.countLimit = 40; return c }()

    static func of(_ address: String) -> PictureData? {
        if let have = kept.object(forKey: address as NSString) { return have }
        guard let data = DataImage.data(address), let made = PictureData(data) else { return nil }
        kept.setObject(made, forKey: address as NSString)
        return made
    }

    private init?(_ data: Data) {
        var frames: [CGImage] = [], ends: [Double] = [], at = 0.0
        if let source = CGImageSourceCreateWithData(data as CFData, nil) {
            for i in 0..<min(CGImageSourceGetCount(source), 300) {
                guard let image = CGImageSourceCreateImageAtIndex(source, i, nil) else { continue }
                let p = CGImageSourceCopyPropertiesAtIndex(source, i, nil) as? [CFString: Any], gif = p?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
                let wait = (gif?[kCGImagePropertyGIFUnclampedDelayTime] ?? gif?[kCGImagePropertyGIFDelayTime]) as? Double ?? 0.1
                frames.append(image)
                at += wait < 0.02 ? 0.1 : wait
                ends.append(at)
            }
        }
        // A drawing, at a size that stays sharp on the largest dot.
        if frames.isEmpty, let drawing = NSImage(data: data), drawing.size.width > 0, drawing.size.height > 0 {
            let scale = 400 / max(drawing.size.width, drawing.size.height)
            var r = CGRect(x: 0, y: 0, width: drawing.size.width * scale, height: drawing.size.height * scale)
            if let image = drawing.cgImage(forProposedRect: &r, context: nil, hints: nil) { frames = [image]; ends = [1] }
        }
        guard !frames.isEmpty else { return nil }
        self.frames = frames
        self.ends = ends
    }

    func frame(at date: Date) -> CGImage {
        guard moves, let whole = ends.last else { return frames[0] }
        let t = date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: whole)
        return frames[ends.firstIndex { t < $0 } ?? 0]
    }
}

/// The picture whole, in the space it is given.
struct DataPicture: View {
    let address: String

    var body: some View {
        if let picture = PictureData.of(address) {
            TimelineView(.animation(minimumInterval: 1 / 30, paused: !picture.moves)) { t in
                Image(decorative: picture.frame(at: t.date), scale: 1).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
            }
        } else { Image(systemName: "exclamationmark.circle").resizable().aspectRatio(contentMode: .fit).opacity(0.6) }
    }
}

/// Side by side along a bar, as high as it is.
struct TiledPicture: View {
    let address: String

    var body: some View {
        if let picture = PictureData.of(address) {
            TimelineView(.animation(minimumInterval: 1 / 30, paused: !picture.moves)) { t in
                Canvas { c, size in
                    let frame = picture.frame(at: t.date), wide = max(size.height * CGFloat(frame.width) / CGFloat(max(frame.height, 1)), 1)
                    let image = c.resolve(Image(decorative: frame, scale: 1))
                    for x in stride(from: 0, to: size.width, by: wide) { c.draw(image, in: CGRect(x: x, y: 0, width: wide, height: size.height)) }
                }
            }
        }
    }
}

// MARK: Bringing one

enum PictureChoice {
    /// Asks for a file. nil when none was picked.
    @MainActor static func file(_ types: [UTType] = [.png, .gif, .webP, .jpeg, .svg]) async -> URL? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = types
        panel.allowsMultipleSelection = false
        return await withCheckedContinuation { done in panel.begin { done.resume(returning: $0 == .OK ? panel.url : nil) } }
    }

    struct Refused: Error { let words: String }

    /// Made small enough to keep: drawings and moving pictures as they are, others drawn no larger than `most`.
    @concurrent static func seekPicture(_ url: URL, most: Int, quality: Double) async throws(Refused) -> String {
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0, kind = UTType(filenameExtension: url.pathExtension)
        func refuse(_ key: String) -> Refused { Refused(words: tr(key, ["size": DataImage.size(size)])) }
        if kind == .svg, size > DataImage.mostSVG { throw refuse(trKey("That SVG is {size} (max 512 KB). Optimize it at svgomg or save it smaller and try again.")) }
        if kind == .gif, size > DataImage.mostGIF { throw refuse(trKey("Animated GIFs are kept as-is to preserve animation, but this one is {size} and the cap is 2 MB. Try a shorter or lower-frame-rate version.")) }
        if size > DataImage.mostSource { throw refuse(trKey("That file is {size}. Source images need to be under 16 MB before resizing.")) }
        guard let data = try? Data(contentsOf: url) else { throw refuse(trKey("Couldn't read that image. Try a different file.")) }
        if kind == .svg { return DataImage.address(Data(DataImage.cleanSVG(String(decoding: data, as: UTF8.self)).utf8), type: "image/svg+xml") }
        if kind == .gif { return DataImage.address(data, type: "image/gif") }
        for (most, quality) in [(most, quality), (most / 2, 0.82)] {
            guard let small = shrunk(data, most: most, quality: quality) else { throw refuse(trKey("Couldn't read that image. Try a PNG, JPEG, or WebP.")) }
            if small.utf8.count <= DataImage.mostKept { return small }
        }
        throw refuse(trKey("Even after auto-shrinking this image is still too big to store. Try one with a tighter crop."))
    }

    /// PNG where it can be seen through, else JPEG: the system doesn't write WebP.
    private static func shrunk(_ data: Data, most: Int, quality: Double) -> String? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: most,
              ] as CFDictionary) else { return nil }
        let clear = ![.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo), out = NSMutableData()
        guard let to = CGImageDestinationCreateWithData(out, (clear ? UTType.png : .jpeg).identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(to, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        return CGImageDestinationFinalize(to) ? DataImage.address(out as Data, type: clear ? "image/png" : "image/jpeg") : nil
    }

    /// A button's own picture, kept as it is.
    @concurrent static func icon(_ url: URL) async throws(Refused) -> String {
        guard let kind = UTType(filenameExtension: url.pathExtension), let type = kind.preferredMIMEType, [.png, .svg, .webP, .jpeg].contains(kind) else {
            throw Refused(words: tr("Please choose a PNG, SVG, JPG, or WebP image."))
        }
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        if size > DataImage.mostIcon { throw Refused(words: tr("Icon must be under {max} KB. Yours is {size} KB.", ["max": 256, "size": Int((Double(size) / 1024).rounded())])) }
        guard let data = try? Data(contentsOf: url) else { throw Refused(words: tr("Could not read the file.")) }
        guard await PictureData.of(DataImage.address(data, type: type)) != nil else { throw Refused(words: tr("Unexpected file contents.")) }
        return DataImage.address(kind == .svg ? Data(DataImage.cleanSVG(String(decoding: data, as: UTF8.self)).utf8) : data, type: type)
    }
}
