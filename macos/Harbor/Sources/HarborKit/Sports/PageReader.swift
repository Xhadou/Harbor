import Foundation

/// A web page as a tree of tags. Only read, never shown: nothing in it runs or loads.
final class PageNode {
    let tag: String
    let attributes: [String: String]
    private(set) var children: [PageNode] = []
    private(set) weak var parent: PageNode?
    private var ownText: String?

    private init(_ tag: String, _ attributes: [String: String] = [:], text: String? = nil) { self.tag = tag; self.attributes = attributes; ownText = text }

    private func add(_ n: PageNode) { n.parent = self; children.append(n) }

    var text: String { ownText ?? children.map(\.text).joined() }
    subscript(_ name: String) -> String? { attributes[name] }

    private lazy var classes = Set((attributes["class"] ?? "").split(whereSeparator: \.isWhitespace).map(String.init))

    /// One step of a selector: `tag`, `.class`, `#id`, `[attribute]`, `[attribute*="part"]`, `[attribute="value"]`.
    private struct Step {
        var tag: String?, id: String?, classes: [String] = [], tests: [(name: String, value: String?, part: Bool)] = []

        init(_ text: Substring) {
            var rest = text
            func word() -> String { let w = rest.prefix { $0 != "." && $0 != "#" && $0 != "[" }; rest = rest.dropFirst(w.count); return String(w) }
            let t = word()
            tag = t.isEmpty ? nil : t
            while let c = rest.first {
                rest = rest.dropFirst()
                switch c {
                case ".": classes.append(word())
                case "#": id = word()
                default:
                    let inner = rest.prefix { $0 != "]" }
                    rest = rest.dropFirst(inner.count + 1)
                    guard let eq = inner.firstIndex(of: "=") else { tests.append((String(inner), nil, false)); continue }
                    let part = inner[..<eq].hasSuffix("*")
                    tests.append((String(inner[..<eq].dropLast(part ? 1 : 0)), inner[inner.index(after: eq)...].trimmingCharacters(in: CharacterSet(charactersIn: "\"'")), part))
                }
            }
        }

        func fits(_ n: PageNode) -> Bool {
            (tag == nil || tag == n.tag) && (id == nil || n.attributes["id"] == id) && classes.allSatisfy(n.classes.contains) && tests.allSatisfy { t in
                guard let own = n.attributes[t.name] else { return false }
                return t.value.map { t.part ? own.contains($0) : own == $0 } ?? true
            }
        }
    }

    /// `querySelectorAll`, for steps separated by spaces, in the page's order.
    func all(_ selector: String) -> [PageNode] {
        let steps = selector.split(separator: " ").map(Step.init)
        guard let last = steps.last else { return [] }
        var out: [PageNode] = []
        var stack = Array(children.reversed())
        while let n = stack.popLast() {
            if last.fits(n), n.isUnder(steps.dropLast()) { out.append(n) }
            stack.append(contentsOf: n.children.reversed())
        }
        return out
    }
    func first(_ selector: String) -> PageNode? { all(selector).first }

    private func isUnder(_ steps: ArraySlice<Step>) -> Bool {
        var left = steps, at = parent
        while let step = left.last {
            guard let n = at else { return false }
            if step.fits(n) { left = left.dropLast() }
            at = n.parent
        }
        return true
    }
    func isInside(_ selector: String) -> Bool { let s = Step(selector[...]); var at = parent; while let n = at { if s.fits(n) { return true }; at = n.parent }; return false }

    // MARK: Reading

