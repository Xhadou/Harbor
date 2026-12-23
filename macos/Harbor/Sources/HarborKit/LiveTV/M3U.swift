import Foundation

/// M3U playlists (src/lib/iptv/m3u.ts, export.ts). Read as bytes, line by line: they run to tens of megabytes.
public enum M3U {
    public static func parse(_ text: String, baseId: String) -> [LiveChannel] { parse(Array(text.utf8), baseId: baseId) }

    public static func parse(_ bytes: [UInt8], baseId: String) -> [LiveChannel] {
        bytes.withUnsafeBufferPointer { b in
            var out: [LiveChannel] = []
            var pending: Entry?
            var sticky: String?
            var i = 0
            while i < b.count {
                while i < b.count, b[i] == 0x0A || b[i] == 0x0D { i += 1 }
                let start = i
                while i < b.count, b[i] != 0x0A, b[i] != 0x0D { i += 1 }
                let line = trim(b, start..<i)
                if line.isEmpty { continue }
                if b[line.lowerBound] == UInt8(ascii: "#") {
                    if starts(b, line, "#EXTINF:") {
                        pending = entry(b, line.dropping(8))
                    } else if starts(b, line, "#EXTGRP:") {
                        let g = string(b, trim(b, line.dropping(8)))
                        sticky = g.isEmpty ? nil : g
                        pending?.attrs["group-title"] = g
                    } else if pending != nil, starts(b, line, "#EXTVLCOPT:") {
                        vlcOption(string(b, line.dropping(11)), &pending!.attrs)
                    } else if pending != nil, starts(b, line, "#KODIPROP:") {
                        kodiOption(string(b, line.dropping(10)), &pending!.attrs)
                    }
                    continue
                }
                let pipe = line.first { b[$0] == UInt8(ascii: "|") }
                let url = string(b, line.lowerBound..<(pipe ?? line.upperBound))
                var e = pending ?? Entry(title: url)
                pending = nil
                if let pipe { pipeOptions(string(b, (pipe + 1)..<line.upperBound), &e.attrs) }
                let index = out.count
                let tvgName = e.attrs["tvg-name"].given
                let name = tvgName ?? e.title.given ?? "Channel \(index)"
                if isDecoration(name) { continue }
                let tvgId = e.attrs["tvg-id"].given ?? e.attrs["tvg-chno"].given
                out.append(LiveChannel(
                    id: "\(baseId)::\(tvgId ?? tvgName ?? e.title.given ?? "ch-\(index)")::\(index)", tvgId: tvgId, name: name,
                    logo: e.attrs["tvg-logo"].given ?? e.attrs["logo"].given, group: e.attrs["group-title"].given ?? e.attrs["group"].given ?? sticky,
                    url: url, catchupSource: e.attrs["catchup-source"].given ?? e.attrs["catchup"].given, durationSec: e.duration, attrs: e.attrs))
            }
            return out
        }
    }

    private struct Entry {
        var duration: Double?
        var title: String
        var attrs = ChannelAttrs()
    }

    private typealias Bytes = UnsafeBufferPointer<UInt8>
    private static let quote = UInt8(ascii: "\"")

    private static func string(_ b: Bytes, _ r: Range<Int>) -> String { String(decoding: b[r], as: UTF8.self) }

    private static func starts(_ b: Bytes, _ r: Range<Int>, _ s: StaticString) -> Bool {
        r.count >= s.utf8CodeUnitCount && memcmp(b.baseAddress! + r.lowerBound, s.utf8Start, s.utf8CodeUnitCount) == 0
    }

    /// How many bytes of whitespace start at `i`, as JavaScript counts whitespace; 0 for none.
    private static func space(_ b: Bytes, _ i: Int, _ end: Int) -> Int {
        let c = b[i]
        if c < 0x80 { return c == 0x20 || (c >= 0x09 && c <= 0x0D) ? 1 : 0 }
        if c == 0xC2 { return i + 1 < end && b[i + 1] == 0xA0 ? 2 : 0 }
        guard c == 0xE1 || c == 0xE2 || c == 0xE3 || c == 0xEF, i + 2 < end else { return 0 }
        let v = UInt16(c & 0x0F) << 12 | UInt16(b[i + 1] & 0x3F) << 6 | UInt16(b[i + 2] & 0x3F)
        return JS.isWhiteSpace(v) ? 3 : 0
    }

    private static func trim(_ b: Bytes, _ r: Range<Int>) -> Range<Int> {
        var a = r.lowerBound, z = r.upperBound
        while a < z, case let n = space(b, a, z), n > 0 { a += n }
        while z > a {
            if b[z - 1] < 0x80 { if space(b, z - 1, z) == 0 { break } else { z -= 1; continue } }
            if z - 2 >= a, space(b, z - 2, z) == 2 { z -= 2 } else if z - 3 >= a, space(b, z - 3, z) == 3 { z -= 3 } else { break }
        }
        return a..<z
    }

