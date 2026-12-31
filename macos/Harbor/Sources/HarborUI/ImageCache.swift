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
        c.totalCostLimit = ImageCache.cardRoom(ProcessInfo.processInfo.physicalMemory)
        return c
    }()
    /// For the cards' pictures, so that a page come back to has them at once: some 160 posters, fewer on a Mac with 8 GB.
    static func cardRoom(_ memory: UInt64) -> Int {
        #if os(macOS)
        (memory > 8 << 30 ? 160 : 120) * 1024 * 1024
        #else
        40 * 1024 * 1024
        #endif
    }
    private let inflight = Locked<[String: Task<CGImage?, Never>]>([:])
    private let making = Locked<[String: Task<Surface?, Never>]>([:])
    private let folder: URL
    private let session: URLSession
    /// Addresses whose host said that nothing is there. Whatever else kept a picture from coming is worth another try.
    private let lost = Locked<Set<String>>([])
    func isLost(_ url: String) -> Bool { lost.withLock { $0.contains(url) } }
    /// Hosts whose pictures are fetched another way: a home server wants a sign-in with it.
    let doors = Locked<[String: @Sendable (String) async -> Data?]>([:])

    init(folder: URL = AppPaths.caches.appendingPathComponent("images", isDirectory: true)) {
        self.folder = folder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let config = URLSessionConfiguration.default
        config.urlCache = nil
        config.httpMaximumConnectionsPerHost = 6
        config.timeoutIntervalForRequest = 20
        session = .counted(config)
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

    /// Its file is here: it only has to be decoded.
    func keeps(_ url: String) -> Bool { FileManager.default.fileExists(atPath: file(url).path(percentEncoded: false)) }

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
            else if let (body, response) = try? await RequestLog.shared.timing(url, kind: "img", picture: true, { try await session.data(from: remote) }) {
                let status = (response as? HTTPURLResponse)?.statusCode ?? 200
                if (200...299).contains(status) { fetched = body } else if status == 404 || status == 410 { lost.withLock { _ = $0.insert(url) } }
            }
            if fetched == nil, let spare = TitleService.shared.art(for: url).flatMap(URL.init), let (body, response) = try? await session.data(from: spare), (response as? HTTPURLResponse)?.statusCode == 200 {
                fetched = body
                lost.withLock { _ = $0.remove(url) }
            }
            guard let body = fetched, !body.isEmpty else { return nil }
            try? body.write(to: path, options: .atomic)
            data = body
        }
        guard let data, let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        if CGImageSourceGetCount(source) == 0, let drawn = System.drawing(data, pixels: pixels) { return drawn }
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
