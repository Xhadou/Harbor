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

/// A logo without the empty margin around it, which would hold it off from what stands beside it.
@MainActor
enum LogoCut {
    private static var known: [String: CGImage] = [:]

    static func cut(_ image: CGImage, at url: String) -> CGImage {
        let key = "\(url)|\(image.width)"
        if let k = known[key] { return k }
        let cut = cut(image)
        if known.count > 40 { known.removeAll() }
        known[key] = cut
        return cut
    }

    /// As much of the picture for a long name as for a tall one, within a box.
    nonisolated static func size(_ image: CGImage, area: CGFloat, within box: CGSize) -> CGSize {
        let aspect = CGFloat(image.width) / CGFloat(max(image.height, 1)), w = min((area * aspect).squareRoot(), box.width, box.height * aspect)
        return CGSize(width: w, height: w / aspect)
    }

    nonisolated static func cut(_ image: CGImage) -> CGImage {
        let w = min(image.width, 512), h = max(1, image.height * w / max(image.width, 1))
        var px = [UInt8](repeating: 0, count: w * h)
        let drawn = px.withUnsafeMutableBytes { b -> Bool in
            guard w > 0, let c = CGContext(data: b.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue) else { return false }
            c.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { return image }
        var left = w, right = -1, top = h, foot = -1
        for y in 0..<h { for x in 0..<w where px[y * w + x] > 12 { left = min(left, x); right = max(right, x); top = min(top, y); foot = max(foot, y) } }
        guard right >= left, foot >= top else { return image }
        let by = CGFloat(image.width) / CGFloat(w), down = CGFloat(image.height) / CGFloat(h)
        let r = CGRect(x: CGFloat(left) * by, y: CGFloat(top) * down, width: CGFloat(right - left + 1) * by, height: CGFloat(foot - top + 1) * down).insetBy(dx: -1, dy: -1).integral
        return image.cropping(to: r) ?? image
    }
}
