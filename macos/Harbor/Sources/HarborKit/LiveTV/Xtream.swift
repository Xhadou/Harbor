import Foundation

/// A provider's own interface to its channels (src/lib/iptv/xtream.ts, xtream-vod.ts).
public struct Xtream: Sendable {
    public enum Container: String, Sendable { case ts, m3u8 }

    public let creds: XtreamCreds
    let transport: LiveTransport

    public init(_ creds: XtreamCreds, transport: LiveTransport) { self.creds = creds; self.transport = transport }

    struct Caps { var formats: [String]; var streamBase: String }

    // MARK: Asking

    func address(_ action: String? = nil, _ extra: [(String, String)] = []) -> String {
        let all = [("username", creds.username), ("password", creds.password)] + (action.map { [("action", $0)] } ?? []) + extra
        return "\(creds.base)/player_api.php?" + all.map { "\($0.formURLEncoded)=\($1.formURLEncoded)" }.joined(separator: "&")
    }

    private func ask(_ action: String? = nil, _ extra: [(String, String)] = []) async throws -> [UInt8] {
        let b = try await transport.bytes(address(action, extra), agent: "IPTVSmartersPro/3.1.5", accept: "application/json, */*")
        let head = JS.trim(String(decoding: b.prefix(64), as: UTF8.self)).lowercased()
        if ["<!doctype", "<html", "<?xml"].contains(where: head.hasPrefix) {
            throw LiveFailure("Provider returned a webpage instead of data. The account may be expired, or this is not an Xtream server.")
        }
        return b
    }

    private static let notJSON = LiveFailure("Provider returned a non-JSON response. The account may be expired, or this is not an Xtream server.")

    private func json(_ action: String? = nil, _ extra: [(String, String)] = []) async throws -> JSON {
        let b = try await ask(action, extra)
        guard let j = try? JSON(parsing: b) else { throw Self.notJSON }
        return j
    }

    /// The rows of a list, one parsed at a time: whole, a large provider's would take gigabytes.
    private func rows<T>(_ action: String, _ make: (JSON, Int) -> T?) async throws -> [T] {
        try Self.rows(try await ask(action), make)
    }

    /// `part` is handed what was made of each few thousand rows, how many were read and how many there are.
    static func rows<T>(_ b: [UInt8], _ make: (JSON, Int) -> T?, part: (([T], Int, Int) -> Void)? = nil) throws -> [T] {
        let total = part == nil ? 0 : count(b)
        var told = 0
        guard let open = b.firstIndex(where: { $0 > 0x20 && $0 < 0x80 }), b[open] == UInt8(ascii: "[") else {
            guard (try? JSON(parsing: b)) != nil else { throw notJSON }
            return []
        }
        var out: [T] = []
        var i = open + 1, start = i, depth = 0, quoted = false, n = 0
        func take(_ r: Range<Int>) throws {
            guard b[r].contains(where: { $0 > 0x20 }) else { return }
            guard let j = try? JSON(parsing: Array(b[r])) else { throw notJSON }
            if let t = make(j, n) { out.append(t) }
            n += 1
            if let part, n % 2000 == 0, n < total { part(Array(out[told...]), n, total); told = out.count }
        }
        while i < b.count {
            let c = b[i]
            if quoted {
                if c == UInt8(ascii: "\\") { i += 1 } else if c == UInt8(ascii: "\"") { quoted = false }
            } else {
                switch c {
                case UInt8(ascii: "\""): quoted = true
                case UInt8(ascii: "{"), UInt8(ascii: "["): depth += 1
                case UInt8(ascii: "]") where depth == 0:
                    try take(start..<i)
                    return out
                case UInt8(ascii: "}"), UInt8(ascii: "]"): depth -= 1
                case UInt8(ascii: ",") where depth == 0:
                    try take(start..<i)
                    start = i + 1
                default: break
                }
            }
            i += 1
        }
        throw notJSON
    }

    /// How many rows a list has, read without making anything of them.
    private static func count(_ b: [UInt8]) -> Int {
        var depth = 0, quoted = false, skip = false, n = 0
        for c in b {
            if skip { skip = false; continue }
            if quoted {
                if c == UInt8(ascii: "\\") { skip = true } else if c == UInt8(ascii: "\"") { quoted = false }
            } else if c == UInt8(ascii: "\"") { quoted = true } else if c == UInt8(ascii: "{") || c == UInt8(ascii: "[") {
                depth += 1
                if depth == 2, c == UInt8(ascii: "{") { n += 1 }
            } else if c == UInt8(ascii: "}") || c == UInt8(ascii: "]") { depth -= 1 }
        }
        return n
    }

