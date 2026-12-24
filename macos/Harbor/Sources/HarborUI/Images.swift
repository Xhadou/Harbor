import CryptoKit
import HarborKit
import ImageIO
import IOSurface
import SwiftUI

/// Artwork: fetched once to a disk cache, decoded off the main thread at the size it is shown,
/// and kept decoded in memory in front of that. Asking twice for the same picture waits on one fetch.
// NSCache is thread-safe; everything else here is behind a lock or immutable.
public final class ImageCache: @unchecked Sendable {
    public static let shared = ImageCache()

    private final class Box: @unchecked Sendable {
        let image: CGImage
        init(_ image: CGImage) { self.image = image }
    }

    /// A picture as the window server takes it. Given a `CGImage` it makes a copy of its own, on the
    /// main thread and for as long as the picture is shown.
    final class Surface: @unchecked Sendable {
        let contents: IOSurface
        let width: Int
        let height: Int

        init?(_ image: CGImage) {
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let s = IOSurface(properties: [.width: image.width, .height: image.height, .bytesPerElement: 4, .pixelFormat: kCVPixelFormatType_32BGRA]) else { return nil }
            s.lock(options: [], seed: nil)
            defer { s.unlock(options: [], seed: nil) }
            guard let c = CGContext(data: s.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: s.bytesPerRow, space: space,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
            c.setBlendMode(.copy)
            c.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            if let plist = space.copyPropertyList() { IOSurfaceSetValue(s, kIOSurfaceColorSpace, plist) }
            (contents, width, height) = (s, image.width, image.height)
        }
    }

    private let memory: NSCache<NSString, Box> = {
        let c = NSCache<NSString, Box>()
        c.totalCostLimit = 48 * 1024 * 1024
        return c
    }()
    private let surfaces: NSCache<NSString, Surface> = {
        let c = NSCache<NSString, Surface>()
        c.totalCostLimit = 40 * 1024 * 1024
        return c
    }()
    private let inflight = Locked<[String: Task<CGImage?, Never>]>([:])
    private let making = Locked<[String: Task<Surface?, Never>]>([:])
    private let folder: URL
    private let session: URLSession
    /// Hosts whose pictures are fetched another way: a home server wants a sign-in with it.
    let doors = Locked<[String: @Sendable (String) async -> Data?]>([:])

    init(folder: URL = AppPaths.caches.appendingPathComponent("images", isDirectory: true)) {
        self.folder = folder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let config = URLSessionConfiguration.default
        config.urlCache = nil
        config.httpMaximumConnectionsPerHost = 6
        config.timeoutIntervalForRequest = 20
        session = URLSession(configuration: config)
    }

    /// `HARBOR_DEV_PICTURES` has a test ask a stand-in for pictures too, as `HARBOR_DEV_OUTSIDE` does for everything else.
    private static let standIn = HarborEnvironment.current["HARBOR_DEV_PICTURES"].flatMap { $0.isEmpty ? nil : $0 }
    private static func address(_ url: String) -> String {
        guard let standIn, url.hasPrefix("https://") else { return DevTmdb.address(url) }
        return standIn + "/" + url.dropFirst(8)
    }

    /// Pictures are decoded at their shown size rounded up to 64 px, so near sizes share one.
    static func bucket(_ pixels: CGFloat) -> Int { max(64, Int((pixels / 64).rounded(.up)) * 64) }

    static func key(_ url: String, _ pixels: Int) -> String { "\(pixels)@\(url)" }

    /// Already decoded at this size: shown in the same frame, without a fade.
    public func cached(_ url: String, pixels: Int) -> CGImage? { memory.object(forKey: Self.key(url, pixels) as NSString)?.image }

    /// Decoded at this size or, failing that, at the nearest one there is.
    func nearest(_ url: String, pixels: Int) -> CGImage? {
        Self.sizes(pixels).lazy.compactMap { self.cached(url, pixels: $0) }.first
    }

    /// This size, then the ones next to it, nearest first.
    private static func sizes(_ pixels: Int) -> [Int] { (0...12).flatMap { Array(Set([pixels + $0 * 64, pixels - $0 * 64])) }.filter { $0 > 0 } }

