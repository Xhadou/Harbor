import AppKit
import HarborKit
import SwiftUI

/// The marks that come with the app: publishers' and festivals' logos, the awards', their wreath.
@MainActor
enum BundledArt {
    private static var kept: [String: NSImage] = [:]

    static func image(_ name: String) -> NSImage? {
        if let i = kept[name] { return i }
        guard let url = Bundle.main.resourceURL?.appendingPathComponent("Lists/\(name)"), let i = NSImage(contentsOf: url) else { return nil }
        i.isTemplate = false
        kept[name] = i
        return i
    }
}

/// A logo drawn in one colour, whatever its own.
struct OneColourMark: View {
    let name: String
    let width: CGFloat
    let height: CGFloat
    var colour = Color.white
    var side = Alignment.center

    var body: some View {
        if let i = BundledArt.image("logos/\(name)") {
            Image(nsImage: i).resizable().renderingMode(.template).aspectRatio(contentMode: .fit).foregroundStyle(colour).frame(width: width, height: height, alignment: side)
        }
    }
}

/// 1,518, as the language writes it.
@MainActor func counted(_ n: Int) -> String { n.formatted(.number.locale(Locale(identifier: Words.current.language))) }
@MainActor func titleCount(_ n: Int) -> String { n == 1 ? tr("{n} title", ["n": 1]) : tr("{n} titles", ["n": counted(n)]) }
@MainActor func episodeCount(_ n: Int) -> String { n == 1 ? tr("{n} episode", ["n": 1]) : tr("{n} episodes", ["n": n]) }

/// An award's own mark inside a wreath of its colour (icons/laurel.tsx).
struct LaurelMark: View {
    let award: Award
    let size: CGFloat
    /// Only a winner has one.
    var wreath = true

    var body: some View {
        ZStack {
            if wreath, let wreath = BundledArt.image("laurel.svg") {
                Image(nsImage: wreath).resizable().renderingMode(.template).foregroundStyle(Color(css: award.tint)).frame(width: size, height: size * 0.841)
            }
            if let mark = BundledArt.image("awards/\(award.logo)") {
                Image(nsImage: mark).resizable().aspectRatio(contentMode: .fit).frame(width: size * 0.44, height: size * 0.46).offset(y: -size * 0.07)
            }
        }
        .frame(width: size, height: size * 0.841)
        .accessibilityHidden(true)
    }
}

/// The logo of a ceremony for anime; the one that is black is drawn in white.
struct CeremonyLogo: View {
    let award: Award
    let width: CGFloat
    let height: CGFloat
    var alignment = Alignment.leading

    var body: some View {
        if let mark = BundledArt.image("awards/\(award.logo)") {
            Image(nsImage: mark).resizable().renderingMode(award.type == "animation_kobe" ? .template : .original).aspectRatio(contentMode: .fit)
                .foregroundStyle(Theme.ink).frame(maxWidth: width, maxHeight: height, alignment: alignment).accessibilityHidden(true)
        }
    }
}

/// Pictures side by side behind a name, dark enough to read it on.
struct TriptychTile<Mark: View>: View {
    let pictures: [String]
    let name: String
    let note: String
    let width: CGFloat
    let lit: Bool
    @ViewBuilder let mark: (CGFloat) -> Mark

    static func height(_ width: CGFloat) -> CGFloat { (width * 0.8).rounded() }

