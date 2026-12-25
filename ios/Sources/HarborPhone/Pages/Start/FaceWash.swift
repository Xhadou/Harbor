import HarborKit
import SwiftUI

/// The colours of a profile's own picture over the whole page, dark enough for white words. Never a title's picture:
/// a PIN may stand before what that profile watches.
struct FaceWash: View {
    let profile: Profile
    @Environment(\.displayScale) private var scale
    /// Those before stay whole under the one that comes: no black between two.
    @State private var layers: [Layer]
    @MainActor private static var kept: [String: CGImage] = [:]
    /// The same without its grain, at once: as the app starts Home is made behind this page, and the fine one comes late.
    @MainActor private static var rough: [String: CGImage] = [:]

    private struct Layer: Identifiable { var id = UUID(); let key: String, wash: CGImage, comes: Bool }

    init(profile: Profile) {
        self.profile = profile
        let key = Self.key(profile)
        if let wash = Self.kept[key] { _layers = State(initialValue: [Layer(key: key, wash: wash, comes: false)]); return }
        if Self.rough[key] == nil { Self.rough[key] = Self.colours(Face.picture(profile)?.cgImage, on: Color(css: profile.color).resolve(in: EnvironmentValues()), fine: false) }
        _layers = State(initialValue: Self.rough[key].map { [Layer(key: "", wash: $0, comes: false)] } ?? [])
    }

    /// Another picture or colour of the same profile is another one.
    @MainActor private static func key(_ profile: Profile) -> String { "\(profile.syncId)|\(profile.color)|\(profile.avatar?.hashValue ?? 0)|\(OwnPictures.shared.image(profile.syncId).map { ObjectIdentifier($0).hashValue } ?? 0)" }

    var body: some View {
        let key = Self.key(profile)
        ZStack {
            Color.black
            ForEach(layers) { layer in Comes(wash: layer.wash, shown: !layer.comes) { covered(by: layer.id) } }
            // Its light falls from where the face stands, and is gone at the foot. The steps between leave no edge.
            RadialGradient(stops: Self.fall, center: UnitPoint(x: 0.5, y: 0.36), startRadius: 0, endRadius: 640)
        }
        .ignoresSafeArea().accessibilityHidden(true)
        .task(id: key) {
            guard let wash = await Self.make(profile, scale), !Task.isCancelled, layers.last?.key != key else { return }
            layers.append(Layer(key: key, wash: wash, comes: true))
        }
    }

    /// Only what is wholly covered goes, and by what is seen, not by the clock: while Home is made, that runs ahead.
    private func covered(by id: UUID) { if let i = layers.firstIndex(where: { $0.id == id }) { layers.removeFirst(i) } }

    private struct Comes: View {
        let wash: CGImage
        @State var shown: Bool
        let whole: () -> Void
        var body: some View {
            Image(decorative: wash, scale: 1).resizable().interpolation(.high).opacity(shown ? 1 : 0)
                .onAppear { if !shown { withAnimation(.easeInOut(duration: 0.5), completionCriteria: .removed) { shown = true } completion: { whole() } } }
        }
    }

    /// Made once for each picture; ahead for whoever may be pressed.
    @discardableResult static func make(_ profile: Profile, _ scale: CGFloat) async -> CGImage? {
        let key = key(profile)
        if let done = kept[key] { return done }
        var face = Face.picture(profile)?.cgImage
        if face == nil, let a = profile.avatar, a.hasPrefix("http") { face = await ImageCache.shared.image(a, pixels: Art.pixels(150, scale)) }
        let picture = face, colour = Color(css: profile.color).resolve(in: EnvironmentValues())
        let wash = await Task.detached(operation: { colours(picture, on: colour) }).value
        // One whose picture didn't come is asked for again the next time.
        if let wash, face != nil || profile.avatar?.hasPrefix("http") != true { kept[key] = wash }
        return wash
    }

    /// Goes with the page, but for the one it comes back to: that one stands there from the first moment.
    static func keep(only profile: Profile?) {
        let key = profile.map(key)
        kept = kept.filter { $0.key == key }
        rough = [:]
    }

    private static let fall = (0...8).map { i in let t = Double(i) / 8; return Gradient.Stop(color: .black.opacity(0.72 * t * t * (3 - 2 * t)), location: t) }

    /// How light it may be anywhere, as WCAG measures it: white words have 8 to 1 on it, greyer ones more than 4.5.
    nonisolated static let lightest: Float = 0.075

