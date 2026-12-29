import Foundation

/// The syntax tree of a JavaScript regular expression.
indirect enum JSRegexNode: Sendable {
    case empty
    case char(UInt32)
    case any
    case set(JSCharSet)
    case seq([JSRegexNode])
    case alt([JSRegexNode])
    /// `index` is nil for `(?:...)`.
    case group(JSRegexNode, index: Int?)
    case rep(JSRegexNode, min: Int, max: Int, greedy: Bool)
    case begin
    case end
    case wordBoundary(negated: Bool)
    case look(JSRegexNode, behind: Bool, negated: Bool)
}

struct JSRegexSyntaxError: Error, CustomStringConvertible {
    let message: String
    var description: String { message }
}

/// Reads the source of a JavaScript pattern. Without the `u` flag the pattern is read in UTF-16 code
/// units, so an astral character in it is two units, as in the language; with it, in code points.
struct JSRegexParser {
    private let src: [UInt32]
    private var i = 0
    private let unicode: Bool
    private let ignoreCase: Bool
    private(set) var groupCount = 0

    init(pattern: String, unicode: Bool, ignoreCase: Bool) {
        if unicode {
            src = pattern.unicodeScalars.map { $0.value }
        } else {
            src = pattern.utf16.map { UInt32($0) }
        }
        self.unicode = unicode
        self.ignoreCase = ignoreCase
    }

    mutating func parse() throws -> JSRegexNode {
        let n = try disjunction()
        if i < src.count { throw JSRegexSyntaxError(message: "unmatched ) at \(i)") }
        return n
    }

    private func peek(_ o: Int = 0) -> UInt32? { i + o < src.count ? src[i + o] : nil }
    private func isChar(_ c: Character, at o: Int = 0) -> Bool { peek(o) == c.unicodeScalars.first!.value }

    private mutating func disjunction() throws -> JSRegexNode {
        var branches = [try alternative()]
        while isChar("|") {
            i += 1
            branches.append(try alternative())
        }
        return branches.count == 1 ? branches[0] : .alt(branches)
    }

    private mutating func alternative() throws -> JSRegexNode {
        var terms: [JSRegexNode] = []
        while let c = peek(), c != 0x7C, c != 0x29 {
            terms.append(try term())
        }
        if terms.isEmpty { return .empty }
        return terms.count == 1 ? terms[0] : .seq(terms)
    }

    private mutating func term() throws -> JSRegexNode {
        let c = src[i]
        var atom: JSRegexNode
        var quantifiable = true
        switch c {
        case 0x5E: i += 1; return .begin  // ^
        case 0x24: i += 1; return .end  // $
        case 0x28: // (
            i += 1
            if isChar("?") {
                i += 1
                guard let k = peek() else { throw JSRegexSyntaxError(message: "bad group") }
                if k == 0x3A { // (?:
                    i += 1
                    let body = try disjunction()
                    try close()
                    atom = .group(body, index: nil)
                } else if k == 0x3D || k == 0x21 { // (?= (?!
                    i += 1
                    let body = try disjunction()
                    try close()
                    atom = .look(body, behind: false, negated: k == 0x21)
                    quantifiable = !unicode
                } else if k == 0x3C, let k2 = peek(1), k2 == 0x3D || k2 == 0x21 { // (?<= (?<!
                    i += 2
                    let body = try disjunction()
                    try close()
                    atom = .look(body, behind: true, negated: k2 == 0x21)
                    quantifiable = false
                } else if k == 0x3C { // named group
                    i += 1
                    while let ch = peek(), ch != 0x3E { i += 1 }
                    i += 1
                    groupCount += 1
                    let idx = groupCount
                    let body = try disjunction()
                    try close()
                    atom = .group(body, index: idx)
                } else {
                    throw JSRegexSyntaxError(message: "unsupported group")
                }
            } else {
                groupCount += 1
                let idx = groupCount
                let body = try disjunction()
                try close()
                atom = .group(body, index: idx)
            }
        case 0x2E: i += 1; atom = .any  // .
        case 0x5B: atom = try characterClass()
        case 0x5C: // backslash
            if let a = try assertionEscape() { return a }
            atom = try atomEscape()
        case 0x2A, 0x2B, 0x3F: throw JSRegexSyntaxError(message: "nothing to repeat at \(i)")
        default:
            i += 1
            atom = .char(c)
        }
        guard quantifiable, let q = try quantifier() else { return atom }
        return .rep(atom, min: q.min, max: q.max, greedy: q.greedy)
    }

