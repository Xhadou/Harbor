import Foundation

/// What of a channel to record, and what the file is called (dvr-modal/utils.ts, dvr.rs).
public enum RecordingPlan {
    public enum Kind: String, Hashable, Sendable { case current, currentNext = "current-next", next, custom }

    public struct Choice: Hashable, Sendable, Identifiable {
        public var kind: Kind
        /// How long from now, the wait for a later programme included.
        public var seconds: Int
        /// How long what is wanted runs.
        public var length: Int
        public var title: String?
        /// The programme named in the choice: of two, the second.
        public var named: String?
        public var startMs: Int?
        public var endMs: Int?
        public var id: Kind { kind }
    }

    public static func choices(current: Programme?, next: Programme?, nowMs now: Int) -> [Choice] {
        func seconds(_ ms: Int) -> Int { max(60, Int((Double(ms) / 1000).rounded())) }
        var out: [Choice] = []
        if let c = current, c.endMs > now {
            let s = seconds(c.endMs - now)
            out.append(Choice(kind: .current, seconds: s, length: s, title: c.title, named: c.title, endMs: c.endMs))
        }
        if let c = current, let n = next, n.endMs > now {
            let s = seconds(n.endMs - now)
            out.append(Choice(kind: .currentNext, seconds: s, length: s, title: "\(c.title) + \(n.title)", named: n.title, endMs: n.endMs))
        }
        if let n = next {
            let start = max(now, n.startMs), s = seconds(n.endMs - start)
            if s > 60, start > now + 10_000 {
                out.append(Choice(kind: .next, seconds: s + max(0, Int((Double(n.startMs - now) / 1000).rounded())), length: s, title: n.title, named: n.title, startMs: n.startMs, endMs: n.endMs))
            }
        }
        out.append(Choice(kind: .custom, seconds: 3600, length: 3600))
        return out
    }

    public static let minutes = 5...720

    /// "Channel - Programme (2026-12-22 2015)".
    public static func fileName(channel: String, programme: String?, at date: Date, in zone: TimeZone = .current) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = zone
        let d = cal.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let stamp = String(format: "%d-%02d-%02d %02d%02d", d.year!, d.month!, d.day!, d.hour!, d.minute!)
        func plain(_ s: String) -> String { s.filter { !#"\/:*?"<>|"#.contains($0) }.trimmingCharacters(in: .whitespacesAndNewlines) }
        let p = programme.map(plain) ?? ""
        return p.isEmpty ? "\(plain(channel)) (\(stamp))" : "\(plain(channel)) - \(p) (\(stamp))"
    }

    /// Any text as one file's name: a playlist or a guide names it, so it must not lead elsewhere.
    public static func safe(_ raw: String) -> String {
        var s = String(String.UnicodeScalarView(raw.unicodeScalars.map { #"/\:*?"<>|"#.unicodeScalars.contains($0) || $0.properties.generalCategory == .control ? "_" : $0 }))
        s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        while s.hasSuffix(".") { s.removeLast() }
        while s.hasPrefix(".") { s.removeFirst() }
        // 255 bytes is the most a name may have; room for the ending and a number.
        while s.utf8.count > 230 { s.removeLast() }
        return s.isEmpty ? "recording" : s
    }

    /// A path for it that nothing stands at yet.
    public static func path(in folder: URL, name: String, taken: (URL) -> Bool = { FileManager.default.fileExists(atPath: $0.path) }) -> URL {
        let base = safe(name)
        var url = folder.appending(path: base + ".ts"), n = 2
        while taken(url) { url = folder.appending(path: "\(base) \(n).ts"); n += 1 }
        return url
    }

    public static func length(_ seconds: Int) -> String {
        let m = Int((Double(seconds) / 60).rounded())
        if m < 60 { return "\(m) min" }
        return m % 60 > 0 ? "\(m / 60)h \(m % 60)m" : "\(m / 60)h"
    }
}
