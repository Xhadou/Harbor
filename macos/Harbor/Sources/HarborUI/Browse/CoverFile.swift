import Foundation
import ImageIO
import UniformTypeIdentifiers
import CoreGraphics

/// A picture from a file as a collection's cover (collection-images.ts): cut to 16:9 and made
/// small enough to be kept with the collection itself.
enum CoverFile {
    static let width = 1200, height = 675
    /// Collections are kept in the app's own settings, which aren't made for large files.
    private static let most = 150_000

    @concurrent static func address(_ file: URL) async -> String? {
        let held = file.startAccessingSecurityScopedResource()
        defer { if held { file.stopAccessingSecurityScopedResource() } }
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                        kCGImageSourceThumbnailMaxPixelSize: 2400]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary), let made = cut(image) else { return nil }
        for quality in [0.82, 0.65, 0.5, 0.35] {
            guard let data = jpeg(made, quality) else { return nil }
            if data.count <= most || quality == 0.35 { return "data:image/jpeg;base64," + data.base64EncodedString() }
        }
        return nil
    }

    private static func cut(_ image: CGImage) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let c = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        let scale = max(CGFloat(width) / CGFloat(image.width), CGFloat(height) / CGFloat(image.height))
        let w = CGFloat(image.width) * scale, h = CGFloat(image.height) * scale
        c.interpolationQuality = .high
        c.draw(image, in: CGRect(x: (CGFloat(width) - w) / 2, y: (CGFloat(height) - h) / 2, width: w, height: h))
        return c.makeImage()
    }

    private static func jpeg(_ image: CGImage, _ quality: Double) -> Data? {
        let out = NSMutableData()
        guard let d = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(d, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        return CGImageDestinationFinalize(d) ? out as Data : nil
    }
}
