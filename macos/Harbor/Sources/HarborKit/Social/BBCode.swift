import Foundation

// What people write about themselves is marked up with [b], [i], [quote] and so on (bbcode.ts).
// Pictures, films and players put into it become links: nothing of a stranger's choosing is
// loaded by looking at their page.

public struct MarkedText: Hashable, Sendable {
    public struct Run: Hashable, Sendable {
        public var text: String
        public var bold = false, italic = false, underlined = false, struck = false, code = false, heading = false, quote = false
        /// "#rrggbb" or a colour's name.
        public var color: String?
        /// Against the text around it.
        public var scale = 1.0
        public var link: String?
        init(_ text: String) { self.text = text }
    }

    public private(set) var runs: [Run] = []
    public var isEmpty: Bool { runs.allSatisfy { $0.text.isBlank } }
    public var plain: String { runs.map(\.text).joined() }

    private static let scales = [0.85, 0.85, 1, 1.15, 1.4, 1.7, 2.1, 2.6]
    private static let colors: Set<String> = ["red", "orange", "yellow", "green", "teal", "cyan", "blue", "indigo", "violet", "purple", "pink", "magenta", "brown", "gray", "grey", "black", "white", "gold", "silver", "crimson", "coral", "salmon", "lime", "olive", "navy", "maroon"]
    /// Addresses that hide where they lead.
    private static let hiding: Set<String> = ["bit.ly", "tinyurl.com", "t.co", "goo.gl", "ow.ly", "buff.ly", "is.gd", "cutt.ly", "rebrand.ly", "shorturl.at", "rb.gy", "adf.ly", "grabify.link", "iplogger.org", "iplogger.com", "blasze.tk"]
    private static let deepest = 12

    static func link(_ raw: String) -> String? {
        guard let u = URLComponents(string: raw.trimmed), let s = u.scheme?.lowercased(), s == "http" || s == "https", let host = u.host?.lowercased(), !host.isEmpty, u.user == nil else { return nil }
        return hiding.contains(host.hasPrefix("www.") ? String(host.dropFirst(4)) : host) ? nil : raw.trimmed
    }

    private struct Open { var tag: String; var arg: String?; var from: Int }

    public init(_ input: String) {
        let invisible: Set<Unicode.Scalar> = ["\u{061C}", "\u{2060}", "\u{2061}", "\u{2062}", "\u{2063}", "\u{2064}", "\u{FEFF}"]
        let scalars = input.unicodeScalars.filter { s in !invisible.contains(s) && !(0x200B...0x200F).contains(s.value) && !(0x202A...0x202E).contains(s.value) && !(0x2066...0x2069).contains(s.value) }.prefix(20_000)
        var text = String(String.UnicodeScalarView(scalars)).replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        text.replace(/\n{3,}/, with: "\n\n")
        let tags = /\[(\/?)(b|i|u|s|h|quote|code|list|color|size|url|img|youtube|spotify|video|media)(?:=([^\]\n]*))?\]|\[\*\]/.ignoresCase()
        var stack: [Open] = [], at = text.startIndex
        for m in text.matches(of: tags) {
            add(String(text[at..<m.range.lowerBound]), linked: !stack.contains { $0.tag == "url" || $0.tag == "code" })
            at = m.range.upperBound
            guard let tag = m.output.2.map({ $0.lowercased() }) else {
                if stack.contains(where: { $0.tag == "list" }) { newLine(); add("•  ") } else { add("[*]") }
                continue
            }
            if m.output.1 == "/" {
                guard stack.contains(where: { $0.tag == tag }) else { add(String(m.output.0)); continue }
                while let o = stack.popLast() { close(o); if o.tag == tag { break } }
            } else if stack.count >= Self.deepest { add(String(m.output.0)) } else {
                if ["h", "quote", "list"].contains(tag) { newLine() }
                stack.append(Open(tag: tag, arg: m.output.3.map(String.init), from: runs.count))
            }
        }
        add(String(text[at...]), linked: !stack.contains { $0.tag == "url" || $0.tag == "code" })
        while let o = stack.popLast() { close(o) }
        while runs.last?.text.isBlank == true { runs.removeLast() }
        while runs.first?.text.isBlank == true { runs.removeFirst() }
    }

    private mutating func newLine() { if let last = runs.last(where: { !$0.text.isEmpty }), !last.text.hasSuffix("\n") { runs.append(Run("\n")) } }

    private mutating func add(_ s: String, linked: Bool = false) {
        guard !s.isEmpty else { return }
        guard linked else { runs.append(Run(s)); return }
        var at = s.startIndex
        for m in s.matches(of: /https?:\/\/[^\s<>"']+/.ignoresCase()) {
            var url = String(m.output)
            while let c = url.last, ".,;:!?)]}'\"".contains(c) { url.removeLast() }
            guard let l = Self.link(url) else { continue }
            if at < m.range.lowerBound { runs.append(Run(String(s[at..<m.range.lowerBound]))) }
            var r = Run(url)
            r.link = l
            runs.append(r)
            at = s.index(m.range.lowerBound, offsetBy: url.count)
        }
        if at < s.endIndex { runs.append(Run(String(s[at...]))) }
    }

    private mutating func close(_ o: Open) {
        let part = o.from..<runs.count
        func all(_ f: (inout Run) -> Void) { for i in part { f(&runs[i]) } }
        switch o.tag {
        case "b": all { $0.bold = true }
        case "i": all { $0.italic = true }
        case "u": all { $0.underlined = true }
        case "s": all { $0.struck = true }
        case "code": all { $0.code = true }
        case "h": all { $0.heading = true }; runs.append(Run("\n"))
        case "quote": all { $0.quote = true }; runs.append(Run("\n"))
        case "list": runs.append(Run("\n"))
        case "color":
            guard let c = o.arg?.trimmed.lowercased(), Self.colors.contains(c) || c.wholeMatch(of: /#([0-9a-f]{3}|[0-9a-f]{6})/) != nil else { return }
            all { if $0.color == nil { $0.color = c } }
        case "size":
            guard let n = o.arg.flatMap({ Double($0.trimmed) }), n.isFinite else { return }
            all { $0.scale *= Self.scales[Int(min(max(n.rounded(), 1), 7))] }
        case "url":
            guard let l = Self.link(o.arg ?? runs[part].map(\.text).joined()) else { return }
            all { $0.link = l }
        default:
            // A picture or a player: the way to it. A title is its name.
            let raw = runs[part].map(\.text).joined().trimmed
            runs.removeSubrange(part)
            var r = Run(raw)
            if o.tag == "media" {
                let p = raw.split(separator: "|", omittingEmptySubsequences: false).map { String($0).trimmed }
                if p.count > 2, !p[2].isEmpty { r = Run(p[2]); r.bold = true }
            } else {
                let id = raw.wholeMatch(of: /[A-Za-z0-9_-]{11}/) != nil && o.tag == "youtube" ? "https://www.youtube.com/watch?v=\(raw)" : raw
                r.text = id; r.link = Self.link(id)
            }
            runs.append(r)
        }
    }
}
