import Foundation

/// What JavaScript's strings and numbers do where Swift's differ. The rules this app ports were written
/// against them, and a ranking is only the same if the same text and the same numbers come out.
enum JS {
    // MARK: Strings (UTF-16, as JavaScript holds them)

    static func isWhiteSpace(_ u: UInt16) -> Bool {
        switch u {
        case 0x09...0x0D, 0x20, 0xA0, 0x1680, 0x2000...0x200A, 0x2028, 0x2029, 0x202F, 0x205F, 0x3000, 0xFEFF: true
        default: false
        }
    }

    /// `String.prototype.trim`.
    static func trim(_ u: [UInt16]) -> [UInt16] {
        var a = 0, b = u.count
        while a < b, isWhiteSpace(u[a]) { a += 1 }
        while b > a, isWhiteSpace(u[b - 1]) { b -= 1 }
        return a == 0 && b == u.count ? u : Array(u[a..<b])
    }

    static func trim(_ s: String) -> String {
        String(decoding: trim(Array(s.utf16)), as: UTF16.self)
    }

    /// `toLowerCase`, with the full case mappings and the final sigma rule.
    static func lowercased(_ u: [UInt16]) -> [UInt16] {
        if u.allSatisfy({ $0 < 128 }) {
            return u.map { $0 >= 0x41 && $0 <= 0x5A ? $0 + 0x20 : $0 }
        }
        return mapScalars(u) { scalars, i in
            let s = scalars[i]!
            if s.value == 0x3A3 { return finalSigma(scalars, i) ? "ς" : "σ" }
            return s.properties.lowercaseMapping
        }
    }

    static func lowercased(_ s: String) -> String {
        String(decoding: lowercased(Array(s.utf16)), as: UTF16.self)
    }

    /// `toUpperCase`.
    static func uppercased(_ u: [UInt16]) -> [UInt16] {
        if u.allSatisfy({ $0 < 128 }) {
            return u.map { $0 >= 0x61 && $0 <= 0x7A ? $0 - 0x20 : $0 }
        }
        return mapScalars(u) { scalars, i in scalars[i]!.properties.uppercaseMapping }
    }

    static func uppercased(_ s: String) -> String {
        String(decoding: uppercased(Array(s.utf16)), as: UTF16.self)
    }

    /// Applies a per-character mapping to UTF-16 text, leaving a lone surrogate as it is.
    private static func mapScalars(_ u: [UInt16], _ f: ([Unicode.Scalar?], Int) -> String) -> [UInt16] {
        var scalars: [Unicode.Scalar?] = []
        var units: [[UInt16]] = []
        var i = 0
        while i < u.count {
            let c = u[i]
            if c & 0xFC00 == 0xD800, i + 1 < u.count, u[i + 1] & 0xFC00 == 0xDC00 {
                let v = 0x10000 + ((UInt32(c) - 0xD800) << 10) + (UInt32(u[i + 1]) - 0xDC00)
                scalars.append(Unicode.Scalar(v))
                units.append([c, u[i + 1]])
                i += 2
            } else {
                scalars.append(Unicode.Scalar(UInt32(c)))
                units.append([c])
                i += 1
            }
        }
        var out: [UInt16] = []
        out.reserveCapacity(u.count)
        for k in scalars.indices {
            if scalars[k] == nil { out += units[k]; continue }
            out += Array(f(scalars, k).utf16)
        }
        return out
    }

    private static func finalSigma(_ s: [Unicode.Scalar?], _ i: Int) -> Bool {
        var k = i - 1
        while k >= 0, let c = s[k], c.properties.isCaseIgnorable { k -= 1 }
        guard k >= 0, let before = s[k], before.properties.isCased else { return false }
        k = i + 1
        while k < s.count, let c = s[k], c.properties.isCaseIgnorable { k += 1 }
        if k < s.count, let after = s[k], after.properties.isCased { return false }
        return true
    }

    /// `String.prototype.normalize("NFKD")`.
    /// `startsWith` and `endsWith` compare UTF-16 units; Swift's own compare characters.
    static func startsWith(_ s: String, _ prefix: String) -> Bool { s.utf16.starts(with: prefix.utf16) }
    static func endsWith(_ s: String, _ suffix: String) -> Bool {
        let a = Array(s.utf16), b = Array(suffix.utf16)
        return a.count >= b.count && a[(a.count - b.count)...].elementsEqual(b)
    }

