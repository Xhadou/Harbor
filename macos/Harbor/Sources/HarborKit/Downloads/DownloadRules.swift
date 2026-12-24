import Foundation

/// What became of several downloads asked for the same thing (runDownloadBatch in downloads-store.ts).
public struct DownloadBatch: Equatable, Sendable {
    public var done = 0
    /// No longer in a state for it once their turn came.
    public var skipped = 0
    public var failed: [Failure] = []

    public struct Failure: Equatable, Sendable {
        public var name: String
        public var why: String
        public init(name: String, why: String) { (self.name, self.why) = (name, why) }
    }

    public init(done: Int = 0, skipped: Int = 0, failed: [Failure] = []) { (self.done, self.skipped, self.failed) = (done, skipped, failed) }

    /// Nil where all of it went as asked: the list shows that by itself.
    public var message: String? {
        guard skipped > 0 || !failed.isEmpty else { return nil }
        let count = tr("{done} completed, {failed} failed, {skipped} changed or unavailable.", ["done": done, "failed": failed.count, "skipped": skipped])
        return ([count] + failed.map { "\($0.name): \($0.why)" }).joined(separator: "\n")
    }
}

extension DownloadGroup {
    /// Every download of a show, those a filter hides too; cancelled ones only among themselves (downloads.tsx, allDownloads).
    public static func whole(_ title: String, of items: [DownloadItem], under filter: DownloadFilter) -> [DownloadItem] {
        items.filter { $0.titleId == title && $0.season != nil && (filter == .canceled) == ($0.status == .canceled) }
    }
}

extension DownloadText {
    /// The time left in full, hours with their minutes. `up`: a minute begun counts, as in the list under the
    /// Downloads button (compactEta); else it is rounded, as over the player's button (formatEta).
    public static func leftInFull(_ d: DownloadItem, speed: Double, up: Bool) -> String? {
        guard speed > 0, let total = d.total else { return nil }
        let rest = Double(max(0, total - d.received)) / speed
        if up {
            let s = max(1, Int(rest.rounded(.up)))
            if s < 60 { return tr("{s}s left", ["s": s]) }
            let m = Int((Double(s) / 60).rounded(.up))
            return s < 3600 ? tr("{m}m left", ["m": m]) : hours(m / 60, m % 60)
        }
        guard rest > 0 else { return nil }
        let s = Int(rest.rounded())
        if s < 60 { return tr("{s}s left", ["s": s]) }
        if s < 3600 { return tr("{m}m left", ["m": Int((Double(s) / 60).rounded())]) }
        return hours(s / 3600, Int((Double(s % 3600) / 60).rounded()))
    }

    private static func hours(_ h: Int, _ m: Int) -> String { m > 0 ? tr("{h}h {m}m left", ["h": h, "m": m]) : tr("{h}h left", ["h": h]) }

    /// What the player's button says of a download under way (download-button.tsx, formatTooltip).
    public static func tip(_ d: DownloadItem, speed: Double) -> String {
        var parts = [d.total == nil ? exact(Double(d.received)) : "\(Int((d.ratio * 100).rounded()))%"]
        if d.status == .paused { parts.append(tr("Paused")) } else {
            if speed > 0 { parts.append("\(exact(speed))/s") }
            if let left = leftInFull(d, speed: speed, up: false) { parts.append(left) }
        }
        return (parts + [tr("click to cancel")]).joined(separator: " · ")
    }

    static func exact(_ b: Double) -> String {
        if b < 1024 { return "\(Int(b.rounded())) B" }
        if b < 1_048_576 { return String(format: "%.1f KB", b / 1024) }
        if b < 1_073_741_824 { return String(format: "%.1f MB", b / 1_048_576) }
        return String(format: "%.2f GB", b / 1_073_741_824)
    }
}
