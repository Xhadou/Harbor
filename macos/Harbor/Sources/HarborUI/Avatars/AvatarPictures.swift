import AppKit
import SwiftUI

extension Pictures {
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
