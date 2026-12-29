import Foundation

/// Kotlin strings are UTF-16 and compare unit by unit; Swift's compare by canonical equivalence and
/// count grapheme clusters. Where ids are cut, split or compared by prefix, these keep the Kotlin's answers.
extension String {
    /// The first `n` UTF-16 units (Kotlin `take`).
    func take(_ n: Int) -> String {
        let u = utf16
        guard u.count > n else { return self }
        return String(decoding: Array(u.prefix(max(0, n))), as: UTF16.self)
    }

    /// Kotlin `length`.
    var length: Int { utf16.count }

    func startsWith(_ prefix: String) -> Bool { utf8.starts(with: prefix.utf8) }

    func removePrefix(_ prefix: String) -> String {
        startsWith(prefix) ? String(decoding: Array(utf8.dropFirst(prefix.utf8.count)), as: UTF8.self) : self
    }

    func removeSuffix(_ suffix: String) -> String {
        let a = Array(utf8), s = Array(suffix.utf8)
        return a.count >= s.count && Array(a.suffix(s.count)) == s ? String(decoding: a.dropLast(s.count), as: UTF8.self) : self
    }

    /// Kotlin `split(':')`: empty parts are kept.
    func split(on separator: Character) -> [String] {
        let byte = separator.asciiValue!
        return utf8.split(separator: byte, omittingEmptySubsequences: false).map { String(decoding: Array($0), as: UTF8.self) }
    }

    func substringBefore(_ separator: Character) -> String {
        let byte = separator.asciiValue!
        guard let i = utf8.firstIndex(of: byte) else { return self }
        return String(decoding: Array(utf8[..<i]), as: UTF8.self)
    }

    func substringAfterLast(_ separator: Character) -> String {
        let byte = separator.asciiValue!
        guard let i = utf8.lastIndex(of: byte) else { return self }
        return String(decoding: Array(utf8[utf8.index(after: i)...]), as: UTF8.self)
    }

    func substringBeforeLast(_ separator: Character) -> String {
        let byte = separator.asciiValue!
        guard let i = utf8.lastIndex(of: byte) else { return self }
        return String(decoding: Array(utf8[..<i]), as: UTF8.self)
    }

    /// Kotlin `trim()`.
    var trimmed: String {
        let u = unicodeScalars
        guard let first = u.firstIndex(where: { !$0.isKotlinWhitespace }) else { return "" }
        let last = u.lastIndex(where: { !$0.isKotlinWhitespace })!
        return String(u[first...last])
    }

    /// Kotlin `isBlank()`.
    var isBlank: Bool { unicodeScalars.allSatisfy(\.isKotlinWhitespace) }

    /// The same string with `nil` for the blank ones, for `takeIf { it.isNotBlank() }`.
    public var nilIfBlank: String? { isBlank ? nil : self }

    /// Kotlin `String.compareTo`: UTF-16 units in order.
    func isBefore(_ other: String) -> Bool { utf16.lexicographicallyPrecedes(other.utf16) }

    /// Kotlin `toIntOrNull()`: a whole number that fits 32 bits.
    var toInt: Int? { Int32(self).map(Int.init) }

    /// Kotlin `toLongOrNull()`.
    var toLong: Int? { Int(self) }
}

extension Optional where Wrapped == String {
    var orEmpty: String { self ?? "" }
}

extension String {
    /// Kotlin `String.equals(other, ignoreCase = true)`.
    func equalsIgnoringCase(_ other: String) -> Bool {
        let a = Array(utf16), b = Array(other.utf16)
        return a.count == b.count && zip(a, b).allSatisfy { Self.sameIgnoringCase($0, $1) }
    }

    /// Kotlin `String.contains(other, ignoreCase = true)`: a UTF-16 unit matches when either its
    /// upper or its lower case does, one unit to one unit.
    func containsIgnoringCase(_ other: String) -> Bool {
        let h = Array(utf16), n = Array(other.utf16)
        if n.isEmpty { return true }
        if n.count > h.count { return false }
        for start in 0...(h.count - n.count) {
            var all = true
            for i in 0..<n.count where !Self.sameIgnoringCase(h[start + i], n[i]) { all = false; break }
            if all { return true }
        }
        return false
    }

    static func sameIgnoringCase(_ a: UInt16, _ b: UInt16) -> Bool {
        if a == b { return true }
        func single(_ u: UInt16, _ map: (Unicode.Scalar) -> String) -> UInt16 {
            guard let s = Unicode.Scalar(u) else { return u }
            let m = map(s).utf16
            return m.count == 1 ? m.first! : u
        }
        return single(a, { $0.properties.uppercaseMapping }) == single(b, { $0.properties.uppercaseMapping })
            || single(a, { $0.properties.lowercaseMapping }) == single(b, { $0.properties.lowercaseMapping })
    }
}

extension String {
    /// `URLEncoder.encode(s, "UTF-8")`: letters, digits and `.-*_` stay, a space is `+`, the rest is
    /// percent-encoded from its UTF-8 bytes in capitals.
    var formURLEncoded: String {
        var out = ""
        for b in utf8 {
            switch b {
            case UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "A")...UInt8(ascii: "Z"), UInt8(ascii: "0")...UInt8(ascii: "9"),
                 UInt8(ascii: "."), UInt8(ascii: "-"), UInt8(ascii: "*"), UInt8(ascii: "_"):
                out.unicodeScalars.append(Unicode.Scalar(b))
            case UInt8(ascii: " "):
                out += "+"
            default:
                out += "%" + String(b, radix: 16, uppercase: true).leftPadded(to: 2)
            }
        }
        return out
    }

    private func leftPadded(to n: Int) -> String { count >= n ? self : String(repeating: "0", count: n - count) + self }

    /// Kotlin `==` on strings: the same UTF-16 units, where Swift's `==` takes canonically equal text as equal.
    func sameUnits(_ other: String) -> Bool { utf8.elementsEqual(other.utf8) }
}

extension Unicode.Scalar {
    /// Kotlin `Char.isWhitespace`: Java's whitespace or any space separator (so not U+0085, but the
    /// separators U+001C to U+001F).
    var isKotlinWhitespace: Bool {
        switch value {
        case 0x09...0x0D, 0x1C...0x1F: true
        default: [.spaceSeparator, .lineSeparator, .paragraphSeparator].contains(properties.generalCategory)
        }
    }
}
