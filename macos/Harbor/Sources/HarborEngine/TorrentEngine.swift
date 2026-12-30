import Foundation

/// Streams torrents through a server on this Mac.
public struct TorrentEngine: Sendable {
    let engine: Engine

    public struct Status: Decodable, Equatable, Sendable {
        public let ready: Bool
        public let port: Int?
        public let activeTorrents: Int
        public let lastError: String?
        public let dhtNodes: Int
    }

    public struct File: Decodable, Equatable, Sendable, Identifiable {
        /// Its place in the torrent, which the other calls take.
        public let index: Int
        public let name: String
        /// With its folders, as the torrent names it.
        public let path: String
        public let length: Int64
        public var id: Int { index }

        enum CodingKeys: String, CodingKey { case index = "idx", name, path, length }
    }

    public struct Torrent: Decodable, Equatable, Sendable {
        public let infoHash: String
        public let files: [File]
        public let alreadyManaged: Bool
        let streamBase: String

        /// Plays the file; asking for it is what fetches it.
        public func streamURL(for file: Int) -> String { "\(streamBase)/\(infoHash)/\(file)" }
    }

    public struct Stats: Decodable, Equatable, Sendable {
        public let peers: Int
        public let unchoked: Int
        public let downloaded: Int64
        /// Bytes a second.
        public let downloadSpeed: Int64
        /// How much of the chosen file is here.
        public let streamProgress: Int64
        public let streamLen: Int64
        public let peerSearchRunning: Bool
        public let finished: Bool
        public let state: String
    }

    public struct Item: Decodable, Equatable, Sendable, Identifiable {
        public let infoHash: String
        public let name: String
        public let downloaded: Int64
        public let total: Int64
        public let downloadSpeed: Int64
        public let finished: Bool
        public let paused: Bool
        public let state: String
        public var id: String { infoHash }
    }

    /// What one torrent took and gave since the program started. The numbers never go down.
    public struct Traffic: Decodable, Equatable, Sendable {
        public let infoHash: String
        public let received: Int64
        public let sent: Int64
    }

    public struct Options: Encodable, Equatable, Sendable {
        /// Where the pieces are kept; nil for the cache directory.
        public var directory: String?
        public var retentionHours: Int
        public var maxGigabytes: Int
        /// Applies a new directory now, which ends what is streaming.
        public var restart: Bool

        public init(directory: String? = nil, retentionHours: Int, maxGigabytes: Int, restart: Bool = false) {
            self.directory = directory
            self.retentionHours = retentionHours
            self.maxGigabytes = maxGigabytes
            self.restart = restart
        }

        enum CodingKeys: String, CodingKey {
            case directory = "dir", retentionHours, maxGigabytes = "maxGb", restart
        }
    }

    public struct SelfTest: Decodable, Equatable, Sendable {
        public struct Step: Decodable, Equatable, Sendable {
            public let label: String
            public let ok: Bool
            public let warn: Bool
            public let detail: String

            public init(label: String, ok: Bool, warn: Bool, detail: String) { (self.label, self.ok, self.warn, self.detail) = (label, ok, warn, detail) }
        }

        public let pass: Bool
        public let steps: [Step]

        public init(pass: Bool, steps: [Step]) { (self.pass, self.steps) = (pass, steps) }
    }

    private struct One: Encodable {
        var infoHash: String
        var fileIdx: Int?
        var fileIdxs: [Int]?
        var deleteFiles: Bool?
    }

    public func status() async throws -> Status { try await engine.call("torrent_engine_status") }

    @discardableResult
    public func setEnabled(_ enabled: Bool) async throws -> Status {
        try await engine.call("torrent_engine_set_enabled", ["enabled": enabled])
    }

    /// Finds the torrent's files. It stays paused until one is played or selected. `file` puts one
    /// first when it is known already.
    public func add(magnet: String, trackers: [String] = [], file: Int? = nil) async throws -> Torrent {
        struct Add: Encodable { let magnet: String, trackers: [String], fileIdx: Int? }
        return try await engine.call("torrent_engine_add", Add(magnet: magnet, trackers: trackers, fileIdx: file))
    }

    public func select(file: Int, of infoHash: String) async throws {
        try await engine.run("torrent_engine_select", One(infoHash: infoHash, fileIdx: file))
    }

    /// Fetches these files whole; none pauses the torrent.
    public func select(files: [Int], of infoHash: String) async throws {
        try await engine.run("torrent_engine_select_set", One(infoHash: infoHash, fileIdxs: files))
    }

    public func stats(of infoHash: String, file: Int? = nil) async throws -> Stats {
        try await engine.call("torrent_engine_stats", One(infoHash: infoHash, fileIdx: file))
    }

    public func list() async throws -> [Item] { try await engine.call("torrent_engine_list") }

    public func traffic() async throws -> [Traffic] { try await engine.call("torrent_engine_traffic") }

    public func pause(_ infoHash: String) async throws {
        try await engine.run("torrent_engine_pause", One(infoHash: infoHash))
    }

    public func resume(_ infoHash: String) async throws {
        try await engine.run("torrent_engine_resume", One(infoHash: infoHash))
    }

    public func remove(_ infoHash: String, deleteFiles: Bool) async throws {
        try await engine.run("torrent_engine_remove", One(infoHash: infoHash, deleteFiles: deleteFiles))
    }

    @discardableResult
    public func setOptions(_ options: Options) async throws -> Status {
        try await engine.call("torrent_engine_set_options", options)
    }

    @discardableResult
    public func restart() async throws -> Status { try await engine.call("torrent_engine_restart") }

    /// Forgets every torrent and its pieces.
    @discardableResult
    public func reset() async throws -> Status { try await engine.call("torrent_engine_hard_reset") }

    /// Checks the engine against the network, step by step.
    public func selfTest() async throws -> SelfTest { try await engine.call("torrent_engine_selftest") }
}
