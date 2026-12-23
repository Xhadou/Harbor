import Foundation

/// The clock over a film in full screen (fullscreen-clock.tsx, local-time.ts).
public struct ClockLook: Hashable, Sendable {
    public enum Style: String, Sendable { case glass, minimal, solid, accent }

    public var on = false
    public var hours = "system"
    public var seconds = false
    public var end = true
    public var windowed = false
    public var size = 13.0
    public var style = Style.glass

    public init(settings s: JSON.Object?) {
        on = s?.bool("fullscreenClockEnabled") ?? false
        hours = s?.string("fullscreenClockFormat") ?? "system"
        seconds = s?.bool("fullscreenClockShowSeconds") ?? false
        end = s?.bool("fullscreenClockShowEndTime") ?? true
        windowed = s?.bool("fullscreenClockWindowed") ?? false
        size = min(max((s?["fullscreenClockSizePx"]?.looseDouble ?? 13).rounded(), 11), 24)
        style = s?.string("fullscreenClockStyle").flatMap(Style.init) ?? .glass
    }

    public func text(_ date: Date, seconds: Bool? = nil, locale: Locale = .current, timeZone: TimeZone = .current) -> String {
        var locale = locale
        if hours != "system" {
            var parts = Locale.Components(locale: locale)
            parts.hourCycle = hours == "12h" ? .oneToTwelve : .zeroToTwentyThree
            locale = Locale(components: parts)
        }
        var f = Date.FormatStyle(locale: locale, timeZone: timeZone).hour().minute()
        if seconds ?? self.seconds { f = f.second() }
        return date.formatted(f)
    }

    /// When a film ends if it runs on from here.
    public static func end(from now: Date, duration: Double, position: Double, speed: Double) -> Date? {
        guard duration.isFinite, position.isFinite, duration > 0, position >= 0, speed > 0, duration > position else { return nil }
        return now.addingTimeInterval((duration - position) / speed)
    }
}
