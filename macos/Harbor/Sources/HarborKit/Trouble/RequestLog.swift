import Foundation

/// How long the app's own requests and its pictures took (request-log.ts). In memory only, until
/// somebody copies or saves it from Settings. An address is shortened before it is kept: no query,
/// no login, no port, and a part of a path nobody knows is `:id`.
public final class RequestLog: Sendable {
    public static let shared = RequestLog()

    public struct Entry: Equatable, Sendable {
        /// Start, epoch milliseconds.
        public var at: Int
        public var ms: Double
        /// "app" for what the app asked, "page" for a picture.
        public var via: String
        /// The method, or what was fetched.
        public var kind: String
        public var host: String
        public var path: String
        /// The answer's status, or how it failed: error, timeout, abort.
        public var status: String
        /// -1 when it isn't known.
        public var bytes: Int

        public init(at: Int, ms: Double, via: String, kind: String, host: String, path: String, status: String, bytes: Int) {
            self.at = at; self.ms = ms; self.via = via; self.kind = kind; self.host = host; self.path = path; self.status = status; self.bytes = bytes
        }
    }

    /// The last so many, the newest first when read.
    struct Ring: Sendable {
        let capacity: Int
        private var slots: [Entry] = []
        private var next = 0
        private(set) var dropped = 0

        init(_ capacity: Int) { self.capacity = capacity }

        mutating func push(_ e: Entry) {
            if slots.count < capacity { slots.append(e) } else { slots[next] = e; dropped += 1 }
            next = (next + 1) % capacity
        }

        var newestFirst: [Entry] { slots.count < capacity ? slots.reversed() : (slots[next...] + slots[..<next]).reversed() }
    }

    // Two of them, so that a page full of posters doesn't push the app's own requests out.
    private let rings = Locked((app: Ring(300), page: Ring(300)))

    /// `status`: the answer's, or nil with the error that came instead.
    public func note(_ url: String, kind: String, picture: Bool = false, since: ContinuousClock.Instant, status: Int?, error: (any Error)? = nil, bytes: Int = -1) {
        let took = ContinuousClock.now - since
        let ms = Double(took.components.seconds) * 1000 + Double(took.components.attoseconds) / 1e15
        let short = Self.shorten(url)
        let said = status.map(String.init) ?? Self.failure(error)
        let e = Entry(at: nowMs() - Int(ms), ms: ms, via: picture ? "page" : "app", kind: kind, host: short.host, path: short.path, status: said, bytes: bytes)
        rings.withLock { if picture { $0.page.push(e) } else { $0.app.push(e) } }
    }

    /// Does a request, and notes how it went.
    public func timing(_ url: String, kind: String, picture: Bool = false, _ ask: () async throws -> (Data, URLResponse)) async throws -> (Data, URLResponse) {
        let since = ContinuousClock.now
        do {
            let (data, response) = try await ask()
            note(url, kind: kind, picture: picture, since: since, status: (response as? HTTPURLResponse)?.statusCode ?? 0, bytes: data.count)
            return (data, response)
        } catch {
            note(url, kind: kind, picture: picture, since: since, status: nil, error: error)
            throw error
        }
    }

    static func failure(_ e: (any Error)?) -> String {
        if e is CancellationError || (e as? URLError)?.code == .cancelled { return "abort" }
        return (e as? URLError)?.code == .timedOut ? "timeout" : "error"
    }

    public func text(version: String, os: String, memory: String, now: Int = nowMs()) -> String {
        let r = rings.withLock { $0 }
        return Self.format(app: r.app.newestFirst, page: r.page.newestFirst, dropped: (r.app.dropped, r.page.dropped), capacity: (r.app.capacity, r.page.capacity),
                           version: version, os: os, memory: memory, now: now)
    }

    // MARK: Shortening

    // Hosts whose first names are an account, a device or a tunnel: only what they share is kept.
    private static let accountHosts = [
        "elfhosted.com", "workers.dev", "fly.dev", "onrender.com", "vercel.app", "netlify.app", "railway.app", "deno.dev", "code.run", "trycloudflare.com",
        "cfargotunnel.com", "ngrok.io", "ngrok.app", "ngrok.dev", "ngrok-free.app", "ngrok-free.dev", "loca.lt", "localtunnel.me", "serveo.net", "ts.net",
        "duckdns.org", "ddns.net", "no-ip.org", "dynu.net", "github.io", "pages.dev", "herokuapp.com", "glitch.me", "replit.app", "repl.co",
    ]
    private static let privateHosts = [".local", ".lan", ".home.arpa", ".internal", ".localdomain", ".home"]