    public func image(_ url: String, pixels: Int) async -> CGImage? {
        let key = Self.key(url, pixels)
        if let hit = memory.object(forKey: key as NSString) { return hit.image }
        let task: Task<CGImage?, Never> = inflight.withLock { all in
            if let t = all[key] { return t }
            let t = Task.detached(priority: .userInitiated) { [self] in await load(url, pixels: pixels) }
            all[key] = t
            return t
        }
        let image = await task.value
        inflight.withLock { $0[key] = nil }
        if let image { memory.setObject(Box(image), forKey: key as NSString, cost: image.width * image.height * 4) }
        return image
    }

    /// The same for a card's picture.
    func cachedSurface(_ url: String, pixels: Int) -> Surface? { surfaces.object(forKey: Self.key(url, pixels) as NSString) }

    func nearestSurface(_ url: String, pixels: Int) -> Surface? { Self.sizes(pixels).lazy.compactMap { self.cachedSurface(url, pixels: $0) }.first }

    func surface(_ url: String, pixels: Int) async -> Surface? {
        let key = Self.key(url, pixels)
        if let hit = surfaces.object(forKey: key as NSString) { return hit }
        let task: Task<Surface?, Never> = making.withLock { all in
            if let t = all[key] { return t }
            let t = Task.detached(priority: .userInitiated) { [self] in await load(url, pixels: pixels).flatMap(Surface.init) }
            all[key] = t
            return t
        }
        let made = await task.value
        making.withLock { $0[key] = nil }
        if let made { surfaces.setObject(made, forKey: key as NSString, cost: made.width * made.height * 4) }
        return made
    }

    /// Fetches and decodes ahead of time, at low priority: the next row before it scrolls in.
    public func prefetch(_ urls: [String], pixels: Int) {
        for url in urls where cached(url, pixels: pixels) == nil {
            Task.detached(priority: .utility) { [self] in _ = await image(url, pixels: pixels) }
        }
    }

