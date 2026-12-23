import Foundation

/// An addon's documentation from the directory, in the few forms of Markdown it is written in. Its own HTML
/// is left out, as the released app leaves it out.
public enum Documentation {
    public enum Block: Hashable, Sendable {
        case heading(Int, String)
        case text(String)
        /// A line of a list: how deep, its mark, its words.
        case item(Int, String, String)
        case quote(String)
        case code(String)
        case picture(String)
        case line
    }

    nonisolated(unsafe) private static let heading = /^\s{0,3}(#{1,6})\s+(.*?)\s*#*\s*$/
    nonisolated(unsafe) private static let item = /^(\s*)([-*+]|\d{1,3}[.)])\s+(.*)$/
    nonisolated(unsafe) private static let picture = /!\[[^\]]*\]\(\s*<?([^)\s>]+)[^)]*\)/
    nonisolated(unsafe) private static let rule = /^\s{0,3}([-*_])(\s*\1){2,}\s*$/
    nonisolated(unsafe) private static let tableRule = /^\s*\|?\s*:?-{2,}:?\s*(\|\s*:?-{2,}:?\s*)*\|?\s*$/
    nonisolated(unsafe) private static let tag = /<\/?[A-Za-z][^>]*>|<!--.*?-->/

    public static func blocks(_ text: String) -> [Block] {
        var out: [Block] = [], words: [String] = [], code: [String]?
        func end() {
            if !words.isEmpty { out.append(.text(words.joined(separator: " "))) }
            words = []
        }
        for raw in text.replacing("\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false).map(String.init) {
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                if let c = code { out.append(.code(c.joined(separator: "\n"))); code = nil } else { end(); code = [] }
                continue
            }
            if code != nil { code?.append(raw); continue }
            var line = raw.replacing(tag, with: "")
            for m in line.matches(of: picture) where m.1.hasPrefix("https://") { end(); out.append(.picture(String(m.1))) }
            line = line.replacing(picture, with: "").replacing("[]()", with: "")
            let bare = line.trimmingCharacters(in: .whitespaces)
            if bare.isEmpty { end(); continue }
            if line.wholeMatch(of: rule) != nil { end(); out.append(.line); continue }
            if bare.contains("|"), line.wholeMatch(of: tableRule) != nil { continue }
            if let m = line.wholeMatch(of: heading) { end(); out.append(.heading(m.1.count, String(m.2))); continue }
            if let m = line.wholeMatch(of: item) { end(); out.append(.item(m.1.replacing("\t", with: "  ").count / 2, m.2.first?.isNumber == true ? String(m.2) : "•", String(m.3))); continue }
            if bare.hasPrefix(">") { end(); out.append(.quote(bare.drop { $0 == ">" || $0 == " " }.description)); continue }
            if bare.hasPrefix("|") {
                end()
                let cells = bare.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                if !cells.isEmpty { out.append(.text(cells.joined(separator: " · "))) }
                continue
            }
            words.append(bare)
        }
        if let code { out.append(.code(code.joined(separator: "\n"))) }
        end()
        return out
    }
}