    // What services use for structure. Anything else could be an account's name, a login or a key.
    private static let structure: Set<String> = [
        "api", "apis", "rest", "graphql", "sparql", "v1", "v2", "v3", "v4", "catalog", "catalogs", "addon_catalog", "meta", "stream", "streams", "subtitles", "subtitle",
        "manifest.json", "configure", "search", "find", "discover", "trending", "popular", "images", "image", "img", "t", "p", "w", "original", "w45", "w92", "w154",
        "w185", "w300", "w342", "w500", "w780", "w1280", "h632", "movie", "movies", "tv", "series", "show", "shows", "anime", "episode", "episodes", "season", "seasons",
        "person", "people", "title", "titles", "film", "collection", "collections", "genre", "genres", "keyword", "keywords", "list", "lists", "users", "user", "sync",
        "scrobble", "history", "ratings", "calendars", "calendar", "oauth", "auth", "token", "login", "account", "logo", "logos", "poster", "posters", "background",
        "backdrop", "fanart", "banner", "thumb", "thumbnail", "assets", "static", "cdn", "public", "favicon.ico", "download", "d", "dl", "file", "files", "torrents",
        "torrent", "magnet", "magnets", "unrestrict", "links", "link", "wiki", "wikipedia", "commons", "vi", "embed", "oembed", "watch", "video", "videos", "live",
        "player_api.php", "get.php", "xmltv.php", "epg.xml", "items", "system", "sessions", "stats.json", "status", "health", "info", "events", "event", "schedule",
        "news", "sports", "data", "json", "hls", "proxy", "api-proxy", "src", "node_modules", "@vite", "@fs", "@react-refresh",
    ]

    /// Its host and the first part of its path.
    static func shorten(_ raw: String) -> (host: String, path: String) {
        guard let u = URLComponents(string: raw), let scheme = u.scheme?.lowercased() else { return ("(unreadable address)", "") }
        if scheme == "data" || scheme == "blob" { return ("\(scheme):", "") }
        guard let name = u.host?.lowercased(), !name.isEmpty else { return ("(unreadable address)", "") }
        let usual = ["http": 80, "https": 443, "ws": 80, "wss": 443][scheme]
        let host = (scheme == "https" ? "" : "\(scheme)://") + mask(host: name, port: u.port.flatMap { $0 == usual ? nil : $0 })
        let parts = u.percentEncodedPath.split(separator: "/")
        guard let first = parts.first else { return (host, "/") }
        let plain = first.count <= 4 && first.allSatisfy(\.isASCIIDigit) || structure.contains(first.lowercased())
        return (host, "/\(plain ? String(first) : ":id")\(parts.count > 1 ? "/…" : "")")
    }

    private static func mask(host: String, port: Int?) -> String {
        let bare = host.trimmingCharacters(in: ["[", "]"])
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        let numbers = labels.count == 4 && labels.allSatisfy { (1...3).contains($0.count) && $0.allSatisfy(\.isASCIIDigit) } ? labels.compactMap { Int($0) } : nil
        // Only the port of the streaming server on this Mac is worth showing.
        if host == "localhost" || host.hasSuffix(".localhost") || numbers?.first == 127 || bare == "::1" { return port.map { "localhost:\($0)" } ?? "localhost" }
        if let n = numbers {
            let lan = switch (n[0], n[1]) {
            case (10, _), (192, 168), (172, 16...31), (169, 254), (100, 64...127): true
            default: false
            }
            return lan ? "<lan-ip>" : "<ip>"
        }
        if bare.contains(":") { return ["fc", "fd", "fe8", "fe9", "fea", "feb"].contains(where: bare.hasPrefix) ? "<lan-ip>" : "<ip>" }
        if labels.count < 2 || privateHosts.contains(where: host.hasSuffix) { return "<lan-host>" }
        for shared in accountHosts {
            if host == shared { return shared }
            if host.hasSuffix(".\(shared)") { return "<account>.\(shared)" }
        }
        return labels.map { secret($0) ? ":id" : String($0) }.joined(separator: ".")
    }

