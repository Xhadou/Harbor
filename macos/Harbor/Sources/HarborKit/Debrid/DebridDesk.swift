import Foundation

/// A profile's services, asked together: what they hold, and which of them plays a source
/// (streams/resolve.ts, debrid/playback-preparation.ts, streams/pipeline.ts).
public actor DebridDesk {
    public nonisolated let services: [any DebridService]
    public nonisolated var slugs: [DebridSlug] { services.map(\.slug) }
    public nonisolated var isEmpty: Bool { services.isEmpty }
    /// The one that can be told to fetch what it doesn't hold.
    public nonisolated var fetcher: (any DebridService)? { services.first(where: \.queues) }

    private let clock: @Sendable () -> Int

    public init(_ services: [any DebridService] = [], now: @escaping @Sendable () -> Int = nowMs) { self.services = services; clock = now }

    /// By the keys the profile has, in the released app's order.
    public init(keys: [DebridSlug: String], http: HTTPClient) {
        self.init(DebridSlug.allCases.compactMap { slug -> (any DebridService)? in
            guard let key = keys[slug]?.trimmed, !key.isEmpty else { return nil }
            return slug.service(key: key, http: http)
        })
    }

    // MARK: What they hold

    public struct Trouble: Hashable, Sendable { public var slug: DebridSlug; public var code: String }

    public struct Libraries: Sendable {
        public var entries: [DebridSlug: [DebridEntry]] = [:]
        public var troubles: [Trouble] = []
        public init() {}
    }

    public nonisolated func libraries() async -> Libraries {
        await withTaskGroup(of: (DebridSlug, Result<[DebridEntry], any Error>).self) { group in
            for s in services {
                group.addTask { do { return (s.slug, .success(try await s.library())) } catch { return (s.slug, .failure(error)) } }
            }
            var out = Libraries()
            for await (slug, r) in group {
                switch r {
                case .success(let list): out.entries[slug] = list
                case .failure(let e): out.troubles.append(Trouble(slug: slug, code: (e as? DebridFailure)?.code ?? "network-error"))
                }
            }
            return out
        }
    }

    public nonisolated func holdings(of streams: [AddonStream], _ libraries: Libraries) async -> [DebridHoldings] {
        var seen = Set<String>()
        let hashes = streams.compactMap { $0.infoHash?.lowercased() }.filter { !$0.isEmpty && seen.insert($0).inserted }
        return await withTaskGroup(of: DebridHoldings.self) { group in
            for s in services {
                let own = Set((libraries.entries[s.slug] ?? []).map(\.hash).filter { !$0.isEmpty })
                group.addTask { DebridHoldings(slug: s.slug, cachedHashes: hashes.isEmpty ? [] : await s.cached(hashes), libraryHashes: own) }
            }
            return await group.reduce(into: []) { $0.append($1) }
        }
    }

    // MARK: A link to play

    public struct Tried: Hashable, Sendable { public var slug: DebridSlug; public var code: String }
    public struct Refused: Error, Hashable, Sendable {
        public var tried: [Tried]
        public var code: String { tried.last?.code ?? "all-debrids-failed" }
        /// The service's own trouble, not this source's (picker-utils.ts `isDebridFailure`).
        public var isOutage: Bool { Self.outages.contains(code) || (!tried.isEmpty && tried.allSatisfy { Self.outages.contains($0.code) }) }
        static let outages: Set<String> = ["all-debrids-failed", "stub-or-error-video", "no-debrid-could-play", "timeout", "stalled", "error", "still-downloading"]
        public init(tried: [Tried]) { self.tried = tried }
    }

    public func link(_ s: ParsedStream, episode: EpisodeHint?) async throws -> (link: DebridLink, by: DebridSlug) {
        guard let hash = s.stream.infoHash?.trimmed.lowercased(), !hash.isEmpty else { throw Refused(tried: []) }
        let at = s.stream.fileIdx.flatMap { Int(exactly: $0) }
        var tried: [Tried] = []
        let holding = services.filter { s.cached[$0.slug] == true }
        for d in holding + services.filter({ s.cached[$0.slug] != true }) {
            do {
                let ready = await prepared(s, d, episode)
                let link = if let ready { ready } else { try await d.link(hash: hash, fileIdx: at, episode: episode) }
                if Self.isPlausible(link, expected: s.size) { return (link, d.slug) }
                forget(s, by: d.slug, episode: episode)
                tried.append(Tried(slug: d.slug, code: "stub-or-error-video"))
            } catch let f as DebridFailure {
                if f == .aborted || Task.isCancelled { throw CancellationError() }
                tried.append(Tried(slug: d.slug, code: f.code))
            }
        }
        throw Refused(tried: tried)
    }

    /// Services answer some torrents with a short film that says why not. Its size gives it away.
    static func isPlausible(_ link: DebridLink, expected: Double?) -> Bool {
        guard let size = link.filesize, size > 0 else { return true }
        let short = 80.0 * 1024 * 1024
        if size < short, expected.map({ $0 > short }) ?? true { return false }
        if let expected, expected > 100 * 1024 * 1024, size < expected * 0.4 { return false }
        return true
    }

    // MARK: Asked for ahead

    private var ready: [(key: String, link: DebridLink, until: Int)] = []
    private var under: [String: Task<DebridLink?, Never>] = [:]
    private var busy: Set<DebridSlug> = []
    private var starts: [Int] = []

    private static func key(_ s: ParsedStream, _ slug: DebridSlug, _ e: EpisodeHint?) -> String? {
        guard let hash = s.stream.infoHash?.trimmed.lowercased(), !hash.isEmpty else { return nil }
        return [slug.rawValue, hash, s.stream.fileIdx.map { "\($0)" } ?? "", e?.season.map(String.init) ?? "", e?.episode.map(String.init) ?? ""].joined(separator: "|")
    }

    private static func holds(_ slug: DebridSlug, _ s: ParsedStream) -> Bool { s.cacheVerified[slug] == true || s.inLibrary[slug] == true }

    /// Links to the first two sources a service surely holds, so that Play doesn't wait for them.
    /// Kept for two minutes; six a minute and thirty an hour at the most, for the services' sake.
    public func prepare(_ streams: [ParsedStream], episode: EpisodeHint?) async {
        var picked: [(ParsedStream, any DebridService, String)] = []
        for s in streams where (s.stream.url ?? "").isEmpty {
            guard picked.count < 2 else { break }
            guard let d = services.first(where: { Self.holds($0.slug, s) }), let key = Self.key(s, d.slug, episode), !picked.contains(where: { $0.2 == key }) else { continue }
            picked.append((s, d, key))
        }
        await withTaskGroup(of: Void.self) { group in
            for (_, list) in Dictionary(grouping: picked, by: { $0.1.slug }) {
                group.addTask { for (s, d, key) in list where !Task.isCancelled { await self.prepareOne(s, d, key, episode) } }
            }
        }
    }

    private func prepareOne(_ s: ParsedStream, _ d: any DebridService, _ key: String, _ episode: EpisodeHint?) async {
        guard kept(key) == nil, under[key] == nil, !busy.contains(d.slug), mayStart(), let hash = s.stream.infoHash?.trimmed.lowercased() else { return }
        busy.insert(d.slug)
        let at = s.stream.fileIdx.flatMap { Int(exactly: $0) }
        let task = Task { try? await d.link(hash: hash, fileIdx: at, episode: episode) }
        under[key] = task
        let link = await task.value
        busy.remove(d.slug)
        under[key] = nil
        guard let link else { return }
        ready.append((key, link, clock() + 120_000))
        if ready.count > 64 { ready.removeFirst() }
    }

    private func mayStart() -> Bool {
        let now = clock()
        starts.removeAll { $0 < now - 3_600_000 }
        guard starts.count < 30, starts.count(where: { $0 >= now - 60_000 }) < 6 else { return false }
        starts.append(now)
        return true
    }

    private func kept(_ key: String) -> DebridLink? {
        let now = clock()
        ready.removeAll { $0.until <= now }
        return ready.first { $0.key == key }?.link
    }

    private func prepared(_ s: ParsedStream, _ d: any DebridService, _ episode: EpisodeHint?) async -> DebridLink? {
        guard let key = Self.key(s, d.slug, episode) else { return nil }
        if let link = kept(key) { return link }
        return await under[key]?.value
    }

    /// A link that didn't play must not be given out again.
    public func forget(_ s: ParsedStream, by slug: DebridSlug, episode: EpisodeHint?) {
        guard let key = Self.key(s, slug, episode) else { return }
        ready.removeAll { $0.key == key }
    }

    public func forget(_ s: ParsedStream, episode: EpisodeHint?) { for d in services { forget(s, by: d.slug, episode: episode) } }
}

