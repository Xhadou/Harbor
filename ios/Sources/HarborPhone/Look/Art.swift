import CoreImage
import HarborKit
import SwiftUI

/// A picture from the web that fills its place, over the page's grey until it is there. Decoded at the size it is
/// shown at, off the main thread (ImageCache); one that is in memory is there in the first frame.
struct Art: View {
    let url: String?
    /// Asked for where the first leads to nothing.
    var or: String?
    /// The same picture as a smaller file, shown until this one is there.
    var first: String?
    /// Another picture of the same, that of the card the page grows out of: shown until then where it is in memory.
    var before: String?
    /// Only that smaller file is fetched for now.
    var waits = false
    /// The longer side it is shown at, in points.
    let side: CGFloat
    /// The part that stays where the picture is taller or wider than its place.
    var keeps = Alignment.center
    /// In the picture's place where there is none.
    var without: String?
    /// Its lower edge goes over into a soft band of its own colours, for a line of words.
    var melts = false
    @Environment(\.displayScale) private var scale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var got: Got?
    @State private var early: Got?
    /// The address `held` was already asked for.
    @State private var asked: String?
    /// The address that couldn't be had.
    @State private var failed: String?
    private var missing: Bool { failed != nil && failed == url }
    @State private var tries = 0

    private struct Ask: Equatable { let url: String?, waits: Bool, tries: Int }
    private struct Got { let url: String; let image: CGImage; var band: CGImage? }
    private var pixels: Int { Self.pixels(side, scale) }
    /// What a picture of this size is kept as: asked for ahead at another one, it would be decoded twice.
    static func pixels(_ side: CGFloat, _ scale: CGFloat) -> Int { ImageCache.bucket(min(side * scale, 2560)) }
    private var here: Got? {
        if let got, got.url == url || got.url == or { return got }
        return [url, or].lazy.compactMap { $0 }.compactMap(kept).first
    }
    private func kept(_ address: String) -> Got? {
        ImageCache.shared.cached(address, pixels: pixels).map { Got(url: address, image: $0, band: melts ? SoftBand.cached(address) : nil) }
    }
    /// What there is in memory of it at any size: a page that grows out of a card has its picture from the first frame.
    /// That is up to 40 questions for each address, so it is looked up once, not with every drawing while it isn't there.
    private var held: Got? {
        url == nil ? nil : own.lazy.compactMap { a in Self.largest(a).map { Got(url: a, image: $0) } }.first
    }
    /// Not `or`: one picture doesn't turn into the other before anybody's eyes.
    private var own: [String] { [first, url, before].compactMap { $0 } }
    static func largest(_ address: String) -> CGImage? {
        stride(from: 2560, to: 0, by: -64).lazy.compactMap { ImageCache.shared.cached(address, pixels: $0) }.first
    }
    private func isOurs(_ g: Got?) -> Bool { g.map { own.contains($0.url) } ?? false }
    /// This very picture at another size, not that of the card.
    private func isThere(_ g: Got?) -> Bool { g.map { $0.url == first || $0.url == url } ?? false }

    var body: some View {
        let here = here, early = isOurs(early) ? early : here == nil && asked != url ? held : nil
        Theme.surface
            .overlay(alignment: keeps) {
                // Under the sharp one, which fades in over it.
                if let early { Image(decorative: early.image, scale: 1).resizable().scaledToFill().transition(.asymmetric(insertion: .opacity, removal: .identity)) }
                if let here { Image(decorative: here.image, scale: 1).resizable().scaledToFill().transition(.opacity) }
                else if early == nil, missing || url == nil, let without {
                    Text(without).font(.footnote.weight(.semibold)).foregroundStyle(Theme.inkMuted).multilineTextAlignment(.center).minimumScaleFactor(0.7).padding(10)
                        .frame(maxWidth: .infinity, maxHeight: .infinity).transition(.opacity)
                }
            }
            .overlay { if melts, let band = here?.band { Image(decorative: band, scale: 1).resizable().interpolation(.high).transition(.opacity) } }
            .clipped()
            .accessibilityHidden(true)
            .task(id: Ask(url: url, waits: waits, tries: tries)) { await fetch(early) }
            .asksAgain(missing) { tries += 1 }
    }

    /// A picture beside the one in front is fetched as large as it is drawn over Wi-Fi only.
    static func waits(beside: Bool, _ net: DownloadNet.Way) -> Bool { beside && net == .mobile }

