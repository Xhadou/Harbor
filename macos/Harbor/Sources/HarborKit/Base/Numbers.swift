import Foundation

extension Int {
    /// Kotlin `Double.toLong()`: toward zero, saturating, NaN as 0.
    init(kotlin d: Double) {
        if d.isNaN { self = 0 } else if d >= 9.223372036854775807e18 { self = .max } else if d <= -9.223372036854775808e18 { self = .min } else { self = Int(d) }
    }

    /// Kotlin `Double.toInt()`: the same, held to 32 bits.
    init(kotlinInt d: Double) {
        if d.isNaN { self = 0 } else if d >= 2147483647 { self = Int(Int32.max) } else if d <= -2147483648 { self = Int(Int32.min) } else { self = Int(d) }
    }

    /// Kotlin `Long.toInt()`: the low 32 bits.
    var wrappedToInt32: Int { Int(Int32(truncatingIfNeeded: self)) }
}

enum Num {
    /// Java `Math.round`: halves go up, also below zero.
    static func javaRound(_ x: Double) -> Int { Int(kotlin: (x + 0.5).rounded(.down)) }

    /// Java's `"%.1f".format(Locale.US, x)`: the shortest decimal the number prints as, rounded half up.
    /// (C's printf rounds the exact binary value, so 8.35 prints 8.3 where Java prints 8.4.)
    static func oneDecimal(_ x: Double) -> String {
        guard x.isFinite else { return x.isNaN ? "NaN" : (x < 0 ? "-Infinity" : "Infinity") }
        guard let d = Decimal(string: "\(x)", locale: Locale(identifier: "en_US_POSIX")) else { return "0.0" }
        var scaled = d * 10
        var rounded = Decimal()
        NSDecimalRound(&rounded, &scaled, 0, .plain)
        let n = NSDecimalNumber(decimal: rounded).int64Value
        let magnitude = n < 0 ? -n : n
        return (n < 0 ? "-" : "") + "\(magnitude / 10).\(magnitude % 10)"
    }

    private static let javaFloat = try! NSRegularExpression(pattern: #"^[+-]?(?:NaN|Infinity|(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?[fFdD]?|0[xX](?:[0-9a-fA-F]+\.?[0-9a-fA-F]*|\.[0-9a-fA-F]+)[pP][+-]?\d+[fFdD]?)$"#)

    /// Kotlin `String.toDoubleOrNull()`: what Java's `Double.parseDouble` takes, so "NaN", "Infinity",
    /// a trailing f or d and hex floats too, and no other spelling of infinity or not-a-number.
    static func double(_ s: String) -> Double? {
        var t = Substring(s)
        while let f = t.unicodeScalars.first, f.value <= 0x20 { t = t.dropFirst() }
        while let l = t.unicodeScalars.last, l.value <= 0x20 { t = t.dropLast() }
        let text = String(t)
        guard text.utf8.allSatisfy({ $0 < 0x80 }),
              javaFloat.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil else { return nil }
        var body = text
        let negative = body.hasPrefix("-")
        if body.hasPrefix("-") || body.hasPrefix("+") { body.removeFirst() }
        if body == "NaN" { return .nan }
        if body == "Infinity" { return negative ? -.infinity : .infinity }
        if let last = body.last, "fFdD".contains(last), !body.lowercased().hasPrefix("0x") || body.lowercased().contains("p") {
            body.removeLast()
        }
        guard let v = Double(body) else { return nil }
        return negative ? -v : v
    }
}
