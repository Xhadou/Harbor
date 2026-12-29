import Foundation

/// Signing in on Plex's own page (plex-auth.ts): a code is made, the browser opens on it, and
/// Plex says when it was let through.
public struct PlexSignIn: Sendable {
    public struct Server: Hashable, Sendable {
        public var name: String
        public var available: Bool
        public var origin: String
        public var token: String
    }

    private let http: any HTTPClient
    private let device: String
    private let every: Duration
    private static let home = "https://plex.tv"

    static func deviceKey(_ profile: String) -> String { "plex-auth.device.v1.\(profile)" }

    /// `secrets`: where the id Plex knows this profile's Harbor by is kept.
    public init(profile: String, secrets: any Store, http: any HTTPClient, every: Duration = .milliseconds(1500)) {
        let key = Self.deviceKey(profile)
        if let known = secrets.string(key) { device = known } else {
            device = UUID().uuidString.lowercased()
            secrets.set(device, for: key)
        }
        self.http = http
        self.every = every
    }

    private var headers: [String: String] {
        ["Accept": "application/json", "X-Plex-Product": "Harbor", "X-Plex-Version": "1", "X-Plex-Client-Identifier": device]
    }

    /// `open` gets the page to show. The servers of whoever signed in there; the first that is up comes first.
    public func run(now: @Sendable () -> Int = nowMs, open: @Sendable (URL) async -> Void) async throws -> [Server] {
        let door = ServerDoor(origin: Self.home, http: http)
        let pin = try await door.ask("POST", "api/v2/pins?strong=true", headers: headers)
        guard let id = pin["id"]?.text, let code = pin["code"]?.string else { throw ServerError.unexpectedAnswer }
        let page = query([("clientID", device), ("code", code), ("context[device][product]", "Harbor")])
        if let url = URL(string: "https://app.plex.tv/auth#?\(page)") { await open(url) }
        let until = pin["expiresAt"]?.string.flatMap(ISODate.instantMs) ?? now() + 300_000
        var token = ""
        while token.isEmpty, now() < until {
            try await Task.sleep(for: every)
            token = try await door.ask("api/v2/pins/\(id.pathPart)", headers: headers)["authToken"]?.string ?? ""
        }
        guard !token.isEmpty else { throw ServerError.expired }
        var h = headers
        h["X-Plex-Token"] = token
        let found = try await door.ask("api/v2/resources?includeHttps=1&includeRelay=1", headers: h).array ?? []
        let servers = found.compactMap(Self.server)
        return servers.filter(\.available) + servers.filter { !$0.available }
    }

    private static func server(_ r: JSON) -> Server? {
        guard r["provides"]?.string?.split(separator: ",").contains("server") == true, let token = r["accessToken"]?.string, !token.isEmpty else { return nil }
        // One on this network before one through the internet, Plex's relay last.
        func rank(_ c: JSON) -> Int { (c["relay"]?.looseBool == true ? 2 : 0) + (c["local"]?.looseBool == true ? 0 : 1) }
        let ways = (r["connections"]?.array ?? []).enumerated().sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.map(\.element)
        let origin = ways.lazy.compactMap { $0["uri"]?.string }.first ?? ways.lazy.compactMap { c in
            c["address"]?.string.flatMap { a in c["port"]?.text.map { "\(c["protocol"]?.string ?? "http")://\(a):\($0)" } }
        }.first
        return origin.map { Server(name: r["name"]?.text ?? "Plex", available: r["presence"]?.looseBool != false, origin: $0, token: token) }
    }
}