    /// `held`: what was drawn before it began.
    private func fetch(_ held: Got?) async {
        guard let url, got == nil || got?.url != url && got?.url != or else { return early = nil }
        asked = url
        // Kept from here on: memory may let go of it, and the sharp one needs it below itself.
        if !isOurs(early) { early = held }
        if waits, let first, first != url, kept(url) == nil {
            await quick(first)
            if !isThere(early), !Task.isCancelled { fails(url) }
            return
        }
        let small = first.flatMap { f in f == url ? nil : Task { await quick(f) } }
        defer { small?.cancel() }
        for address in [url, or].compactMap({ $0 }) {
            // It may have come between drawing and asking, and the cache may let go of it later: held here, it is drawn and stays.
            if var k = kept(address) {
                (got, early, failed) = (k, nil, nil)
                if melts, k.band == nil { k.band = await SoftBand.of(k.image, at: address); withAnimation(Motion.quick) { got = k } }
                return
            }
            let image = ImageCache.shared.isLost(address) ? nil : await ImageCache.shared.image(address, pixels: pixels)
            let band = if melts, let image { await SoftBand.of(image, at: address) } else { nil as CGImage? }
            guard !Task.isCancelled else { return }
            if image == nil, address == url {
                await small?.value
                guard !Task.isCancelled else { return }
                // It is there after all, only not as large: that does till this one can be had.
                guard !isThere(early) else { return fails(url) }
                if ImageCache.shared.isLost(address) { Portraits.shared.gone(first ?? address) }
            }
            if let image {
                // The early one is megabytes large, and goes once it is covered.
                return withAnimation(Motion.pick(.easeOut(duration: 0.25), reduce: reduceMotion)) { got = Got(url: address, image: image, band: band); failed = nil } completion: { if got?.url == address { early = nil } }
            }
        }
        fails(url)
    }

    private func fails(_ url: String) {
        withAnimation(Motion.quick) { failed = url }
        if [url, or].contains(where: { $0.map { !ImageCache.shared.isLost($0) } ?? false }) { PicturesAgain.shared.failed() }
    }

    private func quick(_ address: String) async {
        let size = ImageCache.bucket(min(side * scale, 1280))
        // About as large already.
        if let early, early.url == address, max(early.image.width, early.image.height) * 5 >= size * 4 { return }
        guard let image = await ImageCache.shared.image(address, pixels: size), !Task.isCancelled, got?.url != url else { return }
        withAnimation(Motion.pick(.easeOut(duration: 0.25), reduce: reduceMotion)) { early = Got(url: address, image: image) }
    }
}

/// TMDB's file of a lying picture for a place `pixels` wide: it keeps none between 1280 and the picture as it was sent in.
/// Any other address is as large as it comes.
func sharpBackdrop(_ url: String?, _ pixels: CGFloat) -> String? { pixels > 1280 * 1.1 ? tmdbSize(url, "original") : tmdbSize(url, "w1280") }

/// The foot of a card's picture, blurred and dimmed in its own colours, over nothing at its upper edge. Made once as a small picture:
/// a blur the system makes anew for each frame of a scrolling row isn't free.
enum SoftBand {
    private final class Box: @unchecked Sendable { let image: CGImage; init(_ i: CGImage) { image = i } }
    // NSCache and CIContext are thread-safe.
    nonisolated(unsafe) private static let made: NSCache<NSString, Box> = { let c = NSCache<NSString, Box>(); c.countLimit = 120; return c }()
    nonisolated(unsafe) private static let context = CIContext(options: [.cacheIntermediates: false])

    static func cached(_ url: String) -> CGImage? { made.object(forKey: url as NSString)?.image }

    static func of(_ image: CGImage, at url: String) async -> CGImage? {
        if let c = cached(url) { return c }
        let band = await Task.detached(priority: .userInitiated) { make(image) }.value
        if let band { made.setObject(Box(band), forKey: url as NSString) }
        return band
    }