    private func categories(_ action: String) async throws -> [String: String] {
        let pairs = try await rows(action) { c, _ -> (String, String)? in c["category_id"]?.text.given.map { ($0, c["category_name"]?.text ?? "") } }
        return Dictionary(pairs) { $1 }
    }

    // MARK: The account

    func account() async throws -> Caps {
        let j = try await json()
        guard let info = j["user_info"]?.object else { throw LiveFailure("Xtream login did not return account info. Check the server URL.") }
        if info["auth"]?.double == 0 { throw LiveFailure("Xtream rejected these credentials (auth failed). Check the server URL, username, and password.") }
        switch (info["status"]?.text ?? "").lowercased() {
        case "expired": throw LiveFailure("This Xtream account is expired.")
        case "banned": throw LiveFailure("This Xtream account is banned by the provider.")
        case "disabled": throw LiveFailure("This Xtream account is disabled by the provider.")
        default: break
        }
        var base = creds.base
        let server = j["server_info"]
        if server?["server_protocol"]?.text?.lowercased() == "https", let host = WebURL(creds.base)?.hostname {
            func port(_ k: String) -> String? { server?[k]?.text.flatMap { $0 == "0" ? nil : $0.given } }
            let p = JS.trim(port("https_port") ?? port("port") ?? "")
            base = p.isEmpty ? "https://\(host)" : "https://\(host):\(p)"
        }
        return Caps(formats: (info["allowed_output_formats"]?.array ?? []).map { ($0.text ?? "").lowercased() }, streamBase: base)
    }

    static func container(_ wanted: Container, allowed: [String]) -> Container {
        if allowed.isEmpty || allowed.contains(wanted.rawValue) { return wanted }
        return allowed.contains("ts") ? .ts : allowed.contains("m3u8") ? .m3u8 : wanted
    }

    private var who: String { "\(JS.encodeURIComponent(creds.username))/\(JS.encodeURIComponent(creds.password))" }

    // MARK: Channels

    public func channels(baseId: String, container wanted: Container) async throws -> [LiveChannel] {
        let caps = try await account()
        let container = Self.container(wanted, allowed: caps.formats)
        async let named = categories("get_live_categories")
        let streams = try await ask("get_live_streams")
        let names = try await named
        try Task.checkCancellation()
        let out = try Self.rows(streams) { s, _ -> LiveChannel? in
            guard let id = s["stream_id"]?.text else { return nil }
            var attrs = ChannelAttrs()
            if Self.number(s["tv_archive"]) > 0 {
                attrs["catchup"] = "xtream"
                let days = Self.number(s["tv_archive_duration"])
                if days > 0, days.isFinite { attrs["catchup-days"] = JS.string(days) }
            }
            return LiveChannel(id: "\(baseId)::xt::\(id)", tvgId: s["epg_channel_id"]?.string.map(JS.trim).given, name: Self.name(s["name"]) ?? "Stream \(id)",
                               logo: s["stream_icon"]?.string.map(JS.trim).given, group: s["category_id"]?.text.given.flatMap { names[$0] },
                               url: "\(caps.streamBase)/live/\(who)/\(id).\(container.rawValue)", attrs: attrs)
        }
        if out.isEmpty { throw LiveFailure("Logged in to the Xtream server, but it returned no live channels. The account may have no active package.") }
        return out
    }

    private static func number(_ j: JSON?) -> Double {
        guard let t = j?.text else { return 0 }
        return Double(JS.trim(t)) ?? 0
    }

    private static func name(_ j: JSON?) -> String? { j?.string.map { decode($0) }.given }

    /// The next few programmes of one channel, for providers whose whole guide is empty (xtream-short-epg.ts).
    func shortGuide(_ streamId: String) async -> [Programme] {
        guard let j = try? await json("get_short_epg", [("stream_id", streamId), ("limit", "8")]) else { return [] }
        return (j["epg_listings"]?.array ?? []).compactMap { row in
            let from = Self.number(row["start_timestamp"]) * 1000, to = Self.number(row["stop_timestamp"]) * 1000
            guard from.isFinite, to.isFinite, to > from else { return nil }
            return Programme(title: row["title"]?.string.map(Self.decode).given ?? "Untitled", description: row["description"]?.string.map(Self.decode).given, startMs: Int(kotlin: from), endMs: Int(kotlin: to))
        }.stableSorted { $0.startMs < $1.startMs }
    }

    static func streamId(_ ch: LiveChannel) -> String? {
        guard let r = ch.id.range(of: "::xt::", options: .backwards) else { return nil }
        let id = ch.id[r.upperBound...]
        return !id.isEmpty && id.utf8.allSatisfy { $0 >= 0x30 && $0 <= 0x39 } ? String(id) : nil
    }