    private mutating func close() throws {
        guard isChar(")") else { throw JSRegexSyntaxError(message: "missing )") }
        i += 1
    }

    private mutating func quantifier() throws -> (min: Int, max: Int, greedy: Bool)? {
        guard let c = peek() else { return nil }
        var mn = 0, mx = Int.max
        switch c {
        case 0x2A: i += 1  // *
        case 0x2B: i += 1; mn = 1  // +
        case 0x3F: i += 1; mx = 1  // ?
        case 0x7B: // {
            let save = i
            i += 1
            guard let a = number() else { i = save; return nil }
            mn = a
            mx = a
            if isChar(",") {
                i += 1
                if let b = number() { mx = b } else { mx = Int.max }
            }
            guard isChar("}") else { i = save; return nil }
            i += 1
            if mx < mn { throw JSRegexSyntaxError(message: "numbers out of order in {} quantifier") }
        default: return nil
        }
        var greedy = true
        if isChar("?") {
            i += 1
            greedy = false
        }
        return (mn, mx, greedy)
    }

    private mutating func number() -> Int? {
        var n = 0
        var any = false
        while let c = peek(), c >= 0x30, c <= 0x39 {
            n = n &* 10 &+ Int(c - 0x30)
            any = true
            i += 1
        }
        return any ? n : nil
    }

    // MARK: Escapes

    private mutating func assertionEscape() throws -> JSRegexNode? {
        guard let c = peek(1) else { throw JSRegexSyntaxError(message: "\\ at end of pattern") }
        if c == 0x62 { i += 2; return .wordBoundary(negated: false) }
        if c == 0x42 { i += 2; return .wordBoundary(negated: true) }
        return nil
    }

    private var wordSet: JSCharSet {
        unicode && ignoreCase ? JSClassEscapes.wordIgnoringCaseUnicode : JSClassEscapes.word
    }

    /// An escape that is one character or one class, after the backslash at `i`.
    private mutating func atomEscape() throws -> JSRegexNode {
        i += 1
        guard let c = peek() else { throw JSRegexSyntaxError(message: "\\ at end of pattern") }
        switch c {
        case 0x64: i += 1; return .set(JSClassEscapes.digit)  // d
        case 0x44: i += 1; return .set(JSClassEscapes.negated(JSClassEscapes.digit))
        case 0x77: i += 1; return .set(wordSet)  // w
        case 0x57: i += 1; return .set(JSClassEscapes.negated(wordSet))
        case 0x73: i += 1; return .set(JSClassEscapes.space)  // s
        case 0x53: i += 1; return .set(JSClassEscapes.negated(JSClassEscapes.space))
        case 0x70, 0x50:
            if unicode {
                i += 1
                let prop = try property()
                var s = JSCharSet()
                s.props = [prop]
                s.negated = c == 0x50
                s.seal()
                return .set(s)
            }
            i += 1
            return .char(c)
        case 0x31...0x39: throw JSRegexSyntaxError(message: "backreferences are not supported")
        default:
            return .char(try characterEscape())
        }
    }

