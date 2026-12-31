import CryptoKit
import Foundation

/// Loads playlists and guides and keeps them: in memory while the app runs, sealed on disk between runs
/// (store.ts, epg-store.ts, ingest/load.ts).
public actor LiveLibrary {
    public static let playlistFreshMs = 6 * 3600 * 1000
    static let guideFreshMs = 3600 * 1000, guideOnDiskMs = 12 * 3600 * 1000
    /// What is kept of a guide around now: what the time grid shows, and room for guides in another zone.
    static let guideBefore = 26 * 3600 * 1000, guideAfter = 62 * 3600 * 1000

    private let transport: LiveTransport
    private let files: SealedFiles
    private let guides: URL
    private let now: @Sendable () -> Int
    private var playlists: [String: (signature: String, playlist: LivePlaylist)] = [:]
    private var loading: [String: (signature: String, task: Task<(LivePlaylist, PlaylistSource), Error>)] = [:]
    private var guide: [String: (key: String, index: GuideIndex)] = [:]
    private var guideLoading: [String: (key: String, task: Task<GuideIndex, Error>)] = [:]
    private var vod: [String: (signature: String, library: VodLibrary)] = [:]

    /// `guides`: a folder for guides, which hold nothing secret.
    public init(transport: LiveTransport = URLSessionLive(), files: SealedFiles, guides: URL, now: @escaping @Sendable () -> Int = nowMs) {
        self.transport = transport; self.files = files; self.guides = guides; self.now = now
        try? FileManager.default.createDirectory(at: guides, withIntermediateDirectories: true)
    }

    // MARK: Playlists

    /// The playlist as last loaded, however old; nil when it never was or its address changed since.
    public func kept(_ s: PlaylistSource) async -> LivePlaylist? {
        if let p = playlists[s.id] { return p.signature == s.signature ? p.playlist : nil }
        let files = files, signature = s.signature, id = s.id
        guard let p = await Task.detached(operation: { files.read("playlist:\(id)").flatMap { ChannelPack.read($0, signature: signature) } }).value else { return nil }
        if playlists[s.id] == nil { playlists[s.id] = (signature, p) }
        return playlists[s.id]?.playlist
    }

    public func isFresh(_ p: LivePlaylist) -> Bool { now() - p.fetchedAt < Self.playlistFreshMs }

    /// Fetches it, and says what was learnt about it on the way (its guide).
    public func fetch(_ s: PlaylistSource, container: Xtream.Container) async throws -> (LivePlaylist, PlaylistSource) {
        let signature = s.signature
        if let l = loading[s.id], l.signature == signature { return try await l.task.value }
        loading[s.id]?.task.cancel()
        let transport = transport, now = now, files = files
        let text = s.isLocal ? files.read("text:\(s.id)") : nil
        let task = Task.detached(priority: .userInitiated) {
            let made = try await Self.load(s, text: text, container: container, transport: transport, now: now)
            files.write(ChannelPack.write(made.0, signature: made.1.signature), "playlist:\(s.id)")
            return made
        }
        loading[s.id] = (signature, task)
        defer { if loading[s.id]?.signature == signature { loading[s.id] = nil } }
        let (p, found) = try await task.value
        // Removed or changed meanwhile.
        guard loading[s.id]?.signature == signature else { files.remove("playlist:\(s.id)"); throw CancellationError() }
        playlists[s.id] = (found.signature, p)
        return (p, found)
    }

    static func load(_ s: PlaylistSource, text: Data?, container: Xtream.Container, transport: LiveTransport, now: @Sendable () -> Int) async throws -> (LivePlaylist, PlaylistSource) {
        if s.isLocal {
            guard let text else { throw LiveFailure("Playlist source has no URL.") }
            return try shaped(s, [UInt8](text), base: nil, now: now())
        }
        switch ProviderShape(s) {
        case .invalid(let why): throw LiveFailure(why)
        case .guide: return (LivePlaylist(s, channels: [], now: now()), s)
        case .xtream(let creds): return (LivePlaylist(s, channels: try await Xtream(creds, transport: transport).channels(baseId: s.id, container: container), now: now()), s)
        case .m3u(let url, let middleware):
            let accept = "audio/x-mpegurl, application/x-mpegURL, application/octet-stream, */*"
            let text = try await transport.bytes(url, accept: accept)
            if text.isEmpty { throw LiveFailure("Playlist server returned an empty body") }
            if M3U.isPlaylist(text) { return try shaped(s, text, base: url, now: now()) }
            if middleware, let origin = WebURL(url)?.origin {
                for path in ["/iptv/m3u", "/m3u", "/playlist.m3u", "/get.php?type=m3u_plus"] where origin + path != url {
                    try Task.checkCancellation()
                    if let found = try? await transport.bytes(origin + path, accept: accept), M3U.isPlaylist(found) { return try shaped(s, found, base: origin + path, now: now()) }
                }
            }
            let start = String(decoding: text.prefix(480), as: UTF8.self).prefix(120).split(whereSeparator: \.isWhitespace).joined(separator: " ")
            throw LiveFailure("Server response was not an M3U playlist. Got: \(start.isEmpty ? "(empty)" : start)")
        }
    }

    private static func shaped(_ s: PlaylistSource, _ text: [UInt8], base: String?, now: Int) throws -> (LivePlaylist, PlaylistSource) {
        let channels = M3U.parse(text, baseId: s.id)
        if channels.isEmpty { throw LiveFailure("Playlist parsed but contained no channels.") }
        let found = s.discovered(epgUrl: s.epgUrl == nil ? M3U.headerGuideUrls(text, base: base).first : nil)
        return (LivePlaylist(found, channels: channels, now: now), found)
    }

    /// Takes in a playlist file; nothing of the file's place is kept.
    public func adopt(_ s: PlaylistSource, text: Data) throws -> LivePlaylist {
        guard text.count <= 80 << 20 else { throw LiveFailure("Playlist response exceeds the 80 MB limit.") }
        guard M3U.isPlaylist([UInt8](text.prefix(4096))) else { throw LiveFailure("Server response was not an M3U playlist. Got: \(text.isEmpty ? "(empty)" : "…")") }
        let (p, found) = try Self.shaped(s, [UInt8](text), base: nil, now: now())
        guard files.write(text, "text:\(s.id)") else { throw LiveFailure("Couldn't save the playlist. Free up storage space in Settings and try again.") }
        files.write(ChannelPack.write(p, signature: found.signature), "playlist:\(s.id)")
        playlists[s.id] = (found.signature, p)
        return p
    }

    // MARK: Guides

    private func guideFile(_ id: String) -> URL { guides.appendingPathComponent(SHA256.hash(data: Data(id.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()) }
    private static func guideKey(_ urls: [String]) -> String { SHA256.hash(data: Data(urls.joined(separator: "|").utf8)).map { String(format: "%02x", $0) }.joined() }

    /// The guide as last loaded, from memory or disk.
    public func keptGuide(_ id: String, urls: [String]) async -> GuideIndex? {
        let key = Self.guideKey(urls)
        if let g = guide[id] { return g.key == key ? g.index : nil }
        let file = guideFile(id), oldest = now() - Self.guideOnDiskMs
        guard let g = await Task.detached(operation: { GuideIndex.read(file, signature: key) }).value, g.readAt > oldest, !g.isEmpty else { return nil }
        if guide[id] == nil { guide[id] = (key, g) }
        return guide[id]?.index
    }

    public func isFresh(_ g: GuideIndex) -> Bool { now() - g.fetchedAt < Self.guideFreshMs }

    /// Tries each address in turn. `progress` hears of the guide while a long one is still arriving.
    public func fetchGuide(_ id: String, urls: [String], progress: (@Sendable (GuideIndex) -> Void)? = nil) async throws -> GuideIndex {
        let key = Self.guideKey(urls)
        if let l = guideLoading[id], l.key == key { return try await l.task.value }
        guideLoading[id]?.task.cancel()
        let transport = transport, now = now, file = guideFile(id)
        let task = Task.detached(priority: .utility) {
            let g = try await Self.loadGuide(urls, transport: transport, now: now, kept: GuideIndex.read(file, signature: key), progress: progress)
            // Read back from its file, so that what is held is only what is looked at.
            if (try? g.write(to: file, signature: key)) != nil, let mapped = GuideIndex.read(file, signature: key) { return mapped }
            return g
        }
        guideLoading[id] = (key, task)
        defer { if guideLoading[id]?.key == key { guideLoading[id] = nil } }
        let g = try await task.value
        guard guideLoading[id]?.key == key else { throw CancellationError() }
        guide[id] = (key, g)
        return g
    }

    /// `kept`: the copy on disk, which stands where its server says the file has not changed.
    static func loadGuide(_ urls: [String], transport: LiveTransport, now: @Sendable () -> Int, kept: GuideIndex? = nil, progress: (@Sendable (GuideIndex) -> Void)?) async throws -> GuideIndex {
        if urls.isEmpty { throw LiveFailure("No EPG URL available for this playlist") }
        var last = LiveFailure("EPG endpoint returned no programs")
        var named: GuideIndex?
        for url in urls {
            try Task.checkCancellation()
            let t = now()
            let limits = GuideBuilder.Limits(window: (t - guideBefore)...(t + guideAfter))
            let state = Locked(Reading(XMLTVReader(limits: limits), at: t))
            let from = guideKey([url])
            var headers = ["User-Agent": StreamSetup.userAgent, "Accept": "application/xml, text/xml, application/octet-stream, */*"]
            // Only of the address it came from, and only while what was kept of it still covers what is shown.
            let had = kept.flatMap { g in g.source?.url == from && g.readAt > t - guideOnDiskMs && !g.isEmpty ? g : nil }
            headers["If-None-Match"] = had?.source?.etag
            headers["If-Modified-Since"] = had?.source?.modified
            do {
                let stamp = try await transport.stamped(HTTPRequest("GET", url, headers: headers), idle: 30, total: 1800) { d in
                    let part = try state.withLock { s -> Result<GuideIndex?, Error> in
                        s.bytes += d.count
                        if s.bytes > 200 << 20 { return .failure(LiveFailure("EPG exceeds 200MB limit")) }
                        do { try s.reader.feed(d) } catch { return .failure(error) }
                        // Showing a part means sorting all there is, so each comes after twice the wait.
                        guard progress != nil, nowMs() - s.shownAt > s.wait, s.reader.guide.count > 0 else { return .success(nil) }
                        s.shownAt = nowMs(); s.wait *= 2
                        return .success(s.reader.guide.index(now: t))
                    }.get()
                    if let part { progress?(part) }
                }
                if stamp.unchanged, let had { return had.confirmed(at: t) }
                let source: GuideIndex.Source? = stamp.etag == nil && stamp.modified == nil ? nil : GuideIndex.Source(url: from, etag: stamp.etag, modified: stamp.modified, readAt: t)
                let g = state.withLock { s in s.reader.finish(); return s.reader.guide.index(now: t, source: source) }
                if !g.isEmpty { return g }
                if !g.channels.isEmpty { named = g }
                last = LiveFailure("EPG endpoint returned no programs")
            } catch let e as LiveFailure {
                last = e
            }
        }
        if let named { return named }
        throw last
    }

    // The reader is only touched under the lock.
    private struct Reading: @unchecked Sendable {
        let reader: XMLTVReader
        var bytes = 0
        var shownAt: Int
        var wait = 2000
        init(_ r: XMLTVReader, at t: Int) { reader = r; shownAt = nowMs() }
    }

    /// Asks an Xtream provider channel by channel when its whole guide is empty: only for the first ones shown.
    public func shortGuide(_ s: PlaylistSource, channels: [LiveChannel]) async -> GuideIndex? {
        guard let creds = s.creds, s.kind == .xtream else { return nil }
        let x = Xtream(creds, transport: transport)
        var b = GuideBuilder()
        await withTaskGroup(of: (String, [Programme]).self) { group in
            var next = channels.prefix(120).makeIterator()
            func more() -> Bool {
                while let ch = next.next() {
                    guard let id = Xtream.streamId(ch) else { continue }
                    group.addTask { (ch.tvgId.given ?? ch.name, await x.shortGuide(id)) }
                    return true
                }
                return false
            }
            for _ in 0..<4 where !more() { break }
            var seen = Set<String>()
            for await (id, programmes) in group {
                if !programmes.isEmpty, seen.insert(id).inserted { for p in programmes { b.add(id, p) } }
                if !Task.isCancelled { _ = more() }
            }
        }
        return b.count == 0 || Task.isCancelled ? nil : b.index(now: now())
    }

    // MARK: Films and series

    public func films(_ s: PlaylistSource, container: Xtream.Container, force: Bool = false, arriving: (@Sendable (VodPart) -> Void)? = nil) async throws -> VodLibrary {
        if !force, let v = vod[s.id], v.signature == s.signature { return v.library }
        let library: VodLibrary
        if !s.isLocal, case .xtream(let creds) = ProviderShape(s) {
            let x = Xtream(creds, transport: transport), id = s.id
            library = try await Task.detached(priority: .userInitiated) {
                // Films and series each in a list of their own: neither has anything of the other's.
                @Sendable func gathered(_ films: Bool) async throws -> VodLibrary {
                    guard let arriving else { return VodLibrary(try await films ? x.films(baseId: id) : x.series(baseId: id), playlistId: id) }
                    let had = Locked((made: VodLibrary.Building(playlistId: id), fed: 0, told: 0))
                    let part: Xtream.Part = { channels, read, total in
                        let now: VodLibrary? = had.withLock {
                            $0.made.add(channels)
                            $0.fed += channels.count
                            // Often enough to be seen coming in, not so often that the page does nothing else.
                            guard nowMs() - $0.told > 400 else { return nil }
                            $0.told = nowMs()
                            return $0.made.library
                        }
                        if let now { arriving(VodPart(films: films, library: now, names: .init(now), read: read, total: total)) }
                    }
                    let all = try await films ? x.films(baseId: id, part: part) : x.series(baseId: id, part: part)
                    return had.withLock {
                        $0.made.add(Array(all[$0.fed...]))
                        return $0.made.library
                    }
                }
                async let films = gathered(true)
                async let series = gathered(false)
                var out = try await films
                out.series = try await series.series
                return out
            }.value
        } else {
            var p = await kept(s)
            if force || p == nil { p = try await fetch(s, container: container).0 }
            let channels = p!.channels, id = s.id
            library = await Task.detached(priority: .userInitiated) { VodLibrary(channels, playlistId: id) }.value
        }
        vod[s.id] = (s.signature, library)
        return library
    }

    public func episodes(_ s: PlaylistSource, _ series: VodSeries) async throws -> [VodEpisode] {
        guard let id = series.xtreamId, let creds = s.creds else { return series.episodes }
        return try await Xtream(creds, transport: transport).episodes(seriesId: id, logo: series.logo)
    }

    // MARK: Leaving

    /// Every kept playlist and guide, but for the text of those that came from files.
    public func clear() {
        for l in loading.values { l.task.cancel() }
        for l in guideLoading.values { l.task.cancel() }
        loading = [:]; guideLoading = [:]; playlists = [:]; guide = [:]; vod = [:]
        for k in files.keys where k.hasPrefix("playlist:") { files.remove(k) }
        for f in (try? FileManager.default.contentsOfDirectory(at: guides, includingPropertiesForKeys: nil)) ?? [] { try? FileManager.default.removeItem(at: f) }
    }

    /// What was loaded for a playlist that was removed, or whose address changed (`keepText` for one from a file).
    public func forget(_ id: String, keepText: Bool = false) {
        loading.removeValue(forKey: id)?.task.cancel()
        guideLoading.removeValue(forKey: id)?.task.cancel()
        playlists[id] = nil; guide[id] = nil; vod[id] = nil
        files.remove("playlist:\(id)")
        if !keepText { files.remove("text:\(id)") }
        try? FileManager.default.removeItem(at: guideFile(id))
    }
}

/// What there is of a large playlist's films, or of its series, while the rest is read.
public struct VodPart: Sendable {
    public let films: Bool
    public let library: VodLibrary
    public let names: VodLibrary.Names
    public let read: Int
    public let total: Int
}

/// A playlist as one run of bytes, to seal and to read back fast.
enum ChannelPack {
    private static let version: UInt64 = 1

    static func write(_ p: LivePlaylist, signature: String) -> Data {
        var out: [UInt8] = []
        out.reserveCapacity(p.channels.count * 300)
        func number(_ n: UInt64) {
            var n = n
            while n >= 0x80 { out.append(UInt8(n & 0x7F) | 0x80); n >>= 7 }
            out.append(UInt8(n))
        }
        /// Its length plus one, so that 0 is none.
        func text(_ s: String?) {
            guard let s else { return number(0) }
            number(UInt64(s.utf8.count) + 1)
            out.append(contentsOf: s.utf8)
        }
        number(version); text(signature); text(p.id); text(p.name); text(p.url); text(p.epgUrl); number(UInt64(max(0, p.fetchedAt)))
        number(UInt64(p.groups.count))
        for g in p.groups { text(g) }
        number(UInt64(p.channels.count))
        for c in p.channels {
            text(c.id); text(c.tvgId); text(c.name); text(c.logo); text(c.group); text(c.url); text(c.catchupSource)
            number(c.durationSec.map { $0.bitPattern } ?? 0)
            number(UInt64(c.attrs.pairs.count))
            for a in c.attrs.pairs { text(a.key); text(a.value) }
        }
        return Data(out)
    }

    static func read(_ d: Data, signature: String) -> LivePlaylist? {
        d.withUnsafeBytes { b in
            var i = 0, bad = false
            func number() -> UInt64 {
                var n: UInt64 = 0, shift: UInt64 = 0
                while i < b.count, shift < 64 {
                    let c = b[i]
                    i += 1
                    n |= UInt64(c & 0x7F) << shift
                    if c < 0x80 { return n }
                    shift += 7
                }
                bad = true
                return 0
            }
            func count() -> Int {
                let n = number()
                if n > UInt64(b.count) { bad = true; return 0 }
                return Int(n)
            }
            func text() -> String? {
                let n = count()
                if n == 0 { return nil }
                guard i + n - 1 <= b.count else { bad = true; return nil }
                defer { i += n - 1 }
                return String(decoding: b[i..<(i + n - 1)], as: UTF8.self)
            }
            guard number() == version, text() == signature, let id = text(), let name = text(), let url = text() else { return nil }
            var p = LivePlaylist(id: id, name: name, url: url, epgUrl: text(), channels: [], groups: [], fetchedAt: Int(number()))
            for _ in 0..<count() where !bad { p.groups.append(text() ?? "") }
            let n = count()
            // Groups repeat thousands of times: one copy of each.
            var shared: [String: String] = [:]
            p.channels.reserveCapacity(n)
            for _ in 0..<n where !bad {
                var c = LiveChannel(id: text() ?? "", tvgId: text(), name: text() ?? "", logo: text(), group: text(), url: text() ?? "", catchupSource: text())
                if let g = c.group { if let one = shared[g] { c.group = one } else { shared[g] = g } }
                let duration = number()
                c.durationSec = duration == 0 ? nil : Double(bitPattern: duration)
                for _ in 0..<count() where !bad { let k = text() ?? ""; c.attrs[k] = text() ?? "" }
                p.channels.append(c)
            }
            return bad ? nil : p
        }
    }
}