    /// `-1 tvg-id="a" group-title="B, C",Name`.
    private static func entry(_ b: Bytes, _ r: Range<Int>) -> Entry {
        let comma = titleComma(b, r)
        var e = Entry(title: comma.map { string(b, trim(b, ($0 + 1)..<r.upperBound)) } ?? "")
        let end = comma ?? r.upperBound
        var words: [Range<Int>] = []
        var i = r.lowerBound
        while i < end {
            let n = space(b, i, end)
            if n > 0 { i += n; continue }
            let from = i
            while i < end, space(b, i, end) == 0 { i += 1 }
            words.append(from..<i)
        }
        var w = 0
        while w < words.count {
            let word = words[w]
            guard let eq = word.first(where: { b[$0] == UInt8(ascii: "=") }) else {
                if w == 0, let n = JS.parseFloat(string(b, word)), n > 0 { e.duration = n }
                w += 1
                continue
            }
            var value = string(b, (eq + 1)..<word.upperBound)
            if eq + 1 < word.upperBound, b[eq + 1] == quote {
                var quotes = b[(eq + 1)..<word.upperBound].reduce(0) { $0 + ($1 == quote ? 1 : 0) }
                var length = word.upperBound - eq - 1
                // A value goes on over the words after it until its quote is closed.
                while !(length >= 2 && b[words[w].upperBound - 1] == quote && quotes % 2 == 0), w + 1 < words.count {
                    w += 1
                    value += " " + string(b, words[w])
                    quotes += b[words[w]].reduce(0) { $0 + ($1 == quote ? 1 : 0) }
                    length += 1 + words[w].count
                }
                value = unquoted(value)
            }
            e.attrs[JS.lowercased(string(b, word.lowerBound..<eq))] = value
            w += 1
        }
        return e
    }

    /// One quote off each end.
    private static func unquoted(_ s: String) -> String {
        var u = s.utf8[...]
        if u.first == quote { u = u.dropFirst() }
        if u.last == quote { u = u.dropLast() }
        return String(Substring(u))
    }

    /// The comma the title starts after: the first one past the last closed quote, else the first outside quotes.
    private static func titleComma(_ b: Bytes, _ r: Range<Int>) -> Int? {
        var inside = false
        var closed: Int?
        for i in r where b[i] == quote {
            if inside { closed = i }
            inside.toggle()
        }
        func first(from: Int) -> Int? {
            var inside = false
            var i = from
            while i < r.upperBound {
                if b[i] == quote { inside.toggle() } else if b[i] == UInt8(ascii: ","), !inside { return i }
                i += 1
            }
            return nil
        }
        return first(from: closed.map { $0 + 1 } ?? r.lowerBound) ?? first(from: r.lowerBound)
    }

    private static func isDecoration(_ name: String) -> Bool {
        !name.unicodeScalars.contains { c in
            if c.isASCII { return (c.value >= 0x30 && c.value <= 0x39) || (c.value | 0x20 >= 0x61 && c.value | 0x20 <= 0x7A) }
            switch c.properties.generalCategory {
            case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter, .decimalNumber, .letterNumber, .otherNumber: return true
            default: return false
            }
        }
    }

    private static func pair(_ s: String) -> (String, String)? {
        guard let eq = s.utf8.firstIndex(of: UInt8(ascii: "=")) else { return nil }
        return (JS.lowercased(JS.trim(String(s[..<eq]))), JS.trim(String(s[s.utf8.index(after: eq)...])))
    }

    private static func vlcOption(_ rest: String, _ attrs: inout ChannelAttrs) {
        guard let (k, raw) = pair(rest) else { return }
        let v = unquoted(raw)
        if v.isEmpty { return }
        if k == "http-user-agent" { attrs["vlcopt-user-agent"] = v } else if k == "http-referrer" { attrs["vlcopt-referrer"] = v }
    }

    private static func kodiOption(_ rest: String, _ attrs: inout ChannelAttrs) {
        guard let (k, v) = pair(rest), !v.isEmpty else { return }
        if k == "inputstream.adaptive.license_type" { attrs["kodiprop-license-type"] = v }
        if k == "inputstream.adaptive.license_key" { attrs["kodiprop-license-key"] = v }
    }

    /// `http://…|User-Agent=…&Referer=…`.
    private static func pipeOptions(_ rest: String, _ attrs: inout ChannelAttrs) {
        for part in JS.split(rest, "&") {
            guard let (k, raw) = pair(part) else { continue }
            let v = JS.decodeURIComponent(raw) ?? raw
            if v.isEmpty { continue }
            let to = switch k {
            case "user-agent": "vlcopt-user-agent"
            case "referer", "referrer": "vlcopt-referrer"
            case "cookie": "vlcopt-cookie"
            default: ""
            }
            if !to.isEmpty, attrs[to].given == nil { attrs[to] = v }
        }
    }