/// The sentence for a failure (picker-utils.ts `translatePickerError`), as a key of the word tables.
public enum DebridWords {
    public static func key(_ code: String) -> String {
        switch code {
        case "not-cached": trKey("This stream isn't cached on your debrid yet. Try a different one from the list.")
        case "still-downloading": trKey("Your debrid is still adding this torrent. Give it 30-60s and hit Play again, or pick a cached source from the list.")
        case "timeout": trKey("Your debrid took too long to respond. Hit Play again, or try another stream.")
        case "stalled": trKey("Your debrid couldn't fetch this torrent (no seeders). Pick a different source.")
        case "error": trKey("Your debrid hit an error on this torrent. Pick a different source.")
        case "stub-or-error-video": trKey("Your debrid served a placeholder/error video instead of the real file. Pick another stream.")
        case "all-debrids-failed": trKey("None of your debrid services could deliver a working file. Pick another stream.")
        case "no-debrid-could-play": trKey("None of your debrid services could resolve this stream. Try a different one.")
        case "unauthorized": trKey("Your debrid key was rejected. Check it in Settings.")
        case "not-premium": trKey("Your debrid subscription has expired.")
        case "rate-limited": trKey("The debrid service is rate-limiting us. Try again in a moment.")
        case "traffic-limit": trKey("Real-Debrid is refusing this download right now, which usually means its traffic or fair-use limit has been hit. Try again later, pick a different source, or use another debrid.")
        case "upstream-unavailable": trKey("The debrid service returned a server error and is temporarily unavailable. Try again in a moment or pick another source.")
        case "episode-unconfirmed": trKey("Harbor couldn't find this episode's file in this source. Pick another source.")
        case "exact-file-unavailable": trKey("Your debrid couldn't serve the selected file from this source. Pick another source.")
        case "debrid-queue-unsupported": trKey("Your debrid service doesn't support queueing torrents from Harbor yet.")
        case "aborted": trKey("Cancelled.")
        case let c where c.hasPrefix("http-5"): key("upstream-unavailable")
        // The service's own word for it.
        default: code
        }
    }
}
