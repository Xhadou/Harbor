import Foundation

/// What someone wrote, as runs of text. AniList sends HTML by strangers: only its words, its emphasis and
/// its http links are taken over, a picture or a video becomes a link to it, and nothing else of it is kept.
public struct CommentText: Hashable, Sendable {
    public struct Run: Hashable, Sendable {
        public var text: String
        public var bold = false
        public var italic = false
        public var struck = false
        public var code = false
        public var quoted = false
        public var spoiler = false
        public var link: String?
    }
    public var runs: [Run]

    /// Trakt's words are plain but for what stands between [spoiler] and [/spoiler].
    public init(plain: String) {
        let t = plain.trimmed
        var out: [Run] = [], at = t.startIndex
        for m in t.matches(of: /(?is)\[spoiler\](.*?)\[\/spoiler\]/) {
            if at < m.range.lowerBound { out.append(Run(text: String(t[at..<m.range.lowerBound]))) }
            if !m.output.1.isEmpty { out.append(Run(text: String(m.output.1), spoiler: true)) }
            at = m.range.upperBound
        }
        if at < t.endIndex || out.isEmpty { out.append(Run(text: String(t[at...]))) }
        runs = out
    }

    public var plain: String { runs.map(\.text).joined() }
    public var hidesSome: Bool { runs.contains(where: \.spoiler) }

    public init(html: String) {
        var out: [Run] = [], open: [(name: String, run: Run)] = [], now = Run(text: ""), skipping: String?
        var rest = html[...]

        func breaks(_ n: Int) {
            let ending = out.last?.text.reversed().prefix { $0 == "\n" }.count ?? n
            guard !out.isEmpty, ending < n else { return }
            var r = now; r.text = String(repeating: "\n", count: n - ending); r.link = nil
            out.append(r)
        }
        func say(_ raw: Substring) {
            guard skipping == nil else { return }
            var t = Self.unescaped(String(raw)).replacing(/[ \t\r\n]+/, with: " ")
            if out.isEmpty || out.last!.text.last?.isWhitespace == true { t = String(t.drop { $0 == " " }) }
            guard !t.isEmpty else { return }
            var r = now; r.text = t
            if var last = out.last, { last.text = ""; var a = r; a.text = ""; return last == a }() { out[out.count - 1].text += t } else { out.append(r) }
        }
        func link(_ address: String?) -> String? {
            guard let a = address.map({ Self.unescaped($0).trimmed }), let u = URL(string: a), ["http", "https"].contains(u.scheme?.lowercased() ?? ""), u.host() != nil else { return nil }
            return a
        }

        while let lt = rest.firstIndex(of: "<") {
            say(rest[..<lt])
            guard let gt = rest[lt...].firstIndex(of: ">") else { rest = rest[rest.endIndex...]; break }
            let tag = rest[rest.index(after: lt)..<gt]
            rest = rest[rest.index(after: gt)...]
            let closing = tag.hasPrefix("/")
            let name = tag.drop { $0 == "/" }.prefix { $0.isLetter || $0.isNumber }.lowercased()
            if let s = skipping { if closing, name == s { skipping = nil }; continue }
            if ["script", "style", "svg", "iframe", "object", "form"].contains(name) { if !closing, !tag.hasSuffix("/") { skipping = name }; continue }
            switch name {
            case "br": var r = now; r.text = "\n"; r.link = nil; out.append(r); continue
            case "img", "video", "source":
                if !closing, let to = link(Self.attribute("src", tag)) { var r = now; r.text = to; r.link = to; if out.last?.text.last?.isWhitespace == false { r.text = " " + r.text }; out.append(r) }
                continue
            case "p", "div", "blockquote", "ul", "ol", "pre", "h1", "h2", "h3", "h4", "h5", "center": breaks(name == "div" ? 1 : 2)
            case "li": breaks(1); if !closing { say("• ") }; continue
            case "hr": breaks(2); continue
            default: break
            }
            if closing {
                if let i = open.lastIndex(where: { $0.name == name }) { now = open[i].run; open.removeSubrange(i...) }
            } else if !tag.hasSuffix("/") {
                open.append((name, now))
                switch name {
                case "b", "strong", "h1", "h2", "h3", "h4", "h5": now.bold = true
                case "i", "em": now.italic = true
                case "del", "s", "strike": now.struck = true
                case "code", "pre": now.code = true
                case "blockquote": now.quoted = true
                case "a": now.link = link(Self.attribute("href", tag))
                case "span": if Self.attribute("class", tag)?.contains("spoiler") == true { now.spoiler = true }
                default: break
                }
            }
        }
        say(rest)
        while let last = out.last, last.text.allSatisfy(\.isWhitespace) { out.removeLast() }
        if let last = out.indices.last { out[last].text = String(out[last].text.reversed().drop { $0.isWhitespace }.reversed()) }
        runs = out
    }

    private static func attribute(_ name: String, _ tag: Substring) -> String? {
        guard let r = try? Regex("(?i)\\s\(name)\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)'|([^\\s>]+))"), let m = tag.firstMatch(of: r) else { return nil }
        return (1...3).lazy.compactMap { m.output[$0].substring.map(String.init) }.first
    }

    private static let names: [String: String] = ["amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ", "hellip": "…", "mdash": "—", "ndash": "–", "lsquo": "‘", "rsquo": "’", "ldquo": "“", "rdquo": "”"]

    static func unescaped(_ s: String) -> String {
        guard s.contains("&") else { return s }
        return s.replacing(/&(#[xX]?[0-9a-fA-F]+|[a-zA-Z]+);/) { m in
            let e = m.output.1
            guard e.hasPrefix("#") else { return names[String(e)] ?? String(m.output.0) }
            let hex = e.dropFirst().first.map { $0 == "x" || $0 == "X" } ?? false
            return UInt32(e.dropFirst(hex ? 2 : 1), radix: hex ? 16 : 10).flatMap(Unicode.Scalar.init).map { String(Character($0)) } ?? ""
        }
    }
}
