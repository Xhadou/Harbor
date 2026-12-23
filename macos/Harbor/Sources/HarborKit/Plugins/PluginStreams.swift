import Foundation

/// The video a plugin is asked about (StreamPluginRequest).
public struct PluginRequest: Hashable, Sendable {
    public struct Number: Hashable, Sendable {
        public var id: Int, tv: Bool
        public init(id: Int, tv: Bool) { self.id = id; self.tv = tv }
    }

    public var movie: Bool, id: String, ids: [String], imdbId: String?, tmdb: Number?, title: String, year: Int?, season: Int?, episode: Int?, absoluteEpisode: Int?

    public init(movie: Bool, id: String, ids: [String], imdbId: String?, tmdb: Number?, title: String, year: Int?, season: Int? = nil, episode: Int? = nil, absoluteEpisode: Int? = nil) {
        self.movie = movie; self.id = id; self.ids = ids; self.imdbId = imdbId; self.tmdb = tmdb; self.title = title; self.year = year
        self.season = season; self.episode = episode; self.absoluteEpisode = absoluteEpisode
    }

    /// What "Check it works" asks for.
    public static let sample = PluginRequest(movie: true, id: "tt0137523", ids: ["tt0137523"], imdbId: "tt0137523", tmdb: Number(id: 550, tv: false), title: "Fight Club", year: 1999)

    public func json(_ settings: JSON.Object) -> JSON {
        func n(_ i: Int?) -> JSON { i.map { JSON($0) } ?? .null }
        return ["type": movie ? "movie" : "series", "id": .string(id), "ids": .array(ids.map(JSON.string)), "imdbId": JSON(imdbId),
                "tmdb": tmdb.map { ["id": JSON($0.id), "kind": $0.tv ? "tv" : "movie"] } ?? .null, "title": .string(title), "year": n(year), "season": n(season),
                "episode": n(episode), "absoluteEpisode": n(absoluteEpisode), "settings": .object(settings)]
    }

    /// The first id of "tmdb:movie:550", "tmdb:550:1:2".
    static func tmdb(_ ids: [String], tv: Bool) -> Number? {
        for id in ids { if let m = id.prefixMatch(of: /tmdb:(?:(movie|tv):)?([0-9]+)/), let n = Int(m.2) { return Number(id: n, tv: m.1.map { $0 == "tv" } ?? tv) } }
        return nil
    }

    static func imdb(_ ids: [String]) -> String? { ids.lazy.compactMap { $0.prefixMatch(of: /tt[0-9]+/).map { String($0.0) } }.first }

    /// "tt1:2:3": season 2, episode 3.
    static func episode(_ id: String) -> (season: Int, episode: Int)? {
        guard let m = id.wholeMatch(of: /(?:tt[0-9]+|tmdb:(?:movie:|tv:)?[0-9]+):([0-9]+):([0-9]+)/), let s = Int(m.1), let e = Int(m.2) else { return nil }
        return (s, e)
    }
}

/// What a plugin answers, made into what an addon would have sent (adapter.ts). Nothing of it is
/// trusted: addresses of the home network, headers a player must not send and control characters go.
public struct PluginStreams: Sendable {
    let fence: PluginFence
    public init(fence: PluginFence) { self.fence = fence }

    public func read(_ raw: JSON, for request: PluginRequest, plugin: String) -> [JSON] {
        Array((raw.array ?? raw["streams"]?.array ?? []).lazy.compactMap { $0.object.flatMap { one($0, request, plugin) } }.prefix(150))
    }