    private static func secret(_ label: Substring) -> Bool {
        label.count > 20 || label.contains(where: "=|,;:@%~+".contains) || (label.count >= 16 && (label.allSatisfy(\.isHexDigit) || (label.contains(where: \.isASCIIDigit) && label.contains { $0.isASCII && $0.isLetter })))
    }

    // MARK: Writing

    private static func clock(_ at: Int) -> String { String(isoOf(at).dropFirst(11).prefix(12)) }

    private static func size(_ n: Int) -> String {
        // Halves go up, as toFixed(1) has them.
        func one(_ v: Double) -> String { String(format: "%.1f", (v * 10 + 0.5).rounded(.down) / 10) }
        return n < 0 ? "-" : n < 1024 ? "\(n)B" : n < 1024 * 1024 ? one(Double(n) / 1024) + "KB" : one(Double(n) / 1_048_576) + "MB"
    }

    private static func right(_ s: String, _ n: Int) -> String { String(repeating: " ", count: max(0, n - s.count)) + s }
    private static func left(_ s: String, _ n: Int) -> String { s + String(repeating: " ", count: max(0, n - s.count)) }
    private static func whole(_ ms: Double) -> Int { Int((ms + 0.5).rounded(.down)) }

    private static func line(_ e: Entry) -> String {
        [clock(e.at), right("\(whole(e.ms))ms", 8), left(e.status.isEmpty ? "-" : e.status, 7), left(e.via, 7), left(e.kind, 14), right(size(e.bytes), 8), e.host + e.path].joined(separator: "  ")
    }

    private static func percentile(_ sorted: [Double], _ part: Double) -> Int {
        whole(sorted[min(sorted.count - 1, max(0, Int((part * Double(sorted.count)).rounded(.up)) - 1))])
    }

    static func format(app: [Entry], page: [Entry], dropped: (app: Int, page: Int), capacity: (app: Int, page: Int), version: String, os: String, memory: String, now: Int) -> String {
        let all = (app + page).stableSorted { $0.at > $1.at }
        var out = [
            "Harbor request log", "App: \(version)", "OS: \(os)", "Time: \(isoOf(now))", "Memory: \(memory)",
            "App requests kept: \(app.count) (the last \(capacity.app); \(dropped.app) older ones dropped)",
            "Page loads kept: \(page.count) (the last \(capacity.page); \(dropped.page) older ones dropped)",
            "Addresses are shortened to the host and the first path part; query strings are removed and unknown parts show as :id.",
            "Columns: time (UTC), duration, status, route, method or type, size, address.", "",
        ]
        guard !all.isEmpty else { return (out + ["(no requests recorded yet)"]).joined(separator: "\n") }
        out.append("SLOWEST 40")
        out += all.stableSorted { $0.ms > $1.ms }.prefix(40).map { "  " + line($0) }
        out += ["", "PER HOST (slowest p95 first)", "  count  median     p95  failures  host"]
        var order: [String] = [], hosts: [String: (times: [Double], failures: Int)] = [:]
        for e in all {
            if hosts[e.host] == nil { order.append(e.host) }
            let failed = ["error", "timeout", "abort"].contains(e.status) || Int(e.status).map { $0 >= 400 } ?? false
            hosts[e.host, default: ([], 0)].times.append(e.ms)
            if failed { hosts[e.host]?.failures += 1 }
        }
        let rows = order.map { host in
            let h = hosts[host]!, sorted = h.times.sorted()
            return (host: host, count: sorted.count, median: percentile(sorted, 0.5), p95: percentile(sorted, 0.95), failures: h.failures)
        }
        for r in rows.stableSorted(by: { ($1.p95, $1.count) < ($0.p95, $0.count) }) {
            out.append("  \(right("\(r.count)", 5))  \(right("\(r.median)ms", 6))  \(right("\(r.p95)ms", 6))  \(right("\(r.failures)", 8))  \(r.host)")
        }
        out += ["", "ALL REQUESTS (newest first)"]
        out += all.map { "  " + line($0) }
        return out.joined(separator: "\n")
    }
}

private extension Character { var isASCIIDigit: Bool { isASCII && isNumber } }