    /// As wide and high as a card (`CardSize.again`), filled as the card is.
    nonisolated static func make(_ image: CGImage, size: CGSize = CGSize(width: 180, height: 126)) -> CGImage? {
        let from = CIImage(cgImage: image), by = max(size.width / from.extent.width, size.height / from.extent.height), room = CGRect(origin: .zero, size: size)
        let small = from.transformed(by: CGAffineTransform(scaleX: by, y: by)).transformed(by: CGAffineTransform(translationX: (size.width - from.extent.width * by) / 2, y: (size.height - from.extent.height * by) / 2))
        let blurred = small.cropped(to: room).clampedToExtent().applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: 3])
        // Dimmed by one measure, so its colours stay, and only as far as white words need: a picture that is dark there is left nearly as it is.
        let foot = blurred.cropped(to: CGRect(x: 0, y: 0, width: size.width, height: size.height * 0.22))
        let level = max(light(foot, "CIAreaAverage") * 1.2, light(foot, "CIAreaMaximum") * 0.8), dim = min(0.86, 0.4 / min(1, max(level, 0.01)))
        func grey(_ g: Double) -> CIColor { CIColor(red: g, green: g, blue: g) }
        func rise(_ from: Double, _ low: CIColor, _ to: Double, _ high: CIColor) -> CIImage? {
            CIFilter(name: "CISmoothLinearGradient", parameters: ["inputPoint0": CIVector(x: 0, y: size.height * from), "inputColor0": low, "inputPoint1": CIVector(x: 0, y: size.height * to), "inputColor1": high])?.outputImage
        }
        // Clear above the line of words, whole only behind it.
        guard let shade = rise(0, grey(dim * 0.94), 0.2, grey(dim)), let ramp = rise(0.1, .white, 0.34, .clear) else { return nil }
        let soft = blurred.applyingFilter("CIMultiplyCompositing", parameters: [kCIInputBackgroundImageKey: shade])
        let out = soft.applyingFilter("CIBlendWithAlphaMask", parameters: [kCIInputBackgroundImageKey: CIImage.empty(), kCIInputMaskImageKey: ramp]).cropped(to: room)
        return context.createCGImage(out, from: room)
    }

    /// How light a picture is, 0 to 1: its lightest spot, or all of it.
    nonisolated private static func light(_ image: CIImage, _ measure: String) -> Double {
        let spot = image.applyingFilter(measure, parameters: [kCIInputExtentKey: CIVector(cgRect: image.extent)])
        var px = [UInt8](repeating: 0, count: 4)
        context.render(spot, toBitmap: &px, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
        return (0.3 * Double(px[0]) + 0.59 * Double(px[1]) + 0.11 * Double(px[2])) / 255
    }
}

/// A title in its own lettering, or in type where it has none. Black lettering is drawn white: the page is dark.
struct TitleMark: View {
    let name: String
    let logo: String?
    var width: CGFloat = 260
    var height: CGFloat = 92
    var font = Font.largeTitle.bold()
    var side = Alignment.bottom
    @Environment(\.displayScale) private var scale
    @State private var got: Got?
    /// The lettering that couldn't be had.
    @State private var none: String?
    @State private var tries = 0
    /// Its file is here and is only being read, which takes longer than thought.
    @State private var slow: String?

    private struct Got { let name: String; let logo: String; let image: CGImage }

    init(_ t: TitleRef, logo: String? = nil, width: CGFloat = 260, height: CGFloat = 92, font: Font = .largeTitle.bold(), side: Alignment = .bottom) {
        name = t.name; self.logo = logo ?? t.logoArt; self.width = width; self.height = height; self.font = font; self.side = side
    }

    private var pixels: Int { ImageCache.bucket(width * scale) }

    var body: some View {
        // A better one of the same title takes the place of the one that is there, once it has come.
        let here = got.flatMap { $0.name == name ? $0 : nil } ?? logo.flatMap { l in ImageCache.shared.cached(l, pixels: pixels).map { Got(name: name, logo: l, image: $0) } }
        ZStack(alignment: side) {
            if let here {
                Image(decorative: here.image, scale: 1).resizable().renderingMode(LogoTone.isBlack(here.image, at: here.logo) ? .template : .original)
                    .scaledToFit().foregroundStyle(Theme.ink).shadow(color: .black.opacity(0.35), radius: 10, y: 3).transition(.opacity)
            } else if logo.map({ $0 == none || $0 == slow || !ImageCache.shared.keeps($0) }) ?? true {
                // The name is never waited for.
                Text(name).font(font).multilineTextAlignment(.center).lineLimit(3).minimumScaleFactor(0.6).foregroundStyle(Theme.ink)
                    .shadow(color: .black.opacity(0.35), radius: 10, y: 3).transition(.opacity)
            }
        }
        .frame(maxWidth: width).frame(height: height, alignment: side)
        .accessibilityElement(children: .ignore).accessibilityLabel(name).accessibilityAddTraits(.isHeader)
        .asksAgain(none != nil && none == logo) { tries += 1 }
        .task(id: [name, logo, "\(tries)"]) {
            guard let logo, got?.name != name || got?.logo != logo else { return }
            let name = name
            if let image = ImageCache.shared.cached(logo, pixels: pixels) { got = Got(name: name, logo: logo, image: image); return }
            let late = Task { if (try? await Task.sleep(for: .milliseconds(150))) != nil { withAnimation(Motion.quick) { slow = logo } } }
            let image = ImageCache.shared.isLost(logo) ? nil : await ImageCache.shared.image(logo, pixels: pixels)
            late.cancel()
            guard !Task.isCancelled else { return }
            withAnimation(Motion.quick) { if let image { got = Got(name: name, logo: logo, image: image) } else { none = logo } }
            if image == nil, !ImageCache.shared.isLost(logo) { PicturesAgain.shared.failed() }
        }
    }
}
