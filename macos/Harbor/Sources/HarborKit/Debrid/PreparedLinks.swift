import Foundation

/// Links asked for while the viewer still looks at the list, so Play starts sooner
/// (lib/debrid/playback-preparation.ts). Only torrents the service holds already; few at a time.
public actor PreparedLinks {
    public struct Wanted: Hashable, Sendable {
        public var torrent: TorrentSource, episode: EpisodeHint?
        public init(_ torrent: TorrentSource, episode: EpisodeHint?) { self.torrent = torrent; self.episode = episode }
    }

    private struct Key: Hashable { var account: String, hash: String, file: Int?, season: Int?, episode: Int? }
    public static let shared = PreparedLinks()
    static let kept = 2 * 60_000, perMinute = 6, perHour = 30, most = 64

    private let now: @Sendable () -> Int
    private var links: [Key: (url: String, until: Int)] = [:]
    private var pending: [Key: Task<String?, Never>] = [:]
    private var starts: [Int] = []
    private var busy = false

    public init(now: @escaping @Sendable () -> Int = nowMs) { self.now = now }

    private static func key(_ w: Wanted, _ account: String) -> Key { Key(account: account, hash: w.torrent.infoHash, file: w.torrent.fileIdx, season: w.episode?.season, episode: w.episode?.episode) }

    /// The first two of a list that the service holds.
    public static func first(_ list: [ScoredStream], episode: EpisodeHint?) -> [Wanted] {
        var out: [Wanted] = []
        for s in list where s.parsed.heldByDebrid {
            guard let t = TorrentSource(s.parsed.stream) else { continue }
            if !out.contains(where: { $0.torrent.infoHash == t.infoHash && $0.torrent.fileIdx == t.fileIdx }) { out.append(Wanted(t, episode: episode)) }
            if out.count == 2 { break }
        }
        return out
    }

    /// One after another, while the caller still wants them.
    public func prepare(_ wanted: [Wanted], account: String, ask: @escaping @Sendable (Wanted) async throws -> String) async {
        for w in wanted {
            let k = Self.key(w, account)
            prune()
            if Task.isCancelled { return }
            if links[k] != nil || pending[k] != nil { continue }
            guard !busy, starts.count(where: { $0 >= now() - 60_000 }) < Self.perMinute, starts.count < Self.perHour else { return }
            starts.append(now()); busy = true
            let task = Task { try? await ask(w) }
            pending[k] = task
            let url = await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
            pending[k] = nil; busy = false
            if let url, !Task.isCancelled { links[k] = (url, now() + Self.kept) }
        }
    }

    /// A link that is ready, or on its way; nil when there is none to wait for. One is used once.
    public func take(_ w: Wanted, account: String) async -> String? {
        let k = Self.key(w, account)
        prune()
        if let task = pending[k] { if let url = await task.value { links[k] = nil; return url } }
        return links.removeValue(forKey: k)?.url
    }

    private func prune() {
        let t = now()
        links = links.filter { $0.value.until > t }
        starts.removeAll { $0 < t - 3_600_000 }
        while links.count > Self.most, let old = links.min(by: { $0.value.until < $1.value.until })?.key { links[old] = nil }
    }
}