    /// `text.split(separator)`, with a literal separator, over UTF-16 units.
    static func split(_ s: String, _ separator: String) -> [String] {
        let u = Array(s.utf16), sep = Array(separator.utf16)
        if sep.isEmpty { return u.map { String(decoding: [$0], as: UTF16.self) } }
        var parts: [String] = []
        var start = 0, i = 0
        while i + sep.count <= u.count {
            if u[i..<(i + sep.count)].elementsEqual(sep) {
                parts.append(String(decoding: u[start..<i], as: UTF16.self))
                i += sep.count
                start = i
            } else {
                i += 1
            }
        }
        parts.append(String(decoding: u[start...], as: UTF16.self))
        return parts
    }

    /// What the URL parser strips from both ends: every C0 control and the space.
    static func trimURL(_ s: String) -> String {
        var u = Array(s.utf16)
        while let f = u.first, f <= 0x20 { u.removeFirst() }
        while let l = u.last, l <= 0x20 { u.removeLast() }
        return String(decoding: u, as: UTF16.self)
    }

    /// A number as a condition: false for 0, -0 and NaN, as in JavaScript.
    static func truthy(_ d: Double?) -> Bool { d.map { $0 != 0 && !$0.isNaN } ?? false }
    static func truthy(_ s: String?) -> Bool { s.map { !$0.isEmpty } ?? false }

    static func normalizedNFKD(_ s: String) -> String { s.decomposedStringWithCompatibilityMapping }

    // MARK: Numbers

    /// `parseInt(text, 10)`; nil for NaN. Reads the leading whitespace, sign and digits and ignores the rest.
    static func parseInt(_ u: ArraySlice<UInt16>) -> Double? {
        var i = u.startIndex
        while i < u.endIndex, isWhiteSpace(u[i]) { i += 1 }
        var neg = false
        if i < u.endIndex, u[i] == 0x2B || u[i] == 0x2D {
            neg = u[i] == 0x2D
            i += 1
        }
        var v = 0.0
        var any = false
        while i < u.endIndex, u[i] >= 0x30, u[i] <= 0x39 {
            v = v * 10 + Double(u[i] - 0x30)
            any = true
            i += 1
        }
        guard any else { return nil }
        // Beyond 2^53 the running sum can differ from the correctly rounded value; read it again as text.
        if v >= 9007199254740992 {
            let digits = String(decoding: u[u.startIndex..<i].filter { $0 >= 0x30 && $0 <= 0x39 }, as: UTF16.self)
            v = Double(digits) ?? v
        }
        return neg ? -v : v
    }

    static func parseInt(_ s: String) -> Double? { parseInt(Array(s.utf16)[...]) }

    /// `parseFloat(text)`; nil for NaN.
    static func parseFloat(_ s: String) -> Double? {
        let u = Array(s.utf16)
        var i = 0
        while i < u.count, isWhiteSpace(u[i]) { i += 1 }
        let start = i
        if i < u.count, u[i] == 0x2B || u[i] == 0x2D { i += 1 }
        let rest = String(decoding: u[i...], as: UTF16.self)
        if rest.hasPrefix("Infinity") { return u[start] == 0x2D ? -Double.infinity : Double.infinity }
        var digits = 0
        while i < u.count, u[i] >= 0x30, u[i] <= 0x39 { i += 1; digits += 1 }
        if i < u.count, u[i] == 0x2E {
            i += 1
            while i < u.count, u[i] >= 0x30, u[i] <= 0x39 { i += 1; digits += 1 }
        }
        guard digits > 0 else { return nil }
        if i < u.count, u[i] == 0x65 || u[i] == 0x45 {
            var j = i + 1
            if j < u.count, u[j] == 0x2B || u[j] == 0x2D { j += 1 }
            var e = 0
            while j < u.count, u[j] >= 0x30, u[j] <= 0x39 { j += 1; e += 1 }
            if e > 0 { i = j }
        }
        return Double(String(decoding: u[start..<i], as: UTF16.self))
    }

    /// `Math.round`: halves go toward positive infinity.
    static func round(_ x: Double) -> Double {
        guard x.isFinite else { return x }
        let f = x.rounded(.down)
        return x - f >= 0.5 ? f + 1 : f
    }