    private static let empty: Set<String> = ["area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "param", "source", "track", "wbr"]
    private static let raw: Set<String> = ["script", "style", "textarea", "title", "noscript"]
    /// A new one of these ends the one before it.
    private static let ends: [String: Set<String>] = ["li": ["li"], "p": ["p"], "tr": ["tr", "td", "th"], "td": ["td", "th"], "th": ["td", "th"], "option": ["option"], "dt": ["dt", "dd"], "dd": ["dt", "dd"]]
    private static let bounds: Set<String> = ["ul", "ol", "table", "div", "section", "article", "select", "dl", "body"]

    static func read(_ html: String) -> PageNode {
        let u = Array(html.utf8), root = PageNode("")
        var at = root, i = 0, from = 0
        func string(_ a: Int, _ b: Int) -> String { String(decoding: u[a..<max(a, b)], as: UTF8.self) }
        func flush(_ to: Int) { if to > from { at.add(PageNode("", text: unescaped(string(from, to)))) } }
        func find(_ s: String, _ start: Int) -> Int? {
            let t = Array(s.utf8)
            guard start <= u.count - t.count else { return nil }
            return (start...(u.count - t.count)).first { p in t.indices.allSatisfy { (u[p + $0] | (isLetter(u[p + $0]) ? 0x20 : 0)) == t[$0] } }
        }
        func isLetter(_ c: UInt8) -> Bool { (0x41...0x5A).contains(c) || (0x61...0x7A).contains(c) }
        func isSpace(_ c: UInt8) -> Bool { c == 0x20 || (0x09...0x0D).contains(c) }

        while i < u.count {
            guard u[i] == 0x3C, i + 1 < u.count else { i += 1; continue }
            let next = u[i + 1]
            if next == 0x21 || next == 0x3F {
                flush(i)
                let comment = i + 3 < u.count && u[i + 2] == 0x2D && u[i + 3] == 0x2D
                i = comment ? (find("-->", i + 4).map { $0 + 3 } ?? u.count) : (u[i...].firstIndex(of: 0x3E).map { $0 + 1 } ?? u.count)
                from = i
                continue
            }
            let closing = next == 0x2F, start = closing ? i + 2 : i + 1
            guard start < u.count, isLetter(u[start]) else { i += 1; continue }
            flush(i)
            var p = start
            while p < u.count, !isSpace(u[p]), u[p] != 0x3E, u[p] != 0x2F { p += 1 }
            let tag = string(start, p).lowercased()
            var attributes: [String: String] = [:]
            while p < u.count, u[p] != 0x3E {
                if isSpace(u[p]) || u[p] == 0x2F { p += 1; continue }
                let a = p
                while p < u.count, !isSpace(u[p]), u[p] != 0x3D, u[p] != 0x3E, u[p] != 0x2F || p == a { p += 1 }
                let name = string(a, p).lowercased()
                while p < u.count, isSpace(u[p]) { p += 1 }
                var value = ""
                if p < u.count, u[p] == 0x3D {
                    p += 1
                    while p < u.count, isSpace(u[p]) { p += 1 }
                    if p < u.count, u[p] == 0x22 || u[p] == 0x27 {
                        let end = u[(p + 1)...].firstIndex(of: u[p]) ?? u.count
                        value = string(p + 1, end)
                        p = min(u.count, end + 1)
                    } else {
                        let b = p
                        while p < u.count, !isSpace(u[p]), u[p] != 0x3E { p += 1 }
                        value = string(b, p)
                    }
                }
                if attributes[name] == nil { attributes[name] = unescaped(value) }
                if p == a { p += 1 }
            }
            i = min(u.count, p + 1)
            from = i
            if closing {
                var n: PageNode? = at
                while let x = n, x.tag != tag { n = x.parent }
                if let n, let up = n.parent { at = up }
                continue
            }
            if let over = ends[tag] {
                var n: PageNode? = at
                while let x = n, !bounds.contains(x.tag) { if over.contains(x.tag), let up = x.parent { at = up; break }; n = x.parent }
            }
            let node = PageNode(tag, attributes)
            at.add(node)
            if raw.contains(tag) {
                let end = find("</\(tag)", i) ?? u.count
                node.add(PageNode("", text: tag == "title" || tag == "textarea" ? unescaped(string(i, end)) : string(i, end)))
                i = u[min(end, u.count)...].firstIndex(of: 0x3E).map { $0 + 1 } ?? u.count
                from = i
            } else if !empty.contains(tag) {
                at = node
            }
        }
        flush(u.count)
        return root
    }

    private static let entity = JSRegex("&(#[xX][0-9a-fA-F]{1,6}|#[0-9]{1,7}|[a-zA-Z]{2,8});")
    private static let named = ["amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": "\u{A0}", "ndash": "–", "mdash": "—", "lsquo": "‘", "rsquo": "’", "ldquo": "“", "rdquo": "”", "hellip": "…",
                                "aacute": "á", "eacute": "é", "iacute": "í", "oacute": "ó", "uacute": "ú", "ntilde": "ñ", "uuml": "ü", "ouml": "ö", "auml": "ä", "ccedil": "ç"]
    static func unescaped(_ s: String) -> String {
        guard s.utf8.contains(0x26) else { return s }
        return entity.replacing(in: s) { h, m in
            let whole = h.string(m.range(0)!), name = h.string(m.range(1)!)
            guard name.hasPrefix("#") else { return named[name] ?? whole }
            let hex = name.dropFirst().first.map { $0 == "x" || $0 == "X" } ?? false
            return UInt32(name.dropFirst(hex ? 2 : 1), radix: hex ? 16 : 10).flatMap(Unicode.Scalar.init).map { String($0) } ?? whole
        }
    }
}
