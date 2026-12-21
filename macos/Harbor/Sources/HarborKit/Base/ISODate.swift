import Foundation

/// Dates as the TV app wrote and read them, in UTC with English digits: `isoMs`/`isoOf` of
/// `SimpleDateFormat`, `Instant`'s own text, and the strict parsers java.time gives.
public enum ISODate {
    /// Days since 1970-01-01 of a civil date; months and days out of range roll over, as a lenient calendar does.
    static func days(year: Int, month: Int, day: Int) -> Int {
        let m0 = month - 1
        let y = year + Int((Double(m0) / 12).rounded(.down))
        let m = m0 - 12 * Int((Double(m0) / 12).rounded(.down)) + 1
        let yy = m <= 2 ? y - 1 : y
        let era = (yy >= 0 ? yy : yy - 399) / 400
        let yoe = yy - era * 400
        let doy = (153 * (m + (m > 2 ? -3 : 9)) + 2) / 5
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146097 + doe - 719468 + (day - 1)
    }

    static func civil(fromDays z0: Int) -> (year: Int, month: Int, day: Int) {
        let z = z0 + 719468
        let era = (z >= 0 ? z : z - 146096) / 146097
        let doe = z - era * 146097
        let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let d = doy - (153 * mp + 2) / 5 + 1
        let m = mp < 10 ? mp + 3 : mp - 9
        return (yoe + era * 400 + (m <= 2 ? 1 : 0), m, d)
    }

    private static func floorDiv(_ a: Int, _ b: Int) -> Int { Int((Double(a) / Double(b)).rounded(.down)) }

    private static func pad(_ n: Int, _ width: Int) -> String {
        let s = String(abs(n))
        return (n < 0 ? "-" : "") + String(repeating: "0", count: max(0, width - s.count)) + s
    }

    /// "2026-12-22T00:00:00.000Z" (`isoOf`); `fraction` off gives `Instant.toString`'s shape.
    static func text(_ ms: Int, fraction: Bool) -> String {
        let day = floorDiv(ms, 86_400_000)
        let rest = ms - day * 86_400_000
        let (y, m, d) = civil(fromDays: day)
        let year = y > 9999 ? "+" + String(y) : pad(y, 4)
        var out = "\(year)-\(pad(m, 2))-\(pad(d, 2))T\(pad(rest / 3_600_000, 2)):\(pad(rest / 60_000 % 60, 2)):\(pad(rest / 1000 % 60, 2))"
        let milli = rest % 1000
        if fraction { out += "." + pad(milli, 3) } else if milli != 0 { out += "." + pad(milli, 3) }
        return out + "Z"
    }

    /// `Instant.ofEpochMilli(ms).toString()`
    public static func instantText(_ ms: Int) -> String { text(ms, fraction: false) }

    private struct Scanner {
        let b: [UInt8]
        var i = 0
        init(_ s: String) { b = Array(s.utf8) }
        mutating func digits() -> Int? {
            let start = i
            var v = 0
            while i < b.count, b[i] >= 0x30, b[i] <= 0x39 {
                let (r, o) = v.multipliedReportingOverflow(by: 10)
                if o { return nil }
                v = r + Int(b[i] - 0x30)
                i += 1
            }
            return i > start ? v : nil
        }
        mutating func take(_ c: Character) -> Bool {
            guard i < b.count, b[i] == c.asciiValue! else { return false }
            i += 1
            return true
        }
        var done: Bool { i == b.count }
    }

    /// `SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'")` or the same without the milliseconds, UTC and lenient: text after
    /// the Z is ignored, numbers keep as many digits as there are and out-of-range ones carry over.
    static func parseLenient(_ s: String, fraction: Bool) -> Int? {
        var p = Scanner(s)
        guard let y = p.digits(), p.take("-"), let mo = p.digits(), p.take("-"), let d = p.digits(), p.take("T"),
              let h = p.digits(), p.take(":"), let mi = p.digits(), p.take(":"), let sec = p.digits() else { return nil }
        var ms = 0
        if fraction { guard p.take("."), let f = p.digits() else { return nil }; ms = f }
        guard p.take("Z") else { return nil }
        return days(year: y, month: mo, day: d) * 86_400_000 + h * 3_600_000 + mi * 60_000 + sec * 1000 + ms
    }

