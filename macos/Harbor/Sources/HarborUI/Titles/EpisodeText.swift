import HarborKit
import SwiftUI

@MainActor enum EpisodeText {
    private static var locale: Locale { Locale(identifier: Words.current.language) }

    static func day(_ ms: Int) -> String {
        Date(timeIntervalSince1970: Double(ms) / 1000).formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, locale: locale))
    }

    static func date(_ s: String?) -> String? {
        guard let s, let ms = Optional(isoMs(s)), ms > 0 else { return nil }
        // Midnight in Greenwich stands for a day, which is the same everywhere.
        let day = s.contains("T00:00:00")
        return Date(timeIntervalSince1970: Double(ms) / 1000).formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, locale: locale, timeZone: day ? .gmt : .current))
    }

    /// "yesterday", "3 days ago"
    static func ago(_ ms: Int) -> String { Date(timeIntervalSince1970: Double(min(ms, nowMs())) / 1000).formatted(.relative(presentation: .named).locale(locale)) }

    /// "Apr 2013 – Sep 2013", or "Oct 2026 – Current" while it runs.
    static func months(_ from: String?, _ to: String?, runs: Bool = false) -> String? {
        func month(_ s: String?) -> String? {
            guard let ms = s.map({ isoMs("\($0.prefix(10))T00:00:00.000Z") }), ms > 0 else { return nil }
            return Date(timeIntervalSince1970: Double(ms) / 1000).formatted(Date.FormatStyle(locale: locale, timeZone: .gmt).month(.abbreviated).year())
        }
        guard let a = month(from) else { return nil }
        if runs { return "\(a) – \(tr("Current"))" }
        return month(to).map { $0 == a ? a : "\(a) – \($0)" } ?? a
    }

    /// "Watched · yesterday", "42% watched · 3 days ago"
    static func seen(_ e: EpisodeItem, _ title: TitleModel) -> String? {
        let at = title.seenAt(e).map(ago)
        if title.watched.contains(e.video.key) { return [tr("Watched"), at].compactMap { $0 }.joined(separator: " · ") }
        guard let p = title.part(e), p > 0.01 else { return nil }
        return [tr("{pct}% watched", ["pct": Int((p * 100).rounded())]), at].compactMap { $0 }.joined(separator: " · ")
    }

    /// What is left of one that was begun.
    static func left(_ e: EpisodeItem, _ part: Double?) -> String? {
        guard let p = part, p > 0.01, let m = e.runtime else { return nil }
        return tr("{n}m left", ["n": max(1, Int((Double(m) * (1 - p)).rounded()))])
    }
}

/// What an episode offers besides playing it.
struct EpisodeDeeds {
    let play: () -> Void
    var details: (() -> Void)?
    var reviews: (() -> Void)?
}