    /// The picture on its colour, blurred till only the colours are left.
    nonisolated static func colours(_ face: CGImage?, on back: Color.Resolved, fine: Bool = true) -> CGImage? {
        let n = 24, info = CGImageAlphaInfo.noneSkipLast.rawValue
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let small = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: space, bitmapInfo: info) else { return nil }
        small.setFillColor(red: CGFloat(back.red), green: CGFloat(back.green), blue: CGFloat(back.blue), alpha: 1)
        small.fill(CGRect(x: 0, y: 0, width: n, height: n))
        small.interpolationQuality = .high
        if let face {
            let k = CGFloat(n) / CGFloat(min(face.width, face.height)), w = CGFloat(face.width) * k, h = CGFloat(face.height) * k
            small.draw(face, in: CGRect(x: (CGFloat(n) - w) / 2, y: (CGFloat(n) - h) / 2, width: w, height: h))
        }
        guard let bytes = small.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        var px = (0..<n * n).map { SIMD3<Float>(Float(bytes[$0 * 4]), Float(bytes[$0 * 4 + 1]), Float(bytes[$0 * 4 + 2])) / 255 }
        // Three times the mean of what lies around, along and across, is as good as a real blur.
        for _ in 0..<3 {
            for step in [(1, n), (n, 1)] {
                let from = px
                for i in 0..<n { for line in 0..<n {
                    var sum = SIMD3<Float>()
                    for d in -6...6 { sum += from[min(max(i + d, 0), n - 1) * step.0 + line * step.1] }
                    px[i * step.0 + line * step.1] = sum / 13
                } }
            }
        }
        // Blurred, colours turn grey: some of them comes back.
        px = px.map { p in let grey = (p * SIMD3(0.2126, 0.7152, 0.0722)).sum(); return (SIMD3(repeating: grey) + (p - grey) * 1.3).clamped(lowerBound: SIMD3(), upperBound: SIMD3(repeating: 1)) }
        let most = px.map(light).max() ?? 0, dim = most > lightest ? pow(lightest / most, 1 / 2.4) * 0.98 : 1
        guard !fine else { return large(px.map { $0 * dim }, n, space) }
        for (i, p) in px.enumerated() { for k in 0..<3 { bytes[i * 4 + k] = UInt8((p[k] * dim * 255).rounded()) } }
        return small.makeImage()
    }

    /// Drawn larger along soft curves, with a grain too fine to see: over a whole screen the steps of eight bits would show in anything this dark.
    nonisolated private static func large(_ px: [SIMD3<Float>], _ n: Int, _ space: CGColorSpace) -> CGImage? {
        let w = 180, h = 390
        guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue), let bytes = c.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        /// The four dots a place lies among, and how much of each is there (a cubic B-spline).
        func parts(_ size: Int) -> [[(at: Int, share: Float)]] {
            (0..<size).map { i in
                let at = (Float(i) + 0.5) / Float(size) * Float(n) - 0.5, t = at - at.rounded(.down), u = 1 - t
                let shares = [u * u * u, 3 * t * t * t - 6 * t * t + 4, 3 * u * u * u - 6 * u * u + 4, t * t * t].map { $0 / 6 }
                return shares.enumerated().map { (min(max(Int(at.rounded(.down)) + $0 - 1, 0), n - 1), $1) }
            }
        }
        let across = parts(w), down = parts(h)
        var wide = [SIMD3<Float>](repeating: .zero, count: w * n)
        for y in 0..<n { for x in 0..<w { for p in across[x] { wide[y * w + x] += px[y * n + p.at] * p.share } } }
        var seed: UInt32 = 1
        for y in 0..<h { for x in 0..<w {
            var sum = SIMD3<Float>()
            for p in down[y] { sum += wide[p.at * w + x] * p.share }
            for i in 0..<3 {
                seed = seed &* 1_664_525 &+ 1_013_904_223
                bytes[(y * w + x) * 4 + i] = UInt8(min(max(sum[i] * 255 + Float(seed >> 16) / 65536, 0), 255))
            }
        } }
        return c.makeImage()
    }

    /// Relative luminance.
    nonisolated static func light(_ p: SIMD3<Float>) -> Float {
        func line(_ v: Float) -> Float { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * line(p.x) + 0.7152 * line(p.y) + 0.0722 * line(p.z)
    }
}
