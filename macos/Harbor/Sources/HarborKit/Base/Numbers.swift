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

    static func double(_ s: String) -> Double? {
        let t = s.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty, t.utf8.allSatisfy({ $0 < 0x80 }) else { return nil }
        return Double(t)
    }
}
