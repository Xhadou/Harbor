import Foundation

/// A set of characters as a JavaScript character class or escape describes it. Members below 128 are
/// answered from two words; the rest from sorted ranges, Unicode properties and nested sets.
struct JSCharSet: Sendable {
    var lo: UInt64 = 0
    var hi: UInt64 = 0
    var ranges: [ClosedRange<UInt32>] = []
    var props: [JSUnicodeProperty] = []
    var subs: [JSCharSet] = []
    var negated = false
    /// ASCII answer with `props` and `subs` folded in, before `negated`. Set by `seal()`.
    private var asciiLo: UInt64 = 0
    private var asciiHi: UInt64 = 0

    mutating func add(_ c: UInt32) {
        if c < 64 { lo |= 1 << UInt64(c) } else if c < 128 { hi |= 1 << UInt64(c - 64) } else { ranges.append(c...c) }
    }

    mutating func add(_ r: ClosedRange<UInt32>) {
        var c = r.lowerBound
        while c <= r.upperBound, c < 128 {
            add(c)
            c += 1
        }
        if r.upperBound >= 128 { ranges.append(max(r.lowerBound, 128)...r.upperBound) }
    }

    func hasASCII(_ c: UInt32) -> Bool {
        c < 64 ? lo & (1 << UInt64(c)) != 0 : hi & (1 << UInt64(c - 64)) != 0
    }

    /// Normalizes the ranges and precomputes the ASCII answer. Call once after building.
    mutating func seal() {
        ranges.sort { $0.lowerBound < $1.lowerBound }
        var merged: [ClosedRange<UInt32>] = []
        for r in ranges {
            if let last = merged.last, r.lowerBound <= last.upperBound &+ 1 {
                merged[merged.count - 1] = last.lowerBound...max(last.upperBound, r.upperBound)
            } else {
                merged.append(r)
            }
        }
        ranges = merged
        for i in subs.indices { subs[i].seal() }
        asciiLo = lo
        asciiHi = hi
        for c in UInt32(0)..<128 where !(c < 64 ? asciiLo & (1 << UInt64(c)) != 0 : asciiHi & (1 << UInt64(c - 64)) != 0) {
            if dynamicContains(c) {
                if c < 64 { asciiLo |= 1 << UInt64(c) } else { asciiHi |= 1 << UInt64(c - 64) }
            }
        }
    }

    private func dynamicContains(_ c: UInt32) -> Bool {
        if !ranges.isEmpty, contains(ranges: c) { return true }
        for p in props where p.contains(c) { return true }
        for s in subs where s.contains(c) { return true }
        return false
    }

    private func contains(ranges c: UInt32) -> Bool {
        var l = 0, h = ranges.count - 1
        while l <= h {
            let m = (l + h) >> 1
            let r = ranges[m]
            if c < r.lowerBound { h = m - 1 } else if c > r.upperBound { l = m + 1 } else { return true }
        }
        return false
    }

    @inline(__always)
    func contains(_ c: UInt32) -> Bool {
        let inside: Bool
        if c < 128 {
            inside = c < 64 ? asciiLo & (1 << UInt64(c)) != 0 : asciiHi & (1 << UInt64(c - 64)) != 0
        } else {
            inside = dynamicContains(c)
        }
        return inside != negated
    }

    /// Whether any member at or above 128 may exist, for choosing where a match can start.
    var mayHaveNonASCII: Bool { negated || !ranges.isEmpty || !props.isEmpty || !subs.isEmpty }

    var asciiBits: (UInt64, UInt64) {
        negated ? (~asciiLo, ~asciiHi & 0xFFFF_FFFF_FFFF_FFFF) : (asciiLo, asciiHi)
    }
}

enum JSUnicodeProperty: Sendable {
    case letter, number, mark, arabic, upper, punctuation, symbol, otherSymbol, format, ignorable

    func contains(_ c: UInt32) -> Bool {
        let t: JSRangeTable
        switch self {
        case .letter: t = JSUnicodeTables.letter
        case .number: t = JSUnicodeTables.number
        case .mark: t = JSUnicodeTables.mark
        case .arabic: t = JSUnicodeTables.arabic
        case .upper: t = JSUnicodeTables.upper
        case .punctuation: t = JSUnicodeTables.punctuation
        case .symbol: t = JSUnicodeTables.symbol
        case .otherSymbol: t = JSUnicodeTables.otherSymbol
        case .format: t = JSUnicodeTables.format
        case .ignorable: t = JSUnicodeTables.ignorable
        }
        return t.contains(c)
    }
}

struct JSRangeTable: Sendable {
    let starts: [UInt32]
    let ends: [UInt32]

    init(_ encoded: String) {
        var s: [UInt32] = [], e: [UInt32] = []
        for part in encoded.split(separator: " ") {
            let pair = part.split(separator: "-")
            let a = UInt32(pair[0], radix: 16)!
            s.append(a)
            e.append(pair.count > 1 ? UInt32(pair[1], radix: 16)! : a)
        }
        starts = s
        ends = e
    }

    func contains(_ c: UInt32) -> Bool {
        var l = 0, h = starts.count - 1
        while l <= h {
            let m = (l + h) >> 1
            if c < starts[m] { h = m - 1 } else if c > ends[m] { l = m + 1 } else { return true }
        }
        return false
    }
}

// MARK: - Character classes of the language

enum JSClassEscapes {
    /// `\s`: WhiteSpace and LineTerminator. It includes U+FEFF and U+000B, which ICU's `\s` does not.
    static let space: JSCharSet = {
        var s = JSCharSet()
        for c: UInt32 in [0x09, 0x0A, 0x0B, 0x0C, 0x0D, 0x20, 0xA0, 0x1680, 0x2028, 0x2029, 0x202F, 0x205F, 0x3000, 0xFEFF] { s.add(c) }
        s.add(0x2000...0x200A)
        s.seal()
        return s
    }()

    static let digit: JSCharSet = {
        var s = JSCharSet()
        s.add(0x30...0x39)
        s.seal()
        return s
    }()

    static let word: JSCharSet = word(foldingSpecials: false)
    static let wordIgnoringCaseUnicode: JSCharSet = word(foldingSpecials: true)

    private static func word(foldingSpecials: Bool) -> JSCharSet {
        var s = JSCharSet()
        s.add(0x30...0x39)
        s.add(0x41...0x5A)
        s.add(0x61...0x7A)
        s.add(0x5F)
        if foldingSpecials {
            s.add(0x17F)
            s.add(0x212A)
        }
        s.seal()
        return s
    }

    static func negated(_ s: JSCharSet) -> JSCharSet {
        var n = s
        n.negated = true
        return n
    }
}