    private func one(_ o: JSON.Object, _ request: PluginRequest, _ plugin: String) -> JSON? {
        var url = web(o["url"]), hash = o["infoHash"]?.string.flatMap(Self.hash)
        let index = o["fileIdx"]?.double.flatMap { $0 >= 0 && $0 == $0.rounded() ? $0 : nil }
        var sources = o["sources"]?.array?.compactMap(\.string).filter { $0.utf16.count < 500 } ?? []
        if url == nil, let link = o["url"]?.string.map(JS.trim), link.lowercased().hasPrefix("magnet:"), let m = Self.magnet(link) {
            hash = m.hash
            sources += m.trackers.map { "tracker:\($0)" }
        }
        sources = Array(sources.prefix(40))
        if hash == nil { hash = sources.lazy.compactMap { $0.lowercased().hasPrefix("dht:") ? Self.hash(String($0.dropFirst(4))) : nil }.first }
        if let hash, !sources.contains(where: { $0.hasPrefix("dht:") }) { sources.append("dht:\(hash)") }
        let page = web(o["externalUrl"]), video = clean(o["ytId"], 20)
        if url == nil, hash == nil, page == nil, video == nil { return nil }
        if hash != nil { url = nil }

        let quality = quality(o["quality"]), language = language(o["language"]), provider = clean(o["provider"], 80)
        let name = clean(o["name"], 120) ?? provider ?? plugin, file = clean(o["filename"], 300)
        let title = clean(o["title"]) ?? clean(o["filename"]) ?? name, description = clean(o["description"])
        let size = Self.size(o["size"])
        let told = "\(name) \(title) \(file ?? "") \(description ?? "")"
        let line: String? = if let file, mentions(file, request.title) { file } else if mentions(told, request.title), Self.release.test(told) { nil } else {
            Self.fileName(request, quality: quality, language: language)
        }
        let extra = [quality, language, provider].compactMap { $0 }.joined(separator: " ")
        let about = description ?? (extra.isEmpty ? nil : extra + (size.map { String(format: " %.2f GB", $0 / 1_073_741_824) } ?? ""))

        var hints = JSON.Object()
        hints["filename"] = (line ?? file).map(JSON.string)
        hints["videoSize"] = size.map { JSON($0) }
        hints["bingeGroup"] = clean(o["bingeGroup"], 120).map(JSON.string)
        if let h = headers(o["headers"], for: url) {
            hints["proxyHeaders"] = ["request": .object(h)]
            hints["notWebReady"] = true
        }
        hints["pluginExpiresAt"] = o["expiresAt"]?.double.flatMap { $0 == 0 ? nil : JSON($0) }

        var s = JSON.Object()
        s["name"] = .string(name)
        s["title"] = .string(title + (o["seeders"]?.double.map { "\n👤 \(JS.string(max(0, JS.round($0))))" } ?? ""))
        s["description"] = about.map(JSON.string)
        s["url"] = url.map(JSON.string)
        s["infoHash"] = hash.map(JSON.string)
        s["fileIdx"] = index.map { JSON($0) }
        if !sources.isEmpty { s["sources"] = .array(sources.map(JSON.string)) }
        s["externalUrl"] = page.map(JSON.string)
        s["ytId"] = video.map(JSON.string)
        s["subtitles"] = subtitles(o["subtitles"])
        s["behaviorHints"] = .object(hints)
        return .object(s)
    }

    // MARK: Pieces

    private static let release = JSRegex(#"\b(19|20)\d{2}\b|\bS\d{1,2}E\d{1,3}\b|\d{3,4}p"#, "i")

    private static func hash(_ s: String) -> String? { s.wholeMatch(of: /[0-9a-fA-F]{40}/) == nil ? nil : s.lowercased() }

    static func magnet(_ link: String) -> (hash: String, trackers: [String])? {
        guard let q = link.firstIndex(of: "?") else { return nil }
        let items = link[link.index(after: q)...].split(separator: "&").map { part -> (String, String) in
            let kv = part.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).map { String($0).replacingOccurrences(of: "+", with: " ") }.map { $0.removingPercentEncoding ?? $0 }
            return (kv[0], kv.count > 1 ? kv[1] : "")
        }
        for (k, v) in items where k == "xt" {
            guard let m = v.firstMatch(of: /(?i)urn:btih:([a-zA-Z0-9]+)/) else { continue }
            if let h = hash(String(m.1)) ?? base32(String(m.1)) { return (h, items.filter { $0.0 == "tr" && !$0.1.isEmpty }.map(\.1)) }
        }
        return nil
    }

    private static func base32(_ s: String) -> String? {
        guard s.utf8.count == 32 else { return nil }
        let letters = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567".utf8)
        var out: [UInt8] = [], held: UInt32 = 0, bits = 0
        for c in s.uppercased().utf8 {
            guard let v = letters.firstIndex(of: c) else { return nil }
            held = held << 5 | UInt32(v)
            bits += 5
            if bits >= 8 { bits -= 8; out.append(UInt8(truncatingIfNeeded: held >> UInt32(bits))) }
        }
        return out.map { String(format: "%02x", $0) }.joined()
    }

    private func clean(_ j: JSON?, _ most: Int = 400) -> String? {
        let s: String
        switch j {
        case .string(let t): s = t
        case .bool(let b): s = "\(b)"
        case .number: s = j?.double.map(JS.string) ?? ""
        case .array(let a): s = a.map { $0.text ?? "" }.joined(separator: ",")
        default: return nil
        }
        let u = JS.trim(s.utf16.filter { $0 > 0x1f && $0 != 0x7f })
        let text = String(decoding: u.prefix(most), as: UTF16.self)
        return u.isEmpty || String(decoding: u, as: UTF16.self).contains("[object") ? nil : text
    }

