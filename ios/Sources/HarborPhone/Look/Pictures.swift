import HarborKit
import ImageIO
import SwiftUI
import UIKit

/// Pictures from the web, made no larger than they are shown and kept while there is room.
actor PictureStore {
    static let shared = PictureStore()
    nonisolated(unsafe) private static let kept: NSCache<NSString, UIImage> = { let c = NSCache<NSString, UIImage>(); c.totalCostLimit = 96 << 20; return c }()
    private var coming: [String: Task<UIImage?, Never>] = [:]
    private let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.urlCache = URLCache(memoryCapacity: 8 << 20, diskCapacity: 256 << 20)
        c.requestCachePolicy = .returnCacheDataElseLoad
        c.httpMaximumConnectionsPerHost = 8
        return URLSession(configuration: c)
    }()

    nonisolated static func ready(_ url: String, _ side: Int) -> UIImage? { kept.object(forKey: "\(side)|\(url)" as NSString) }

    func picture(_ url: String, side: Int) async -> UIImage? {
        if let k = Self.ready(url, side) { return k }
        let key = "\(side)|\(url)"
        if let t = coming[key] { return await t.value }
        guard let address = URL(string: url) else { return nil }
        let session = session
        let task = Task.detached(priority: .userInitiated) { () -> UIImage? in
            guard let (data, r) = try? await session.data(from: address), (r as? HTTPURLResponse).map({ (200...299).contains($0.statusCode) }) ?? true,
                  let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
                  let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceShouldCacheImmediately: true,
                    kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: side] as CFDictionary) else { return nil }
            return UIImage(cgImage: image)
        }
        coming[key] = task
        let image = await task.value
        coming[key] = nil
        if let image { Self.kept.setObject(image, forKey: key as NSString, cost: Int(image.size.width * image.size.height) * 4) }
        return image
    }
}

/// A picture that fills its place, over the card's own grey until it has arrived.
struct Picture<Without: View>: View {
    let url: String?
    /// Asked for where the first one isn't there: the art service lacks the larger size of many titles.
    var or: String?
    /// The longer side it is shown at, in points.
    let side: CGFloat
    var fill = true
    @ViewBuilder var without: () -> Without
    @Environment(\.displayScale) private var scale
    @State private var image: UIImage?
    @State private var failed = false

    private var pixels: Int { Int((side * scale).rounded(.up)) }

    var body: some View {
        let now = image ?? [url, or].lazy.compactMap { $0 }.compactMap { PictureStore.ready($0, pixels) }.first
        ZStack {
            if let now {
                Image(uiImage: now).resizable().aspectRatio(contentMode: fill ? .fill : .fit).transition(.opacity)
            } else if failed || url == nil { without() } else { Color.clear }
        }
        .task(id: url) {
            guard let url, now == nil else { return }
            var got = await PictureStore.shared.picture(url, side: pixels)
            if got == nil, let or, or != url, !Task.isCancelled { got = await PictureStore.shared.picture(or, side: pixels) }
            guard !Task.isCancelled else { return }
            withAnimation(Motion.quick) { image = got; failed = got == nil }
        }
    }
}

extension Picture where Without == EmptyView {
    init(_ url: String?, or: String? = nil, side: CGFloat, fill: Bool = true) { self.init(url: url, or: or, side: side, fill: fill) { EmptyView() } }
}

/// A profile's picture, or its letters on its colour.
struct Face: View {
    let profile: Profile
    var size: CGFloat = 96

    var body: some View {
        ZStack {
            Circle().fill(Color(css: profile.color))
            if let a = profile.avatar, a.hasPrefix("http") {
                Picture(url: a, side: size) { letters }
            } else if let image = profile.avatar.flatMap(Self.bundled) {
                Image(uiImage: image).resizable().scaledToFill()
            } else { letters }
        }
        .frame(width: size, height: size).clipShape(Circle())
    }

    private var letters: some View { Text(profile.name.prefix(2).uppercased()).font(.system(size: size * 0.35, weight: .bold)).foregroundStyle(.white) }

    /// The pictures that come with the apps, by the address the roster keeps ("/avatars/harbor_cat_01.webp").
    private static func bundled(_ address: String) -> UIImage? {
        guard address.hasPrefix("/avatars/") || address.hasPrefix("/kids/avatars/"), !address.contains(".."),
              let file = Bundle.main.resourceURL?.appending(path: String(address.dropFirst())) else { return nil }
        return UIImage(contentsOfFile: file.path)
    }
}

extension TitleRef {
    /// The larger of the art service's two sizes, for a picture as wide as the screen.
    var wide: String? { backdrop?.replacingOccurrences(of: "/background/medium/", with: "/background/big/") }
}

/// A title by its own lettering, or in words where it has none.
struct TitleMark: View {
    let title: TitleRef
    var width: CGFloat
    var height: CGFloat = 96
    var body: some View {
        Picture(url: title.logoArt, side: width, fill: false) {
            Text(title.name).font(.system(size: 32, weight: .bold)).multilineTextAlignment(.center).lineLimit(3).minimumScaleFactor(0.6).foregroundStyle(Theme.ink)
        }
        .frame(maxWidth: width).frame(height: height, alignment: .bottom)
        .shadow(color: .black.opacity(0.5), radius: 10, y: 2)
        .accessibilityElement().accessibilityLabel(title.name).accessibilityAddTraits(.isHeader)
    }
}
