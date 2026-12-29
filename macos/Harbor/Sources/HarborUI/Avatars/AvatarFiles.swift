import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

extension Pictures {
    /// A picture of a profile's own, small enough to keep: a moving GIF keeps moving (avatar-gif.ts), any other
    /// becomes a PNG.
    static func avatar(_ data: Data, most: CGFloat = 320) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        if CGImageSourceGetType(source) as String? == UTType.gif.identifier, CGImageSourceGetCount(source) > 1 {
            // As much as the released app keeps of one: 560 000 letters of base64.
            if let whole = gif(source, side: 224, frames: 64), whole.count <= 420_000 { return whole }
            if let less = gif(source, side: 152, frames: 32) { return less }
        }
        return png(data, most: most)
    }

    private static func gif(_ source: CGImageSource, side: CGFloat, frames: Int) -> Data? {
        let count = CGImageSourceGetCount(source), step = max(1, Int((Double(count) / Double(frames)).rounded(.up)))
        let out = NSMutableData()
        guard let to = CGImageDestinationCreateWithData(out, UTType.gif.identifier as CFString, (count + step - 1) / step, nil) else { return nil }
        CGImageDestinationSetProperties(to, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        for i in stride(from: 0, to: count, by: step) {
            guard let image = CGImageSourceCreateThumbnailAtIndex(source, i, [
                kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: side,
            ] as CFDictionary) else { return nil }
            let told = (CGImageSourceCopyPropertiesAtIndex(source, i, nil) as? [CFString: Any])?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
            let delay = told?[kCGImagePropertyGIFUnclampedDelayTime] as? Double ?? told?[kCGImagePropertyGIFDelayTime] as? Double ?? 0.1
            CGImageDestinationAddImage(to, image, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFUnclampedDelayTime: max(0.02, delay * Double(step))]] as CFDictionary)
        }
        return CGImageDestinationFinalize(to) ? out as Data : nil
    }
}
