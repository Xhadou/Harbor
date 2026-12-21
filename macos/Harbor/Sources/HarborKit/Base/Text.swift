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
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Kotlin `isBlank()`.
    var isBlank: Bool { trimmed.isEmpty }

    /// The same string with `nil` for the blank ones, for `takeIf { it.isNotBlank() }`.
    var nilIfBlank: String? { isBlank ? nil : self }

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

    private static func sameIgnoringCase(_ a: UInt16, _ b: UInt16) -> Bool {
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