    // MARK: The guide's address

    public static func isPlaylist(_ text: [UInt8]) -> Bool {
        text.withUnsafeBufferPointer { b in
            let r = trim(b, 0..<min(b.count, 4096))
            return starts(b, r, "#EXTM3U")
        }
    }

    private static let headerLine = JSRegex(#"^#EXTM3U(?:\s|$)"#, "i")
    private static let headerAttrs = ["url-tvg", "x-tvg-url", "tvg-url"].map { JSRegex(#"(?:^|\s)\#($0)\s*=\s*(?:"([^"]*)"|'([^']*)')"#, "gi") }

    /// The guides a playlist names on its first line.
    public static func headerGuideUrls(_ text: [UInt8], base: String? = nil) -> [String] {
        let line = JS.trim(String(decoding: text.prefix(64 * 1024).prefix { $0 != 0x0A }, as: UTF8.self))
        let h = JSHaystack(line)
        guard headerLine.test(h) else { return [] }
        var urls: [String] = []
        for re in headerAttrs {
            for m in re.allMatches(h) {
                for raw in JS.split((m.range(1) ?? m.range(2)).map(h.string) ?? "", ",") {
                    let v = JS.trim(raw)
                    guard !v.isEmpty, let u = WebURL(v, base: base), u.scheme == "http" || u.scheme == "https", !urls.contains(u.text) else { continue }
                    urls.append(u.text)
                }
            }
        }
        return urls
    }

    /// Where an Xtream server keeps the guide of a playlist address of its.
    public static func derivedGuideUrls(_ playlistUrl: String) -> [String] {
        guard let u = WebURL(playlistUrl), u.path.hasSuffix("get.php") || u.path.hasSuffix("player_api.php"),
              let name = u.parameter("username").given, let password = u.parameter("password").given else { return [] }
        let who = "username=\(name.formURLEncoded)&password=\(password.formURLEncoded)"
        return ["\(u.origin)/xmltv.php?\(who)", "\(u.origin)/get.php?\(who)&type=epg"]
    }

    // MARK: Writing one

    private static let kept: Set<String> = [
        "tvg-id", "tvg-name", "tvg-logo", "tvg-chno", "tvg-shift", "tvg-language", "tvg-country", "group-title", "catchup", "catchup-source", "catchup-days", "duration",
    ]

    public static func write(_ channels: [LiveChannel], epgUrl: String?) -> String {
        func escaped(_ s: String) -> String { s.replacingOccurrences(of: "\"", with: "\\\"") }
        var out = epgUrl.given.map { "#EXTM3U url-tvg=\"\(escaped($0))\"" } ?? "#EXTM3U"
        out += "\n"
        for ch in channels {
            var a: [(String, String)] = []
            if let v = ch.tvgId.given { a.append(("tvg-id", v)) }
            if let v = ch.logo.given { a.append(("tvg-logo", v)) }
            if let v = ch.group.given { a.append(("group-title", v)) }
            if let v = ch.catchupSource.given {
                let kind = ch.attrs["catchup"].given
                if kind == nil || kind == "default" { a.append(("catchup", "default")) }
                a.append(("catchup-source", v))
            }
            for p in ch.attrs.pairs where kept.contains(p.key.lowercased()) && !a.contains(where: { $0.0 == p.key.lowercased() }) { a.append((p.key, p.value)) }
            let duration = ch.durationSec.flatMap { $0 > 0 ? JS.string($0) : nil } ?? "-1"
            out += "#EXTINF:\(duration)" + a.map { " \($0.0)=\"\(escaped($0.1))\"" }.joined() + ",\(ch.name)\n\(ch.url)\n"
        }
        return out
    }

    private static let unsafeName = JSRegex("[^a-z0-9-]+", "gi")

    public static func fileName(_ playlist: String, date: Date = Date()) -> String {
        let h = JSHaystack(JS.trim(playlist))
        var safe = "", from = 0
        for m in unsafeName.allMatches(h) { safe += h.string(from..<m.start) + "-"; from = m.end }
        safe = (safe + h.string(from..<h.count)).trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return "\(safe.isEmpty ? "playlist" : safe)-\(date.formatted(.iso8601.year().month().day())).m3u"
    }
}

extension Range<Int> {
    fileprivate func dropping(_ n: Int) -> Range<Int> { (lowerBound + n)..<upperBound }
}

extension Optional where Wrapped == String {
    /// JavaScript's `value || …`: an empty string is none.
    var given: String? { self?.isEmpty == false ? self : nil }
}
extension String {
    var given: String? { isEmpty ? nil : self }
}
