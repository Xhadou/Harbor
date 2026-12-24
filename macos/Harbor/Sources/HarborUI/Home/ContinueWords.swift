import Foundation
import HarborKit

extension ContinueItem {
    /// "S2 E4 · The Long Night", "S1 E2 · 12m left", "in 2d 4h".
    func line(episode name: String?, now: Date) -> String {
        let place = season.flatMap { s in episode.map { tr("S{s} E{e}", ["s": s, "e": $0]) } }
        return [place, countdown(now: now) ?? (upNext == true ? tr("Up Next") : name ?? left)].compactMap { $0 }.joined(separator: " · ")
    }

    /// A tracker says how far, not how long.
    private var left: String? {
        guard durationMs > 0, from == nil else { return nil }
        let minutes = max(0, Int((Double(durationMs - offsetMs) / 60_000).rounded())), h = minutes / 60, m = minutes % 60
        if h == 0 { return tr("{m}m left", ["m": m]) }
        return m == 0 ? tr("{h}h left", ["h": h]) : tr("{h}h {m}m left", ["h": h, "m": m])
    }
}
