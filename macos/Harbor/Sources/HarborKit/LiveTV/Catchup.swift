import Foundation

/// Watching what a channel already showed (src/lib/iptv/catchup.ts): each server wants the time its own way.
public enum Catchup: String, Sendable {
    case `default`, append, shift, flussonic, xtream

    private static let xtreamLive = JSRegex(#"^(https?:\/\/[^/]+)\/(?:live\/)?([^/]+)\/([^/]+)\/(\d+)\.(\w+)(?:\?|$)"#, "i")

    public init?(_ ch: LiveChannel) {
        switch JS.trim(JS.lowercased(ch.attrs["catchup"].given ?? ch.attrs["catchup-type"].given ?? "")) {
        case "flussonic", "fs": self = .flussonic
        case "xc", "xtream": self = .xtream
        case "append": self = .append
        case "shift", "timeshift": self = .shift
        case "default": self = .default
        default:
            if ch.catchupSource.given != nil { self = .default } else if Self.xtreamLive.test(ch.url) { self = .xtream } else { return nil }
        }
    }

    /// The address of `ch` as it was from `startMs` to `endMs`; nil when it keeps nothing.
    public static func url(_ ch: LiveChannel, startMs: Int, endMs: Int, nowMs: Int) -> String? {
        guard let type = Catchup(ch) else { return nil }
        func seconds(_ ms: Int) -> Int { Int((Double(ms) / 1000).rounded(.down)) }
        let start = seconds(startMs), end = seconds(endMs), now = seconds(nowMs)
        let duration = max(60, end - start)
        if type == .flussonic { return flussonic(ch.url, start, duration) }
        if type == .xtream {
            let h = JSHaystack(ch.url)
            guard let m = xtreamLive.firstMatch(h) else { return nil }
            func part(_ i: Int) -> String { h.string(m.range(i)!) }
            return "\(part(1))/timeshift/\(part(2))/\(part(3))/\((duration + 59) / 60)/\(clock("Y-m-d:H-M", start))/\(part(4)).ts"
        }
        let joint = ch.url.contains("?") ? "&" : "?"
        guard let source = ch.catchupSource.given else { return "\(ch.url)\(joint)utc=\(start)&lutc=\(now)" }
        if LiveAddress.isWeb(source) { return fill(source, start, end, now, duration) }
        let leading = source.hasPrefix("?") || source.hasPrefix("&")
        return ch.url + (leading ? "" : joint) + fill(leading ? String(source.dropFirst()) : source, start, end, now, duration)
    }

    private static func clock(_ format: String, _ seconds: Int) -> String {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        let d = c.dateComponents([.year, .month, .day, .hour, .minute, .second], from: Date(timeIntervalSince1970: Double(seconds)))
        func two(_ n: Int?) -> String { String(format: "%02d", n ?? 0) }
        return format.map { ch in
            switch ch {
            case "Y": String(d.year ?? 0)
            case "m": two(d.month)
            case "d": two(d.day)
            case "H": two(d.hour)
            case "M": two(d.minute)
            case "S": two(d.second)
            default: String(ch)
            }
        }.joined()
    }

    private static let dollarClock = JSRegex(#"\$\{(start|utc):([^}]+)\}"#, "gi")
    private static let plainClock = JSRegex(#"\{(?:utc|start):([^}]+)\}"#, "gi")
    private static let dollar = JSRegex(#"\$\{(\w[\w-]*)\}"#, "gi")
    private static let plain = JSRegex(#"\{(\w[\w-]*)\}"#, "gi")

    private static func fill(_ template: String, _ start: Int, _ end: Int, _ now: Int, _ duration: Int) -> String {
        func word(_ k: String) -> String? {
            switch k.lowercased() {
            case "start", "utc", "timestamp": String(start)
            case "end", "utcend": String(end)
            case "now", "lutc", "timenow": String(now)
            case "duration", "dur": String(duration)
            case "offset": String(max(0, now - start))
            case "duration-minutes": String((duration + 59) / 60)
            default: nil
            }
        }
        var out = dollarClock.replacing(in: template) { h, m in clock(h.string(m.range(2)!), start) }
        out = plainClock.replacing(in: out) { h, m in clock(h.string(m.range(1)!), start) }
        out = dollar.replacing(in: out) { h, m in word(h.string(m.range(1)!)) }
        return plain.replacing(in: out) { h, m in word(h.string(m.range(1)!)) }
    }

    private static let file = JSRegex(#"^(.*)\/([^/]+)\.(m3u8|ts|mpd)$"#, "i")

    private static func flussonic(_ base: String, _ start: Int, _ duration: Int) -> String {
        let q = base.firstIndex(of: "?") ?? base.endIndex
        let path = String(base[..<q]), query = String(base[q...])
        let h = JSHaystack(path)
        if let m = file.firstMatch(h) {
            let name = h.string(m.range(2)!)
            return "\(h.string(m.range(1)!))/\(name == "mpegts" || name == "mono" ? "index" : name)-\(start)-\(duration).\(h.string(m.range(3)!))\(query)"
        }
        return "\(XtreamCreds.withoutSlashes(path))/archive-\(start)-\(duration).ts\(query)"
    }
}

extension JSRegex {
    /// `text.replace(/…/g, f)`; nil from `f` leaves the match.
    func replacing(in s: String, _ f: (JSHaystack, JSMatch) -> String?) -> String {
        let h = JSHaystack(s)
        var out = "", from = 0
        for m in allMatches(h) {
            out += h.string(from..<m.start) + (f(h, m) ?? h.string(m.start..<m.end))
            from = m.end
        }
        return from == 0 ? s : out + h.string(from..<h.count)
    }
}