    var body: some View {
        let height = Self.height(width), n = CGFloat(max(pictures.count, 1)), part = (width / n).rounded(.up)
        ZStack(alignment: .bottomLeading) {
            HStack(spacing: 0) {
                ForEach(pictures, id: \.self) { p in CardPicture(p, width: part, height: height).frame(width: part, height: height).clipped() }
            }
            .frame(width: width, height: height, alignment: .leading)
            .opacity(0.42)
            LinearGradient(stops: [.init(color: Color(hex: 0x080A0E, alpha: 0.3), location: 0), .init(color: Color(hex: 0x080A0E, alpha: 0.5), location: 0.55), .init(color: Color(hex: 0x080A0E, alpha: 0.92), location: 1)],
                           startPoint: .top, endPoint: .bottom)
            mark(width).frame(width: width, height: height - 58).frame(maxHeight: .infinity, alignment: .top).padding(.top, 6)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white.opacity(0.95))
                Text(note).font(Typeface.small).foregroundStyle(.white.opacity(0.65))
            }
            .lineLimit(1)
            .padding(.horizontal, 16)
            .padding(.bottom, 14)
        }
        .frame(width: width, height: height)
        .background(Theme.elevated)
        .clipShape(.rect(cornerRadius: Theme.cardRadius))
        .lift(lit, width: width)
    }
}

/// A studio's or a network's tile (brand-tiles.tsx).
struct BrandTile: View {
    let brand: Brand
    var note: String?
    let width: CGFloat
    let lit: Bool

    var body: some View {
        TriptychTile(pictures: brand.pictures, name: brand.name, note: note ?? tr("{n} titles", ["n": counted(brand.count)]), width: width, lit: lit) { w in
            BrandLogo(brand: brand, width: w)
        }
    }
}

/// Its logo on white, as most of them are dark; its name where there is none.
private struct BrandLogo: View {
    let brand: Brand
    let width: CGFloat
    @State private var image: CGImage?
    @State private var none = false

    var body: some View {
        let pixels = ImageCache.bucket(300)
        let ready = image ?? brand.logo.flatMap { ImageCache.shared.cached($0, pixels: pixels) }
        ZStack {
            if let ready {
                let a = CGFloat(ready.width) / CGFloat(max(ready.height, 1)), w = min(width * 0.62, 38 * a)
                Image(decorative: ready, scale: 1).resizable().frame(width: w, height: w / a)
                    .padding(.horizontal, 14).padding(.vertical, 9)
                    .background(.white.opacity(0.94), in: .rect(cornerRadius: 11))
                    .transition(image == nil ? .identity : .opacity)
            } else if none || brand.logo == nil {
                Text(brand.name).font(.system(size: 22, weight: .semibold)).foregroundStyle(.white).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.7).padding(.horizontal, 16)
            }
        }
        .task(id: brand.logo) {
            guard let url = brand.logo, ImageCache.shared.cached(url, pixels: pixels) == nil else { return }
            let got = await ImageCache.shared.image(url, pixels: pixels)
            withAnimation(Motion.quick) { image = got; none = got == nil }
        }
    }
}

struct CanonTile: View {
    let list: CuratedList
    let width: CGFloat
    let lit: Bool

    var body: some View {
        TriptychTile(pictures: Array(list.backdrops.prefix(3)), name: Words.current.text(list.curator), note: tr("{n} titles", ["n": counted(list.count)]), width: width, lit: lit) { w in
            if let l = list.logo { OneColourMark(name: l, width: min(w * 0.7, 170), height: 60) }
        }
    }
}

struct AwardTile: View {
    let award: Award
    let width: CGFloat
    let lit: Bool

    var body: some View {
        let height = TriptychTile<EmptyView>.height(width), tint = Color(css: award.tint)
        ZStack {
            tint.mix(with: .black, by: 0.8)
            RadialGradient(colors: [tint.opacity(0.2), .clear], center: UnitPoint(x: 0.5, y: 0.34), startRadius: 0, endRadius: width * 0.6)
            VStack(spacing: 3) {
                LaurelMark(award: award, size: width * 0.5).padding(.bottom, 8)
                Text(Words.current.text(award.name)).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white.opacity(0.95))
                Text(Words.current.text(award.sub)).font(Typeface.small).foregroundStyle(.white.opacity(0.62))
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.horizontal, 12)
        }
        .frame(width: width, height: height)
        .clipShape(.rect(cornerRadius: Theme.cardRadius))
        .lift(lit, width: width)
    }
}