    /// `Number.prototype.toString()`.
    static func string(_ d: Double) -> String {
        if d.isNaN { return "NaN" }
        if d == 0 { return "0" }
        if d.isInfinite { return d < 0 ? "-Infinity" : "Infinity" }
        if d < 0 { return "-" + string(-d) }
        // Swift prints the shortest digits that read back as the same number; lay them out as JavaScript does.
        let text = "\(d)"
        var mantissa = text
        var exp10 = 0
        if let e = text.firstIndex(where: { $0 == "e" || $0 == "E" }) {
            mantissa = String(text[..<e])
            exp10 = Int(text[text.index(after: e)...].replacingOccurrences(of: "+", with: "")) ?? 0
        }
        var digits: String
        var pointAt: Int
        if let dot = mantissa.firstIndex(of: ".") {
            digits = String(mantissa[..<dot]) + String(mantissa[mantissa.index(after: dot)...])
            pointAt = mantissa.distance(from: mantissa.startIndex, to: dot)
        } else {
            digits = mantissa
            pointAt = mantissa.count
        }
        // Drop leading zeros ("0.001") and trailing zeros ("100.0").
        while digits.hasPrefix("0"), digits.count > 1 {
            digits.removeFirst()
            pointAt -= 1
        }
        while digits.hasSuffix("0"), digits.count > 1 { digits.removeLast() }
        let k = digits.count
        let n = pointAt + exp10
        if k <= n, n <= 21 { return digits + String(repeating: "0", count: n - k) }
        if 0 < n, n <= 21 {
            let idx = digits.index(digits.startIndex, offsetBy: n)
            return String(digits[..<idx]) + "." + String(digits[idx...])
        }
        if -6 < n, n <= 0 { return "0." + String(repeating: "0", count: -n) + digits }
        let e = n - 1
        let sign = e < 0 ? "-" : "+"
        if k == 1 { return digits + "e" + sign + String(abs(e)) }
        return String(digits.first!) + "." + String(digits.dropFirst()) + "e" + sign + String(abs(e))
    }

    /// `Number.prototype.toFixed`.
    static func toFixed(_ x: Double, _ fractionDigits: Int) -> String {
        if x.isNaN { return "NaN" }
        if abs(x) >= 1e21 || x.isInfinite { return string(x) }
        if x < 0 {
            let s = toFixed(-x, fractionDigits)
            // -0.00 prints without its sign, as does a negative that rounds to zero.
            return s.allSatisfy { $0 == "0" || $0 == "." } ? s : "-" + s
        }
        // The decimal expansion of a double is finite; with enough digits it is exact, so a tie is seen as one.
        let exact = String(format: "%.100f", x)
        let parts = exact.split(separator: ".", omittingEmptySubsequences: false)
        var intDigits = Array(parts[0])
        let frac = Array(parts[1])
        var kept = Array(frac[0..<fractionDigits])
        if frac[fractionDigits] >= "5" {
            var i = kept.count - 1
            var carry = true
            while carry, i >= 0 {
                if kept[i] == "9" { kept[i] = "0"; i -= 1 } else { kept[i] = Character(UnicodeScalar(kept[i].asciiValue! + 1)); carry = false }
            }
            if carry {
                var j = intDigits.count - 1
                while carry, j >= 0 {
                    if intDigits[j] == "9" { intDigits[j] = "0"; j -= 1 } else { intDigits[j] = Character(UnicodeScalar(intDigits[j].asciiValue! + 1)); carry = false }
                }
                if carry { intDigits.insert("1", at: 0) }
            }
        }
        return String(intDigits) + (fractionDigits > 0 ? "." + String(kept) : "")
    }

    // MARK: Dates

    /// `Date.parse`, as milliseconds since 1970, or nil for NaN. The ISO 8601 forms are read as the language
    /// requires: a date without a time is UTC, one with a time and no offset is read in `timeZone`. The
    /// older spellings V8 also accepts are read for the common ones only (see `parseLegacyDate`); a date
    /// written some other way is NaN here, though an engine may accept it.
    static func parseDate(_ s: String, timeZone: TimeZone) -> Double? {
        parseISODate(s, timeZone: timeZone) ?? parseLegacyDate(s, timeZone: timeZone)
    }