    // MARK: Films and series

    public typealias Part = @Sendable ([LiveChannel], _ read: Int, _ total: Int) -> Void

    public func films(baseId: String, part: Part? = nil) async throws -> [LiveChannel] {
        async let named = categories("get_vod_categories")
        let rows = try await ask("get_vod_streams")
        let names = try await named
        return try Self.rows(rows, { r, _ in
            guard let id = r["stream_id"]?.text else { return nil }
            if let t = r["stream_type"]?.string.map({ JS.trim($0).lowercased() }), !t.isEmpty, t != "movie", t != "vod" { return nil }
            return LiveChannel(id: "\(baseId)::xtvod::\(id)", name: Self.name(r["name"]) ?? "Movie \(id)", logo: r["stream_icon"]?.string.map(JS.trim).given,
                               group: r["category_id"]?.text.given.flatMap { names[$0] }, url: file("movie", id, r["container_extension"]), attrs: ["tvg-type": "movie"])
        }, part: part)
    }

    public func series(baseId: String, part: Part? = nil) async throws -> [LiveChannel] {
        async let named = categories("get_series_categories")
        let rows = try await ask("get_series")
        let names = try await named
        return try Self.rows(rows, { r, _ in
            guard let id = r["series_id"]?.text else { return nil }
            if let t = r["stream_type"]?.string.map({ JS.trim($0).lowercased() }), !t.isEmpty, t != "series" { return nil }
            return LiveChannel(id: "\(baseId)::xtseries::\(id)", name: Self.name(r["name"]) ?? "Series \(id)", logo: r["cover"]?.string.map(JS.trim).given,
                               group: r["category_id"]?.text.given.flatMap { names[$0] }, url: "", attrs: ["tvg-type": "series", "xtream-series-id": id])
        }, part: part)
    }

    /// The episodes of a series: asked for when it is opened.
    public func episodes(seriesId: String, logo: String?) async throws -> [VodEpisode] {
        let j = try await json("get_series_info", [("series_id", seriesId)])
        var out: [VodEpisode] = []
        // Some servers write the seasons as a list instead of by number.
        let seasons = j["episodes"]?.object?.map { ($0.key, $0.value) } ?? (j["episodes"]?.array ?? []).enumerated().map { (String($0.offset), $0.element) }
        for (key, list) in seasons {
            for ep in list.array ?? [] {
                guard let id = ep["id"]?.text else { continue }
                let season = [Self.number(ep["season"]), Double(key) ?? 0].first { $0 != 0 } ?? 1
                let duration = Self.number(ep["info"]?["duration_secs"])
                out.append(VodEpisode(season: Int(kotlinInt: season), episode: Int(kotlinInt: Self.number(ep["episode_num"])), title: ep["title"]?.string.map(JS.trim).given ?? "",
                                      url: file("series", id, ep["container_extension"]), logo: ep["info"]?["movie_image"]?.string.map(JS.trim).given ?? logo,
                                      durationSec: duration > 0 ? duration : nil, plot: ep["info"]?["plot"]?.string.map(JS.trim).given))
            }
        }
        return out.stableSorted { ($0.season, $0.episode) < ($1.season, $1.episode) }
    }

    private func file(_ kind: String, _ id: String, _ ext: JSON?) -> String {
        let e = JS.trim(ext?.text ?? "")
        return "\(creds.base)/\(kind)/\(who)/\(id)" + (e.isEmpty ? "" : ".\(e)")
    }

    // MARK: Names in base64

    /// Some servers send names in base64 and some don't, without saying: a word that decodes to readable text was.
    static func decode(_ s: String) -> String {
        let raw = JS.trim(s), u = Array(raw.utf8)
        let body = u.prefix { ($0 >= 0x30 && $0 <= 0x39) || ($0 | 0x20 >= 0x61 && $0 | 0x20 <= 0x7A) || $0 == 0x2B || $0 == 0x2F }
        guard !body.isEmpty, u.count % 4 == 0, u.count - body.count <= 2, u[body.count...].allSatisfy({ $0 == 0x3D }), let d = Data(base64Encoded: raw),
              let text = String(validating: d.starts(with: [0xEF, 0xBB, 0xBF]) ? d.dropFirst(3) : d, as: UTF8.self).map(JS.trim), !text.isEmpty,
              !text.utf8.contains(where: { $0 < 0x20 && $0 != 9 && $0 != 10 && $0 != 13 }) else { return raw }
        return text
    }
}