    /// `\n`, `\u00e9`, `\.` and the like, at `i` just after the backslash. Returns the character.
    private mutating func characterEscape() throws -> UInt32 {
        let c = src[i]
        i += 1
        switch c {
        case 0x6E: return 0x0A  // n
        case 0x72: return 0x0D  // r
        case 0x74: return 0x09  // t
        case 0x66: return 0x0C  // f
        case 0x76: return 0x0B  // v
        case 0x30: return 0  // \0
        case 0x78: // x
            if let v = hex(2) { return v }
            return c
        case 0x75: // u
            if unicode, isChar("{") {
                let save = i
                i += 1
                var v: UInt32 = 0
                var n = 0
                while let h = peek(), let d = hexDigit(h) {
                    v = v * 16 + d
                    i += 1
                    n += 1
                }
                guard n > 0, isChar("}") else { i = save; return c }
                i += 1
                return v
            }
            if let v = hex(4) {
                if unicode, v >= 0xD800, v <= 0xDBFF, isChar("\\"), isChar("u", at: 1) {
                    let save = i
                    i += 2
                    if let lowUnit = hex(4), lowUnit >= 0xDC00, lowUnit <= 0xDFFF {
                        return 0x10000 + ((v - 0xD800) << 10) + (lowUnit - 0xDC00)
                    }
                    i = save
                }
                return v
            }
            return c
        case 0x63: // c
            if let l = peek(), (l >= 0x41 && l <= 0x5A) || (l >= 0x61 && l <= 0x7A) {
                i += 1
                return l % 32
            }
            i -= 1
            return 0x5C
        default:
            return c
        }
    }

    private func hexDigit(_ c: UInt32) -> UInt32? {
        switch c {
        case 0x30...0x39: c - 0x30
        case 0x41...0x46: c - 0x41 + 10
        case 0x61...0x66: c - 0x61 + 10
        default: nil
        }
    }

    private mutating func hex(_ count: Int) -> UInt32? {
        var v: UInt32 = 0
        for k in 0..<count {
            guard let c = peek(k), let d = hexDigit(c) else { return nil }
            v = v * 16 + d
        }
        i += count
        return v
    }

    private mutating func property() throws -> JSUnicodeProperty {
        guard isChar("{") else { throw JSRegexSyntaxError(message: "bad \\p") }
        i += 1
        var name = ""
        while let c = peek(), c != 0x7D {
            name.unicodeScalars.append(Unicode.Scalar(c)!)
            i += 1
        }
        i += 1
        switch name {
        case "L", "Letter": return .letter
        case "N", "Number": return .number
        case "M", "Mark": return .mark
        case "Lu", "Uppercase_Letter": return .upper
        case "P", "Punctuation": return .punctuation
        case "S", "Symbol": return .symbol
        case "So", "Other_Symbol": return .otherSymbol
        case "Cf", "Format": return .format
        case "DI", "Default_Ignorable_Code_Point": return .ignorable
        case "Script=Arabic", "sc=Arabic", "Script=Arab", "sc=Arab": return .arabic
        default: throw JSRegexSyntaxError(message: "unsupported property \(name)")
        }
    }

    // MARK: Classes

    private mutating func characterClass() throws -> JSRegexNode {
        i += 1  // [
        var set = JSCharSet()
        if isChar("^") {
            i += 1
            set.negated = true
        }
        while true {
            guard let c = peek() else { throw JSRegexSyntaxError(message: "unterminated character class") }
            if c == 0x5D { i += 1; break }
            let a = try classAtom()
            if isChar("-"), let n = peek(1), n != 0x5D {
                let save = i
                i += 1
                let b = try classAtom()
                if case .char(let lo) = a, case .char(let hi) = b {
                    if hi < lo { throw JSRegexSyntaxError(message: "range out of order in character class") }
                    set.add(lo...hi)
                    continue
                }
                // A class escape on either side makes the dash a plain character.
                _ = save
                merge(a, into: &set)
                set.add(0x2D)
                merge(b, into: &set)
                continue
            }
            merge(a, into: &set)
        }
        return .set(set)
    }

    private func merge(_ node: JSRegexNode, into set: inout JSCharSet) {
        switch node {
        case .char(let c): set.add(c)
        case .set(let s): set.subs.append(s)
        default: break
        }
    }

    private mutating func classAtom() throws -> JSRegexNode {
        let c = src[i]
        if c != 0x5C {
            i += 1
            return .char(c)
        }
        i += 1
        guard let e = peek() else { throw JSRegexSyntaxError(message: "\\ at end of pattern") }
        switch e {
        case 0x62: i += 1; return .char(0x08)  // \b is backspace in a class
        case 0x2D: i += 1; return .char(0x2D)
        case 0x64, 0x44, 0x77, 0x57, 0x73, 0x53, 0x70, 0x50:
            i -= 1
            return try atomEscape()
        default:
            return .char(try characterEscape())
        }
    }
}