    /// `java.time.Instant.parse`: a full second, optional fraction up to nine digits, then Z or an offset.
    public static func instantMs(_ s: String) -> Int? {
        let b = Array(s.utf8)
        func num(_ at: Int, _ n: Int) -> Int? {
            guard at + n <= b.count else { return nil }
            var v = 0
            for k in at..<at + n { guard b[k] >= 0x30, b[k] <= 0x39 else { return nil }; v = v * 10 + Int(b[k] - 0x30) }
            return v
        }
        func at(_ i: Int, _ c: Character) -> Bool { i < b.count && b[i] == c.asciiValue! }
        guard let y = num(0, 4), at(4, "-"), let mo = num(5, 2), at(7, "-"), let d = num(8, 2), at(10, "T"),
              let h = num(11, 2), at(13, ":"), let mi = num(14, 2), at(16, ":"), let sec = num(17, 2),
              (1...12).contains(mo), (1...daysIn(month: mo, year: y)).contains(d), h < 24, mi < 60, sec <= 60 else { return nil }
        var i = 19
        var ms = 0
        if at(i, ".") {
            i += 1
            let start = i
            while i < b.count, b[i] >= 0x30, b[i] <= 0x39 { i += 1 }
            let n = i - start
            guard (1...9).contains(n) else { return nil }
            let padded = String(decoding: b[start..<i], as: UTF8.self) + String(repeating: "0", count: 9 - n)
            ms = Int(padded.prefix(3))!
        }
        var offset = 0
        if at(i, "Z") { i += 1 } else if at(i, "+") || at(i, "-") {
            let sign = b[i] == UInt8(ascii: "-") ? -1 : 1
            guard let oh = num(i + 1, 2), at(i + 3, ":"), let om = num(i + 4, 2), oh <= 18, om < 60 else { return nil }
            offset = sign * (oh * 3600 + om * 60)
            i += 6
        } else { return nil }
        guard i == b.count else { return nil }
        return days(year: y, month: mo, day: d) * 86_400_000 + h * 3_600_000 + mi * 60_000 + min(sec, 59) * 1000 + ms - offset * 1000
    }

    static func daysIn(month: Int, year: Int) -> Int {
        switch month {
        case 2: (year % 4 == 0 && (year % 100 != 0 || year % 400 == 0)) ? 29 : 28
        case 4, 6, 9, 11: 30
        default: 31
        }
    }

    /// `LocalDate.parse` at the start of the day in UTC: "2027-01-05", strictly.
    public static func dateMs(_ s: String) -> Int? {
        let b = Array(s.utf8)
        guard b.count == 10, b[4] == UInt8(ascii: "-"), b[7] == UInt8(ascii: "-") else { return nil }
        func num(_ r: Range<Int>) -> Int? {
            var v = 0
            for k in r { guard b[k] >= 0x30, b[k] <= 0x39 else { return nil }; v = v * 10 + Int(b[k] - 0x30) }
            return v
        }
        guard let y = num(0..<4), let m = num(5..<7), let d = num(8..<10), (1...12).contains(m), (1...daysIn(month: m, year: y)).contains(d) else { return nil }
        return days(year: y, month: m, day: d) * 86_400_000
    }
}

/// Milliseconds since 1970 of an ISO time, 0 when it isn't one (the TV's `isoMs`).
public func isoMs(_ s: String) -> Int {
    ISODate.parseLenient(s, fraction: true) ?? ISODate.parseLenient(s, fraction: false) ?? 0
}

/// "2026-12-22T00:00:00.000Z" for a time (the TV's `isoOf`).
public func isoOf(_ ms: Int) -> String { ISODate.text(ms, fraction: true) }
