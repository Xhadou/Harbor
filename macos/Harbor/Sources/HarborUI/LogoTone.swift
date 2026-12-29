import CoreGraphics

/// Whether a logo is black lettering and nothing else, which can't be read on dark artwork.
@MainActor
enum LogoTone {
    private static var known: [String: Bool] = [:]

    static func isBlack(_ image: CGImage, at url: String) -> Bool {
        if let k = known[url] { return k }
        let black = isBlack(image)
        known[url] = black
        return black
    }

    /// Any colour or light part that is more than a speck means it was drawn to be seen as it is.
    nonisolated static func isBlack(_ image: CGImage) -> Bool {
        let w = 64, h = max(1, min(64, 64 * image.height / max(image.width, 1)))
        var px = [UInt8](repeating: 0, count: w * h * 4)
        let drawn = px.withUnsafeMutableBytes { b -> Bool in
            guard let c = CGContext(data: b.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            c.interpolationQuality = .medium
            c.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { return false }
        var solid = 0, dark = 0
        for i in stride(from: 0, to: px.count, by: 4) where px[i + 3] >= 128 {
            solid += 1
            // Premultiplied: against its own opacity.
            if Int(max(px[i], px[i + 1], px[i + 2])) * 100 < Int(px[i + 3]) * 22 { dark += 1 }
        }
        return solid > 0 && dark * 100 >= solid * 97
    }
}