    private func web(_ j: JSON?) -> String? {
        guard let s = clean(j, 4000), s.lowercased().hasPrefix("http://") || s.lowercased().hasPrefix("https://") else { return nil }
        return try? fence.allow(s).absoluteString
    }

    private func headers(_ j: JSON?, for url: String?) -> JSON.Object? {
        let never: Set<String> = ["host", "content-length", "connection", "transfer-encoding", "keep-alive", "te", "upgrade"]
        func host(_ s: String?) -> String? { s.flatMap { URL(string: $0)?.host()?.lowercased() } }
        var out = JSON.Object()
        for (name, v) in j?.object ?? JSON.Object() {
            let key = JS.trim(name).lowercased()
            guard key.wholeMatch(of: /[a-z0-9\-]+/) != nil, !never.contains(key), !key.hasPrefix("x-harbor"), let raw = v.string else { continue }
            let value = String(decoding: JS.trim(raw.utf16.filter { $0 > 0x1f && $0 != 0x7f }), as: UTF16.self)
            if value.isEmpty || value.contains(",") { continue }
            if key == "referer" || key == "origin", !PluginFence.sameSite(host(value), host(url)) { continue }
            out[key.split(separator: "-", omittingEmptySubsequences: false).map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: "-")] = .string(String(value.prefix(2000)))
            if out.count >= 24 { break }
        }
        return out.isEmpty ? nil : out
    }

    static func size(_ j: JSON?) -> Double? {
        if let n = j?.double { return n > 0 ? JS.round(n) : nil }
        guard let m = j?.string?.firstMatch(of: /(?i)([\d.,]+)\s*(tb|gb|mb|kb|b)\b/), let n = JS.parseFloat(m.1.split(separator: ",", maxSplits: 1, omittingEmptySubsequences: false).joined(separator: ".")) else { return nil }
        let power = ["b": 0.0, "kb": 1, "mb": 2, "gb": 3, "tb": 4][m.2.lowercased()]!
        return JS.round(n * pow(1024, power))
    }

    private func quality(_ j: JSON?) -> String? {
        guard let s = clean(j, 40) else { return nil }
        if let m = s.firstMatch(of: /(?i)(2160p|4k|1440p|1080p|720p|480p|360p)/) { return m.1.lowercased() == "4k" ? "2160p" : String(m.1) }
        return s.firstMatch(of: /(?i)\b(hd|fhd|full\s*hd)\b/) == nil ? nil : "1080p"
    }

    private func language(_ j: JSON?) -> String? {
        let all = (j?.array ?? (j.map { [$0] } ?? [])).compactMap { clean($0, 24) }
        return all.isEmpty ? nil : all.prefix(4).joined(separator: " ")
    }

    private func subtitles(_ j: JSON?) -> JSON? {
        let out = (j?.array ?? []).prefix(40).compactMap { s -> JSON? in
            guard let url = web(s["url"]) else { return nil }
            var o = JSON.Object([("url", .string(url))])
            o["lang"] = clean(s["lang"] ?? s["language"], 24).map(JSON.string)
            o["id"] = clean(s["id"], 80).map(JSON.string)
            return .object(o)
        }
        return out.isEmpty ? nil : .array(Array(out))
    }

    private func mentions(_ text: String, _ title: String) -> Bool {
        let small: Set<String> = ["the", "and", "of", "a", "an", "to", "in", "on", "for", "vs", "with"]
        let words = title.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { $0.utf16.count >= 2 && !small.contains($0) }
        let text = text.lowercased()
        return words.isEmpty || Double(words.count { text.contains($0) }) >= (Double(words.count) * 0.6).rounded(.up)
    }

    /// The name a release of it would have, for the ranking to read.
    static func fileName(_ r: PluginRequest, quality: String?, language: String?) -> String {
        func two(_ n: Int) -> String { n < 10 ? "0\(n)" : "\(n)" }
        var parts = [JS.trim(r.title.replacingOccurrences(of: "/", with: " ").replacingOccurrences(of: "\\", with: " "))]
        if r.movie { if let y = r.year, y != 0 { parts.append("(\(y))") } } else if let s = r.season, let e = r.episode { parts.append("S\(two(s))E\(two(e))") } else if let e = r.absoluteEpisode { parts.append("E\(two(e))") }
        return (parts + [quality, language].compactMap { $0 }).joined(separator: " ")
    }
}
