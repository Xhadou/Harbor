import Foundation

/// What Harbor asks of a server, whatever kind it is (media-server/types.ts MediaServerAdapter).
public protocol ServerAdapter: Sendable {
    func libraries(_ c: ServerConnection) async throws -> [ServerLibrary]
    func page(_ c: ServerConnection, _ library: ServerLibrary, cursor: String?) async throws -> ServerPage
    func collections(_ c: ServerConnection) async throws -> [ServerCollection]
    /// The ids of what is in one.
    func members(_ c: ServerConnection, of collection: String) async throws -> [String]
    func playback(_ c: ServerConnection, _ item: ServerItem, version: String?, quality: ServerQuality, startMs: Int, session: String?) async throws -> ServerPlayback
    /// The file itself, never converted: what a download saves.
    func file(_ c: ServerConnection, _ item: ServerItem, version: String) throws -> ServerFile
    func report(_ c: ServerConnection, _ item: ServerItem, positionMs: Int) async throws
    func setWatched(_ c: ServerConnection, _ item: ServerItem, _ on: Bool) async throws
    func stop(_ c: ServerConnection, _ item: ServerItem, session: String, positionMs: Int) async throws
    /// What a picture or a file asks for along with its address.
    func headers(for c: ServerConnection) -> [String: String]
}

extension ServerAdapter {
    public func collections(_ c: ServerConnection) async throws -> [ServerCollection] { [] }
    public func members(_ c: ServerConnection, of collection: String) async throws -> [String] { [] }
}

/// The way to every server: which adapter it takes, and its token from the Keychain.
public struct ServerWay: Sendable {
    public typealias Token = @Sendable (ServerConnection) -> String?
    let http: any HTTPClient
    /// For an address that may hold nothing: it isn't waited for as long.
    let finding: any HTTPClient
    let token: Token

    public init(http: any HTTPClient, finding: (any HTTPClient)? = nil, token: @escaping Token) {
        self.http = http; self.finding = finding ?? http; self.token = token
    }

    public init(_ connections: ServerConnections) {
        self.init(http: ServerNetwork(), finding: ServerNetwork(timeout: 15)) { connections.token($0) }
    }

    public func adapter(_ c: ServerConnection) -> any ServerAdapter { adapter(c.provider, http) }

    private func adapter(_ p: ServerProvider, _ http: any HTTPClient) -> any ServerAdapter {
        p == .plex ? PlexServer(http: http, token: token) : JellyfinServer(http: http, emby: p == .emby, token: token)
    }

    // MARK: Finding a server (discovery.ts)

    public struct Credentials: Sendable {
        public var username: String, password: String, token: String
        public init(username: String = "", password: String = "", token: String = "") { self.username = username; self.password = password; self.token = token }
    }

    /// The first address that takes the sign-in.
    public func signIn(_ p: ServerProvider, address: String, _ with: Credentials) async throws -> (origin: String, who: ServerSignIn) {
        try await find(address, p) { origin in
            let door = ServerDoor(origin: origin, http: finding)
            return p == .plex ? try await PlexServer.signIn(door, token: with.token)
                : try await JellyfinServer.signIn(door, emby: p == .emby, username: with.username, password: with.password)
        }
    }

    /// Where a server already connected to answers now.
    public func find(_ c: ServerConnection, address: String) async throws -> String {
        try await find(address, c.provider) { origin in
            var there = c
            there.origin = origin
            return try await adapter(c.provider, finding).libraries(there)
        }.origin
    }

    private func find<T: Sendable>(_ address: String, _ p: ServerProvider, _ ask: (String) async throws -> T) async throws -> (origin: String, who: T) {
        var failures: [ServerError] = []
        for origin in ServerAddress.candidates(address, p) {
            try Task.checkCancellation()
            do { return (origin, try await ask(origin)) } catch is CancellationError { throw CancellationError() } catch { failures.append(.of(error)) }
        }
        // One that answered says more than an address where nothing is.
        throw failures.first { if case .status = $0 { true } else { false } } ?? failures.first { $0 != .unreachable } ?? .notFound
    }

    public func answers(_ c: ServerConnection) async -> Bool { (try? await adapter(c).libraries(c)) != nil }

    // MARK: Pictures

    /// Where a picture of the server's is, without the token it takes; `picture` brings that along.
    public static func address(_ c: ServerConnection, picture path: String?) -> String? { path.flatMap { ServerAddress.url(c.origin, $0)?.absoluteString } }

    public func picture(_ c: ServerConnection, _ url: String) async -> Data? {
        guard let there = ServerAddress.url(c.origin, url)?.absoluteString, let r = try? await http.send(HTTPRequest("GET", there, headers: adapter(c).headers(for: c))), r.ok, !r.body.isEmpty else { return nil }
        return r.body
    }
}
