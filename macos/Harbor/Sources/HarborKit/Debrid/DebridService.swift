import Foundation

// The paid services that fetch a torrent themselves and hand out an ordinary link to it
// (lib/debrid/types.ts). One key each, sealed in the profile's vault.

/// Why a service did not do what it was asked. The codes are the released app's; `DebridWords`
/// has the sentence for each.
public struct DebridFailure: Error, Hashable, Sendable {
    public var code: String
    public var status: Int
    public init(_ code: String, status: Int = 0) { self.code = code; self.status = status }

    static let aborted = DebridFailure("aborted")
}

public struct DebridAccount: Hashable, Sendable {
    public var slug: DebridSlug
    public var username: String?
    public var email: String?
    public var premium: Bool
    /// Seconds since 1970.
    public var premiumUntil: Int?
}

public struct DebridLink: Hashable, Sendable {
    public var url: String
    public var filename: String?
    public var filesize: Double?
    public init(url: String, filename: String? = nil, filesize: Double? = nil) { self.url = url; self.filename = filename; self.filesize = filesize }
}

/// One finished torrent in the viewer's account.
public struct DebridEntry: Hashable, Sendable {
    public struct File: Hashable, Sendable {
        public var id: String
        public var name: String
        public var size: Double
        public init(id: String, name: String, size: Double = 0) { self.id = id; self.name = name; self.size = size }
    }

    public var slug: DebridSlug
    public var id: String
    /// Lowercase; empty where the service doesn't say it.
    public var hash: String
    public var name: String
    public var size: Double?
    public var files: [File]?

    public init(slug: DebridSlug, id: String, hash: String, name: String, size: Double? = nil, files: [File]? = nil) {
        self.slug = slug; self.id = id; self.hash = hash; self.name = name; self.size = size; self.files = files
    }
}

public protocol DebridService: Sendable {
    var slug: DebridSlug { get }
    func account() async throws -> DebridAccount
    /// The lowercase hashes of `hashes` it holds already. One that can't be asked says none.
    func cached(_ hashes: [String]) async -> Set<String>
    /// A link to the wanted file; the torrent is added to the account for that where it isn't there.
    func link(hash: String, fileIdx: Int?, episode: EpisodeHint?) async throws -> DebridLink
    func library() async throws -> [DebridEntry]
    /// It can be told to fetch a torrent it doesn't hold.
    var queues: Bool { get }
    func queue(hash: String) async throws
}

extension DebridService {
    public var name: String { slug.name }
    public var queues: Bool { false }
    public func queue(hash: String) async throws { throw DebridFailure("debrid-queue-unsupported") }
}

extension DebridSlug {
    public var name: String {
        switch self {
        case .rd: "Real-Debrid"
        case .tb: "TorBox"
        case .ad: "AllDebrid"
        case .pm: "Premiumize"
        case .dl: "Debrid-Link"
        }
    }

    /// The setting its key is in.
    public var keyField: String {
        switch self {
        case .rd: "rdKey"
        case .tb: "tbKey"
        case .ad: "adKey"
        case .pm: "pmKey"
        case .dl: "dlKey"
        }
    }

    public func service(key: String, http: HTTPClient, pause: DebridPause = .real) -> any DebridService {
        switch self {
        case .rd: RealDebrid(key: key, http: http, pause: pause)
        case .tb: TorBox(key: key, http: http, pause: pause)
        case .ad: AllDebrid(key: key, http: http, pause: pause)
        case .pm: Premiumize(key: key, http: http)
        case .dl: DebridLinkService(key: key, http: http, pause: pause)
        }
    }
}

/// How a client waits between two looks at a torrent; tests don't.
public struct DebridPause: Sendable {
    var wait: @Sendable (Int) async throws -> Void
    public init(_ wait: @escaping @Sendable (Int) async throws -> Void) { self.wait = wait }
    public static let real = DebridPause { try await Task.sleep(for: .milliseconds($0)) }

    func callAsFunction(_ ms: Int) async throws(DebridFailure) {
        do { try await wait(ms) } catch { throw .aborted }
    }
}

/// A library as it was last read, for five minutes, by service and key.
actor DebridLibraryCache {
    static let shared = DebridLibraryCache()
    private var kept: [(key: String, at: Date, data: [DebridEntry])] = []

    func get(_ slug: DebridSlug, _ key: String) -> [DebridEntry]? {
        kept.removeAll { Date().timeIntervalSince($0.at) >= 300 }
        return kept.first { $0.key == slug.rawValue + key }?.data
    }

    func set(_ slug: DebridSlug, _ key: String, _ data: [DebridEntry]) {
        forget(slug, key)
        kept.append((slug.rawValue + key, Date(), data))
        if kept.count > 12 { kept.removeFirst() }
    }

    func forget(_ slug: DebridSlug, _ key: String) { kept.removeAll { $0.key == slug.rawValue + key } }
}

/// What the five clients share: sending, reading the answer, choosing the file.
enum DebridCall {
    static func magnet(_ hash: String) -> String { hash.hasPrefix("magnet:") ? hash : "magnet:?xt=urn:btih:\(hash)" }

    static func send(_ http: HTTPClient, _ r: HTTPRequest) async throws(DebridFailure) -> HTTPResponse {
        do { return try await http.send(r) } catch is CancellationError { throw .aborted } catch { throw Task.isCancelled ? .aborted : DebridFailure("network-error") }
    }

    /// What a status means that all of them use the same way.
    static func common(_ status: Int) -> DebridFailure? {
        switch status {
        case 402: DebridFailure("not-premium", status: 402)
        case 429: DebridFailure("rate-limited", status: 429)
        case 503, 504: DebridFailure("upstream-unavailable", status: status)
        default: nil
        }
    }

    private static let unpaid = JSRegex("subscription|premium", "i")
    static func saysUnpaid(_ s: String?) -> Bool { s.map { unpaid.test($0) } ?? false }

    private static let films = [".mkv", ".mp4", ".avi", ".m4v", ".webm", ".ts", ".mov", ".wmv"]
    static func isFilm(_ name: String) -> Bool { let n = name.lowercased(); return films.contains(where: n.hasSuffix) }

    static func pick<T>(_ files: [T], _ fileIdx: Int?, _ episode: EpisodeHint?, name: @escaping (T) -> String, size: @escaping (T) -> Double) throws(DebridFailure) -> T {
        switch EpisodeFile.pick(files, fileIdx: fileIdx, hint: episode, fields: EpisodeFileFields(name: name, size: size, isVideo: isFilm)) {
        case .file(let f): return f
        case .failure(let why): throw DebridFailure(why.rawValue)
        }
    }

    static func batches(_ hashes: [String], of n: Int) -> [[String]] {
        stride(from: 0, to: hashes.count, by: n).map { Array(hashes[$0..<min($0 + n, hashes.count)]) }
    }

    /// Every batch asked at once; one that fails says nothing.
    static func inBatches(_ hashes: [String], of n: Int, _ ask: @escaping @Sendable ([String]) async throws -> Set<String>) async -> Set<String> {
        await withTaskGroup(of: Set<String>.self) { group in
            for batch in batches(hashes.map { $0.lowercased() }, of: n) { group.addTask { (try? await ask(batch)) ?? [] } }
            return await group.reduce(into: []) { $0.formUnion($1) }
        }
    }

    static func seconds(_ date: String?) -> Int? {
        date.flatMap { (try? Date($0, strategy: .iso8601)) ?? (try? Date($0, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true))) }.map { Int($0.timeIntervalSince1970) }
    }
}