    private func file(_ url: String) -> URL {
        let name = SHA256.hash(data: Data(url.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
        return folder.appendingPathComponent(name)
    }

    /// The picture's file as it came, for a copy of it to be kept.
    func file(of url: String) async -> Data? {
        if url.hasPrefix("data:") { return url.range(of: ";base64,").flatMap { Data(base64Encoded: String(url[$0.upperBound...])) } }
        guard let from = URL(string: Self.address(url)) else { return nil }
        if from.isFileURL { return try? Data(contentsOf: from) }
        if let door = doors.withLock({ all in all.first { url.hasPrefix($0.key) }?.value }) { return await door(url) }
        guard let (body, response) = try? await session.data(from: from), (response as? HTTPURLResponse).map({ (200...299).contains($0.statusCode) }) ?? true, !body.isEmpty else { return nil }
        return body
    }

    private func load(_ url: String, pixels: Int) async -> CGImage? {
        // A picture its owner chose from a file is its own address: nothing to fetch, nothing to keep twice.
        let own = url.hasPrefix("data:") ? url.range(of: ";base64,").flatMap { Data(base64Encoded: String(url[$0.upperBound...])) } : nil
        if own == nil, url.hasPrefix("data:") { return nil }
        let path = file(url)
        // One on this Mac is read where it is, and isn't kept twice.
        var data = own ?? (url.hasPrefix("file:") ? URL(string: url).flatMap { try? Data(contentsOf: $0) } : try? Data(contentsOf: path))
        if data == nil, url.hasPrefix("file:") { return nil }
        if data == nil, let remote = URL(string: Self.address(url)) {
            var fetched: Data?
            if let door = doors.withLock({ all in all.first { url.hasPrefix($0.key) }?.value }) { fetched = await door(url) }
            else if let (body, response) = try? await RequestLog.shared.timing(url, kind: "img", picture: true, { try await session.data(from: remote) }), (response as? HTTPURLResponse).map({ (200...299).contains($0.statusCode) }) ?? true { fetched = body }
            guard let body = fetched, !body.isEmpty else { return nil }
            try? body.write(to: path, options: .atomic)
            data = body
        }
        guard let data, let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        if CGImageSourceGetCount(source) == 0, let drawn = Self.drawn(data, pixels: pixels) { return drawn }
        // What isn't a picture (a server's error page) isn't kept as one.
        guard CGImageSourceGetCount(source) > 0 else { if !url.hasPrefix("file:") { try? FileManager.default.removeItem(at: path) }; return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: pixels,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    /// A drawing (SVG), which ImageIO doesn't read: some marks are only published as one.
    private static func drawn(_ data: Data, pixels: Int) -> CGImage? {
        guard data.count < 2_000_000, data.prefix(2048).range(of: Data("<svg".utf8)) != nil, let i = NSImage(data: data), i.size.width > 0, i.size.height > 0 else { return nil }
        let k = CGFloat(pixels) / max(i.size.width, i.size.height)
        var frame = CGRect(x: 0, y: 0, width: (i.size.width * k).rounded(.up), height: (i.size.height * k).rounded(.up))
        guard let c = CGContext(data: nil, width: Int(frame.width), height: Int(frame.height), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let image = i.cgImage(forProposedRect: &frame, context: NSGraphicsContext(cgContext: c, flipped: false), hints: nil) else { return nil }
        c.draw(image, in: frame)
        return c.makeImage()
    }

    static let most = 400_000_000

    /// Drops the oldest files past `limit` bytes; run once at launch, off the main thread.
    func trimDisk(limit: Int = most) {
        let keys: [URLResourceKey] = [.contentAccessDateKey, .totalFileAllocatedSizeKey]
        guard let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys) else { return }
        var entries = files.compactMap { url -> (URL, Date, Int)? in
            guard let v = try? url.resourceValues(forKeys: Set(keys)) else { return nil }
            return (url, v.contentAccessDate ?? .distantPast, v.totalFileAllocatedSize ?? 0)
        }
        var total = entries.reduce(0) { $0 + $1.2 }
        if total <= limit { return }
        entries.sort { $0.1 < $1.1 }
        for (url, _, size) in entries where total > limit {
            try? FileManager.default.removeItem(at: url)
            total -= size
        }
    }
}

/// A remote picture filling its frame. One already in memory shows at once; one that has to load
/// fades in over `placeholder`.
public struct RemoteImage: View {
    let url: String?
    let pixels: Int
    var contentMode: ContentMode = .fill
    /// Takes the picture at whatever size it is in memory: for one that must be there at once.
    var atOnce = false
    /// Told once a picture is there.
    var arrived: (() -> Void)?
    @State private var loaded: Loaded?

    /// Held by the view for as long as it is shown: the memory cache may drop it at any time.
    private struct Loaded {
        let url: String
        let image: CGImage
        let fetched: Bool
    }
    @Environment(\.displayScale) private var scale
    @Environment(\.artLive) private var live

    /// `width` and `height` in points: the picture is decoded for the larger side at this screen's scale.
    public init(_ url: String?, width: CGFloat, height: CGFloat, contentMode: ContentMode = .fill, atOnce: Bool = false, arrived: (() -> Void)? = nil) {
        self.url = url
        self.arrived = arrived
        pixels = ImageCache.bucket(max(width, height) * 2)
        self.contentMode = contentMode
        self.atOnce = atOnce
    }

    public var body: some View {
        let ready = !live ? nil : loaded?.image ?? url.flatMap { atOnce ? ImageCache.shared.nearest($0, pixels: pixels) : ImageCache.shared.cached($0, pixels: pixels) }
        ZStack {
            if let ready {
                Image(decorative: ready, scale: 1)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
                    // Fades in only when it had to be fetched; a picture already here is just there.
                    .transition(loaded?.fetched != true ? .identity : .opacity.animation(.easeOut(duration: 0.25)))
            }
        }
        .task(id: live ? url : nil) {
            guard live else { loaded = nil; return }
            guard let url, loaded?.url != url else { return }
            if let here = atOnce ? ImageCache.shared.nearest(url, pixels: pixels) : ImageCache.shared.cached(url, pixels: pixels) {
                loaded = Loaded(url: url, image: here, fetched: false)
                arrived?()
                return
            }
            // The old picture stays until the new one is here.
            guard let image = await ImageCache.shared.image(url, pixels: pixels), !Task.isCancelled else { return }
            loaded = Loaded(url: url, image: image, fetched: true)
            arrived?()
        }
    }
}

extension EnvironmentValues {
    /// False far from what is on screen: pictures there are let go of until they are near again.
    @Entry var artLive = true
}

/// Where this app keeps its files: its own, never the released app's.
public enum AppPaths {
    /// The build's own id, which its settings, cache and Keychain items go by.
    public static let bundleId = Bundle.main.bundleIdentifier.flatMap { $0.hasPrefix("app.harbor.") ? $0 : nil } ?? "app.harbor.mac.native"

    public static var caches: URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent(bundleId, isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }
}