    private static let legacyNumeric = JSRegex(
        #"^\s*(\d{4})[-/](\d{1,2})[-/](\d{1,2})(?:\s+(\d{1,2}):(\d{2})(?::(\d{2})(?:\.(\d+))?)?)?\s*(z|gmt|utc|[+-]\d{2}:?\d{2})?\s*$"#,
        "i")
    private static let legacyMonthFirst = JSRegex(#"^\s*(?:[a-z]+,?\s+)?([a-z]{3,9})\.?\s+(\d{1,2}),?\s+(\d{4})\s*$"#, "i")
    private static let legacyDayFirst = JSRegex(#"^\s*(?:[a-z]+,?\s+)?(\d{1,2})\s+([a-z]{3,9})\.?,?\s+(\d{4})\s*$"#, "i")
    private static let legacySlash = JSRegex(#"^\s*(\d{1,2})/(\d{1,2})/(\d{4})\s*$"#)
    private static let monthNames = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]

    /// `2024-6-5`, `2024/06/15 10:20`, `June 15, 2024`, `15 Jun 2024` and `6/15/2024`: read in `timeZone`
    /// unless an offset or `Z` says otherwise.
    private static func parseLegacyDate(_ s: String, timeZone: TimeZone) -> Double? {
        let h = JSHaystack(s)
        func num(_ m: JSMatch, _ g: Int) -> Int? { m.range(g).flatMap { JS.parseInt(h.units[$0]) }.map { Int($0) } }
        func month(_ word: String) -> Int? {
            let w = JS.lowercased(word)
            guard let i = monthNames.firstIndex(where: { JS.startsWith(w, $0) }) else { return nil }
            let full = ["january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december"][i]
            return w.utf16.count == 3 || JS.startsWith(full, w) ? i + 1 : nil
        }
        var year = 0, mon = 0, day = 0, hour = 0, minute = 0, second = 0, millis = 0
        var offset: Int?
        if let m = legacyNumeric.firstMatch(h) {
            year = num(m, 1)!; mon = num(m, 2)!; day = num(m, 3)!
            hour = num(m, 4) ?? 0; minute = num(m, 5) ?? 0; second = num(m, 6) ?? 0
            if let f = m.range(7) {
                let digits = Array(h.units[f].prefix(3))
                var v = 0
                for d in digits { v = v * 10 + Int(d - 0x30) }
                for _ in digits.count..<3 { v *= 10 }
                millis = v
            }
            if let z = m.range(8) {
                let t = JS.lowercased(h.string(z))
                if t == "z" || t == "gmt" || t == "utc" {
                    offset = 0
                } else {
                    let digits = t.filter { $0.isNumber }
                    let oh = Int(digits.prefix(2))!, om = Int(digits.suffix(2))!
                    offset = (t.hasPrefix("-") ? -1 : 1) * (oh * 60 + om)
                }
            }
        } else if let m = legacyMonthFirst.firstMatch(h), let mo = month(h.string(m.range(1)!)) {
            mon = mo; day = num(m, 2)!; year = num(m, 3)!
        } else if let m = legacyDayFirst.firstMatch(h), let mo = month(h.string(m.range(2)!)) {
            mon = mo; day = num(m, 1)!; year = num(m, 3)!
        } else if let m = legacySlash.firstMatch(h) {
            mon = num(m, 1)!; day = num(m, 2)!; year = num(m, 3)!
        } else {
            return nil
        }
        guard (1...12).contains(mon), (1...31).contains(day), (0...23).contains(hour) || (hour == 24 && minute == 0 && second == 0 && millis == 0),
            (0...59).contains(minute), (0...59).contains(second)
        else { return nil }
        return epochMilliseconds(year, mon, day, hour, minute, second, millis, offsetMinutes: offset, local: offset == nil, timeZone: timeZone)
    }

    private static func epochMilliseconds(
        _ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int, _ second: Int, _ millis: Int, offsetMinutes: Int?, local: Bool,
        timeZone: TimeZone
    ) -> Double? {
        let y = month <= 2 ? year - 1 : year
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let mp = (month + 9) % 12
        let doy = (153 * mp + 2) / 5 + day - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        let days = era * 146097 + doe - 719468
        var ms = Double(days) * 86_400_000 + Double(hour * 3_600_000 + minute * 60_000 + second * 1000 + millis)
        if let off = offsetMinutes {
            ms -= Double(off) * 60_000
        } else if local {
            ms -= Double(timeZone.secondsFromGMT(for: Date(timeIntervalSince1970: ms / 1000))) * 1000
        }
        return abs(ms) <= 8.64e15 ? ms : nil
    }

    private static func parseISODate(_ s: String, timeZone: TimeZone) -> Double? {
        let u = Array(s.utf8)
        var i = 0
        func digits(_ n: Int) -> Int? {
            guard i + n <= u.count else { return nil }
            var v = 0
            for k in 0..<n {
                let c = u[i + k]
                guard c >= 0x30, c <= 0x39 else { return nil }
                v = v * 10 + Int(c - 0x30)
            }
            i += n
            return v
        }
        func eat(_ c: Character) -> Bool {
            if i < u.count, u[i] | 0x20 == c.asciiValue! | 0x20, c.isLetter || u[i] == c.asciiValue! { i += 1; return true }
            return false
        }
        var sign = 1
        var year: Int
        if i < u.count, u[i] == 0x2B || u[i] == 0x2D {
            sign = u[i] == 0x2D ? -1 : 1
            i += 1
            guard let y = digits(6) else { return nil }
            if sign == -1 && y == 0 { return nil }
            year = sign * y
        } else {
            guard let y = digits(4) else { return nil }
            year = y
        }
        var month = 1, day = 1, hour = 0, minute = 0, second = 0, millis = 0
        var hasTime = false
        var offsetMinutes: Int?
        if eat("-") {
            guard let m = digits(2) else { return nil }
            month = m
            if eat("-") {
                guard let d = digits(2) else { return nil }
                day = d
            }
        }
        if eat("T") {
            hasTime = true
            guard let h = digits(2), eat(":"), let mi = digits(2) else { return nil }
            hour = h
            minute = mi
            if eat(":") {
                guard let sec = digits(2) else { return nil }
                second = sec
                if eat(".") {
                    var frac = 0, n = 0
                    while i < u.count, u[i] >= 0x30, u[i] <= 0x39 {
                        if n < 3 { frac = frac * 10 + Int(u[i] - 0x30) }
                        n += 1
                        i += 1
                    }
                    guard n > 0 else { return nil }
                    while n < 3 { frac *= 10; n += 1 }
                    millis = frac
                }
            }
            if eat("Z") {
                offsetMinutes = 0
            } else if i < u.count, u[i] == 0x2B || u[i] == 0x2D {
                let neg = u[i] == 0x2D
                i += 1
                guard let oh = digits(2) else { return nil }
                _ = eat(":")
                guard let om = digits(2) else { return nil }
                offsetMinutes = (neg ? -1 : 1) * (oh * 60 + om)
            }
        }
        guard i == u.count else { return nil }
        guard (1...12).contains(month), (0...23).contains(hour) || (hour == 24 && minute == 0 && second == 0 && millis == 0),
            (0...59).contains(minute), (0...59).contains(second)
        else { return nil }
        // Like V8, any day from 1 to 31 is taken and carries into the next month: 30 February is 1 or 2 March.
        guard (1...31).contains(day) else { return nil }
        return epochMilliseconds(
            year, month, day, hour, minute, second, millis, offsetMinutes: offsetMinutes, local: hasTime && offsetMinutes == nil,
            timeZone: timeZone)
    }
}

/// The moment and place rules are judged at: dates are read against it, and a film's age is counted from its
/// year. The app passes the real ones; the tests pass the moment the goldens were made at.
public struct StreamClock: Sendable {
    public var now: Date
    public var year: Int
    public var timeZone: TimeZone

    public init(now: Date, year: Int, timeZone: TimeZone) {
        self.now = now
        self.year = year
        self.timeZone = timeZone
    }

    public static var system: StreamClock {
        let now = Date()
        return StreamClock(now: now, year: Calendar.current.component(.year, from: now), timeZone: .current)
    }

    var nowMilliseconds: Double { (now.timeIntervalSince1970 * 1000).rounded(.down) }

    /// `Date.parse`, as milliseconds, or nil when it is not a date.
    func parse(_ s: String) -> Double? { JS.parseDate(s, timeZone: timeZone) }
}


extension JSRegex {
    /// `text.replace(regex, replacement)` for a pattern without the `g` flag and a replacement with no `$`.
    func replacingFirst(in s: String, with replacement: String) -> String {
        let u = Array(s.utf16)
        guard let m = firstMatch(JSHaystack(units: u)) else { return s }
        return String(decoding: u[..<m.start] + Array(replacement.utf16) + u[m.end...], as: UTF16.self)
    }
}
