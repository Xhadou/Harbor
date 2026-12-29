import CoreGraphics
import Foundation

/// A picture in two colours: its shadows run into a deep one, its lights into another.
enum Duotone {
    static let size = CGSize(width: 480, height: 720)

    /// `picture` cut to `size` and coloured; nil where little would be seen of it: it is flat, or nearly all dark.
    static func make(_ picture: CGImage, deep: UInt32, light: UInt32) -> CGImage? {
        let w = Int(size.width), h = Int(size.height)
        guard let cut = cut(picture), var grey = lights(cut, w, h), stretch(&grey), grey.reduce(0, { $0 + Int($1) }) > 42 * grey.count else { return nil }
        let map = colours(deep, light)
        var out = [UInt32](repeating: 0, count: w * h)
        for y in 0..<h {
            // Darker towards the foot, where the name stands.
            let fall = max(0, (Double(y) / Double(h) - 0.5) / 0.5), keep = 1 - 0.42 * fall * fall
            for x in 0..<w { out[y * w + x] = map[Int(Double(grey[y * w + x]) * keep)] }
        }
        return out.withUnsafeMutableBytes { b in
            CGContext(data: b.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)?.makeImage()
        }
    }

    /// The part of a wide picture where the most is to be seen, as tall as the picture is. A standing one is kept whole.
    static func cut(_ p: CGImage) -> CGImage? {
        let ratio = size.width / size.height, wide = CGFloat(p.height) * ratio
        guard CGFloat(p.width) > wide * 1.02 else { return p }
        let w = 160, h = max(1, 160 * p.height / p.width)
        guard let grey = lights(p, w, h) else { return nil }
        return p.cropping(to: CGRect(x: CGFloat(place(grey, w, h, across: Int((CGFloat(h) * ratio).rounded()))) * CGFloat(p.width) / CGFloat(w), y: 0, width: wide, height: CGFloat(p.height)).integral)
    }

    /// Where a window `across` wide holds the most edges. Those at its own sides count against it: what is cut there is cut through.
    static func place(_ grey: [UInt8], _ w: Int, _ h: Int, across: Int) -> Int {
        let across = min(across, w)
        var columns = [Double](repeating: 0, count: w)
        for y in 0..<max(0, h - 1) {
            for x in 0..<(w - 1) {
                let i = y * w + x, here = Int(grey[i])
                columns[x] += Double(abs(here - Int(grey[i + 1])) + abs(here - Int(grey[i + w])))
            }
        }
        var best = (0, -Double.infinity)
        for x in 0...(w - across) {
            var sum = 0.0
            for c in 0..<across {
                // Most in the middle, nothing gained at the sides.
                sum += columns[x + c] * sin(Double.pi * (Double(c) + 0.5) / Double(across))
            }
            let off = abs(Double(x) + Double(across) / 2 - Double(w) / 2) / Double(w)
            sum *= 1 - 0.25 * off
            if sum > best.1 { best = (x, sum) }
        }
        return best.0
    }

    private static func lights(_ p: CGImage, _ w: Int, _ h: Int) -> [UInt8]? {
        var out = [UInt8](repeating: 0, count: w * h)
        let done = out.withUnsafeMutableBytes { b -> Bool in
            guard let c = CGContext(data: b.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            c.interpolationQuality = .high
            // Filled, whatever its shape.
            let by = max(CGFloat(w) / CGFloat(p.width), CGFloat(h) / CGFloat(p.height)), size = CGSize(width: CGFloat(p.width) * by, height: CGFloat(p.height) * by)
            c.draw(p, in: CGRect(x: (CGFloat(w) - size.width) / 2, y: (CGFloat(h) - size.height) / 2, width: size.width, height: size.height))
            return true
        }
        return done ? out : nil
    }

    /// From the darkest to the lightest it has, so a dull picture is as strong as the next. False where there is nothing between them.
    static func stretch(_ grey: inout [UInt8]) -> Bool {
        var counts = [Int](repeating: 0, count: 256)
        for g in grey { counts[Int(g)] += 1 }
        func at(_ share: Double) -> Int {
            var left = Int(Double(grey.count) * share)
            for (i, n) in counts.enumerated() { left -= n; if left < 0 { return i } }
            return 255
        }
        let low = at(0.02), high = at(0.98)
        guard high - low > 40 else { return false }
        // The middle of what it has comes to stand a little under the middle.
        let middle = min(0.85, max(0.15, Double(at(0.5) - low) / Double(high - low))), bend = min(1.8, max(0.6, Foundation.log(0.42) / Foundation.log(middle)))
        let map = (0..<256).map { UInt8(min(1, pow(min(1, max(0, Double($0 - low) / Double(high - low))), bend)) * 255) }
        for i in grey.indices { grey[i] = map[Int(grey[i])] }
        return true
    }

    /// 256 steps from nearly black through the deep colour to the light one.
    private static func colours(_ deep: UInt32, _ light: UInt32) -> [UInt32] {
        func part(_ c: UInt32, _ shift: UInt32) -> Double { Double((c >> shift) & 0xFF) }
        return (0..<256).map { i in
            let t = Double(i) / 255, middle = 0.47
            func mix(_ s: UInt32) -> UInt32 {
                let d = part(deep, s), dark = d * 0.09, l = part(light, s)
                let v = t < middle ? dark + (d - dark) * (t / middle) : d + (l - d) * ((t - middle) / (1 - middle))
                return UInt32(min(255, max(0, v)))
            }
            return 0xFF00_0000 | mix(16) << 16 | mix(8) << 8 | mix(0)
        }
    }
}
