import AppKit
import ImageIO
import SwiftUI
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

    /// A cut-out picture on a colour, as one of the profile's own (flatten.ts).
    static func flat(_ image: NSImage, on colour: String, side: Int = 384) -> Data? {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let c = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let all = CGRect(x: 0, y: 0, width: side, height: side)
        c.setFillColor(NSColor(Color(css: colour)).cgColor)
        c.fill(all)
        c.interpolationQuality = .high
        c.draw(cg, in: all)
        return c.makeImage().flatMap { NSBitmapImageRep(cgImage: $0).representation(using: .png, properties: [:]) }
    }
}

extension NSImage {
    /// It has more than one frame.
    var moves: Bool { representations.contains { (($0 as? NSBitmapImageRep)?.value(forProperty: .frameCount) as? Int ?? 1) > 1 } }
}

/// What stands in a profile's circle: a picture of its own, the one the roster names, or its letters.
struct AvatarFace: View {
    let own: NSImage?
    let address: String?
    let colour: String
    let name: String
    let size: CGFloat

    var body: some View {
        ZStack {
            Circle().fill(Color(css: colour))
            if let own {
                if own.moves { MovingPicture(image: own).frame(width: size, height: size).clipShape(Circle()) } else { still(own) }
            } else if let address, address.hasPrefix("http") {
                RemoteImage(address, width: size, height: size).clipShape(Circle())
            } else if let picture = address.flatMap(BundledAvatars.image) {
                still(picture)
            } else if name.isEmpty {
                LineIcon.person.image.resizable().frame(width: size * 0.42, height: size * 0.42).foregroundStyle(.white)
            } else {
                Text(name.prefix(2).uppercased()).font(.system(size: size * 0.35, weight: .bold)).foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size)
    }

    private func still(_ image: NSImage) -> some View {
        Image(nsImage: image).resizable().interpolation(.high).scaledToFill().frame(width: size, height: size).clipShape(Circle())
    }
}
