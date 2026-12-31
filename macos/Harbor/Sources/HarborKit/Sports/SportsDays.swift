import Foundation

/// The viewer's days. A day is written "20261223"; sources ask for either the viewer's day or the
/// UTC dates it touches.
public struct SportsDays: Sendable {
    public var zone: TimeZone
    public var now: @Sendable () -> Int

    public init(zone: TimeZone = .autoupdatingCurrent, now: @escaping @Sendable () -> Int = { nowMs() }) { self.zone = zone; self.now = now }

    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = zone
        return c
    }

    public var today: String { stamp(now()) }
    /// The viewer's year.
    public var year: Int { Int(today.prefix(4)) ?? 0 }

    /// `dayStamp`
    public func stamp(_ ms: Int) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: Date(timeIntervalSince1970: Double(ms) / 1000))
        return Self.text(c.year!, c.month!, c.day!)
    }

    static func text(_ y: Int, _ m: Int, _ d: Int) -> String { String(format: "%04d%02d%02d", y, m, d) }
    static func parts(_ day: String) -> (Int, Int, Int)? {
        let u = Array(day.utf8)
        guard u.count >= 8, let v = Int(String(decoding: u[0..<8], as: UTF8.self)) else { return nil }
        return (v / 10000, v / 100 % 100, v % 100)
    }

    /// `addDays`
    public static func adding(_ n: Int, to day: String) -> String {
        guard let (y, m, d) = parts(day) else { return day }
        let c = ISODate.civil(fromDays: ISODate.days(year: y, month: m, day: d) + n)
        return text(c.year, c.month, c.day)
    }

    /// The moment the day begins for the viewer.
    public func start(of day: String) -> Int {
        guard let (y, m, d) = Self.parts(day), let date = calendar.date(from: DateComponents(year: y, month: m, day: d)) else { return 0 }
        return Int((date.timeIntervalSince1970 * 1000).rounded())
    }

    /// `monthStamps`: whole months are asked for, as ranges of days are refused.
    static func months(from day: String, days: Int) -> [String] {
        let a = String(day.prefix(6)), b = String(adding(days, to: day).prefix(6))
        return a == b ? [a] : [a, b]
    }

    /// `utcCalendarDates`: "2026-12-23", one or two of them.
    func utcDates(_ day: String) -> [String] {
        guard Self.parts(day) != nil else { return [] }
        let a = String(isoOf(start(of: day)).prefix(10)), b = String(isoOf(start(of: Self.adding(1, to: day)) - 1).prefix(10))
        return a == b ? [a] : [a, b]
    }

    /// `liveDateRange`: what went on past midnight counts as today's.
    public func liveRange(_ today: String) -> String {
        let dates = (utcDates(Self.adding(-1, to: today)) + utcDates(today)).sorted().map { $0.replacingOccurrences(of: "-", with: "") }
        return "\(dates.first ?? today)-\(dates.last ?? today)"
    }

    public func isOn(_ game: SportsGame, _ day: String) -> Bool { stamp(game.startMs) == day }

    /// `Date.parse`; 0 for what is no date.
    func parse(_ text: String?) -> Int { text.flatMap { JS.parseDate($0, timeZone: zone) }.map { Int($0) } ?? 0 }
    func parseOrNil(_ text: String) -> Int? { JS.parseDate(text, timeZone: zone).map { Int($0) } }

    private static let zoned = JSRegex(#"[zZ]$|[+-]\d{2}:?\d{2}$"#)
    /// `sportsDbTimestamp`: TheSportsDB's times without a zone are UTC.
    func dbTime(timestamp: String?, date: String?, time: String?) -> Int? {
        let raw = timestamp?.nilIfEmpty ?? "\(date ?? "null")T\(time?.nilIfEmpty ?? "00:00:00")"
        return parseOrNil(Self.zoned.test(raw) ? raw : raw + "Z")
    }

    private static let dayShape = JSRegex(#"^\d{4}-\d{2}-\d{2}$"#)
    /// `publishedDateOnly`
    static func dateOnly(timestamp: String?, date: String?, time: String?) -> String? {
        if JS.truthy(timestamp) { return nil }
        let clock = JS.trim(time ?? "")
        if !clock.isEmpty, clock != "00:00:00", clock != "00:00" { return nil }
        let day = JS.trim(date ?? "")
        return dayShape.test(day) ? day : nil
    }

    private static let finished = JSRegex("^(?:FT|AET|PEN|Finished|Match Finished|Final|Finals|After Extra Time|Match Ended|Ended|Complete|Completed|Result|Results)$", "i")
    static func isFinished(_ status: String?) -> Bool { finished.test(JS.trim(status ?? "")) }

    /// `formatSportsEventDate`: a day without a time is said without one, wherever the viewer is.
    public func label(_ game: SportsGame, short: Bool = false, locale: Locale) -> String {
        if let day = game.dateOnly {
            guard Self.dayShape.test(day), let ms = parseOrNil(day + "T12:00:00Z") else { return "" }
            return format(ms, short ? "MMMd" : "EEEMMMd", locale, .gmt)
        }
        return game.startMs == 0 ? "" : format(game.startMs, short ? "MMMdjmm" : "EEEMMMdjmm", locale, zone)
    }
    public func clock(_ ms: Int, locale: Locale) -> String { format(ms, "jmm", locale, zone) }
    public func format(_ ms: Int, _ template: String, _ locale: Locale, _ zone: TimeZone? = nil) -> String {
        DateFormats.shared.string(Date(timeIntervalSince1970: Double(ms) / 1000), template, locale, zone ?? self.zone)
    }
}

/// Formatters are slow to make, so each is kept. Its key holds all that may change under it: the
/// viewer's zone, language, calendar and 12- or 24-hour clock.
private final class DateFormats: @unchecked Sendable {
    static let shared = DateFormats()
    private let lock = NSLock()
    private var made: [String: DateFormatter] = [:]

    func string(_ date: Date, _ template: String, _ locale: Locale, _ zone: TimeZone) -> String {
        let key = "\(locale.identifier)|\(locale.hourCycle)|\(locale.calendar.identifier)|\(zone.identifier)|\(template)"
        return lock.withLock {
            if let f = made[key] { return f.string(from: date) }
            let f = DateFormatter()
            f.locale = locale
            f.timeZone = zone
            f.setLocalizedDateFormatFromTemplate(template)
            made[key] = f
            return f.string(from: date)
        }
    }
}

extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

extension SportsDays {
    /// A date as a source writes it, for showing.
    public func day(of text: String) -> Date? { parseOrNil(text).map { Date(timeIntervalSince1970: Double($0) / 1000) } }
}
