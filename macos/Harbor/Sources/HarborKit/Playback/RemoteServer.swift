import Foundation

/// A streaming server on another machine that fetches from peers in this Mac's place
/// (stremio-server.ts, streams/resolve.ts `tryRemoteEngine`).
public struct RemoteServer: Hashable, Sendable {
    public let base: String
    /// Nothing is fetched from peers on this Mac when it doesn't answer.
    public let strict: Bool

    public init?(settings s: JSON.Object?) {
        let base = Self.address(s?.string("remoteStreamServerUrl") ?? "")
        guard !base.isEmpty else { return nil }
        self.base = base
        strict = s?.bool("remoteStreamServerStrict") ?? false
    }

    /// As it is kept: with a scheme, and without the slashes at its end.
    public static func address(_ typed: String) -> String {
        var t = typed.trimmed
        while t.hasSuffix("/") { t.removeLast() }
        if t.isEmpty { return "" }
        let l = t.lowercased()
        return l.hasPrefix("http://") || l.hasPrefix("https://") ? t : "http://\(t)"
    }

    public enum Answer: Hashable, Sendable {
        case answered(ms: Int), refused(Int), silent
        public var ok: Bool { if case .answered = self { true } else { false } }
    }

    /// Whether it is there, within a second and a half.
    public static func probe(_ base: String, http: any HTTPClient) async -> Answer {
        let start = ContinuousClock.now
        guard let r = await within(1500, { try await http.send(HTTPRequest("GET", "\(base)/settings")) }) else { return .silent }
        guard r.ok else { return .refused(r.status) }
        let took = (ContinuousClock.now - start).components
        return .answered(ms: max(1, Int(took.seconds) * 1000 + Int(took.attoseconds / 1_000_000_000_000_000)))
    }

    public enum Trouble: Error, Hashable, Sendable { case unreachable, noFiles, wrongEpisode }

    /// The torrent's files as the server lists them, once it has them.
    public func files(of t: TorrentSource, episode: EpisodeHint?, http: any HTTPClient) async throws -> [TorrentSource.File] {
        guard await Self.probe(base, http: http).ok else { throw Trouble.unreachable }
        var guess = JSON.Object()
        if let s = episode?.season, let e = episode?.episode { guess["season"] = JSON(s); guess["episode"] = JSON(e) }
        let body: JSON = [
            "torrent": ["infoHash": .string(t.infoHash)],
            "peerSearch": ["sources": .array((["dht:\(t.infoHash)"] + t.trackers).map { .string($0) }), "min": 40, "max": 200],
            "guessFileIdx": .object(guess),
        ]
        let ask = HTTPRequest.json("POST", "\(base)/\(t.infoHash)/create", body)
        guard let r = await within(15_000, { try await http.send(ask) }), r.ok, let answer = r.json?.object else {
            try Task.checkCancellation()
            throw Trouble.noFiles
        }
        let raw = (answer["files"] ?? answer.object("torrent")?["files"])?.array ?? []
        let files = raw.enumerated().map { i, f -> TorrentSource.File in
            let o = f.object ?? [:], path = o.string("path") ?? o.string("name") ?? ""
            return .init(index: o.int("idx") ?? i, path: path.replacingOccurrences(of: "\\", with: "/"), length: Int64(o["length"]?.looseDouble ?? o["size"]?.looseDouble ?? 0))
        }
        guard !files.isEmpty else { throw Trouble.noFiles }
        return files
    }

    /// Where the server plays one file from.
    public func link(_ t: TorrentSource, file: Int, name: String?) -> String {
        let asked = t.trackers.map { ("tr", $0) } + (name.map { [("f", $0)] } ?? [])
        return "\(base)/\(t.infoHash)/\(file)" + (asked.isEmpty ? "" : "?\(formEncoded(asked))")
    }

    /// The file asked for, as a link.
    public func open(_ t: TorrentSource, episode: EpisodeHint?, name: String?, http: any HTTPClient) async throws -> String {
        guard let file = t.pick(try await files(of: t, episode: episode, http: http), episode: episode) else { throw Trouble.wrongEpisode }
        return link(t, file: file, name: name)
    }

    /// What `PickTrouble` has words for.
    public func code(_ trouble: Trouble) -> String {
        switch trouble {
        case .unreachable: strict ? "remote-server-unreachable-strict" : "remote-server-unreachable"
        case .noFiles: "engine-no-peers"
        case .wrongEpisode: "episode-unconfirmed"
        }
    }
}
