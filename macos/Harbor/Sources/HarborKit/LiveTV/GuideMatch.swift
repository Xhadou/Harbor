import Foundation

/// Which programmes of a guide are a channel's (src/lib/iptv/epg-resolver.ts).
public struct GuideMatch: Sendable {
    public let guide: GuideIndex
    /// Hours every programme is moved by (Settings).
    public var offsetHours: Double
    /// Guide channels picked by hand, by channel id.
    public var overrides: [String: String]
    /// How many channels share a guide id.
    private let shares: [String: Int]

    public init(guide: GuideIndex, channels: [LiveChannel], offsetHours: Double = 0, overrides: [String: String] = [:]) {
        var n: [String: Int] = [:]
        for ch in channels { if let id = ch.tvgId.given { n[id, default: 0] += 1 } }
        self.init(guide: guide, shares: n, offsetHours: offsetHours, overrides: overrides)
    }

    public init(guide: GuideIndex, shares: [String: Int], offsetHours: Double, overrides: [String: String]) {
        self.guide = guide; self.shares = shares; self.offsetHours = offsetHours; self.overrides = overrides
    }

    /// The guide's id for the channel; nil when nothing in it is certain enough.
    public func guideId(_ ch: LiveChannel) -> String? {
        if let own = overrides[ch.id] { return guide.has(own) ? own : nil }
        guard let id = ch.tvgId.given, guide.has(id) else {
            let key = Self.nameKey(ch.name)
            guard key.utf16.count >= 3, let id = guide.id(named: key), guide.has(id) else { return nil }
            return id
        }
        if (shares[id] ?? 0) <= 1 { return id }
        // Playlists give one id to unrelated channels: then the name has to agree with it.
        let wanted = Self.words(Self.spaced(id))
        if wanted.isEmpty { return nil }
        let has = Set(Self.words(ch.name)), bare = Self.bare(ch.name)
        return wanted.allSatisfy { has.contains($0) || ($0.utf8.count >= 4 && bare.utf8Contains($0)) } ? id : nil
    }

    /// Its programmes in order, none overlapping another.
    public func slots(_ ch: LiveChannel) -> [GuideSlot] {
        guard let id = guideId(ch) else { return [] }
        let hours = (ch.attrs["tvg-shift"].given.map { JS.parseFloat($0).flatMap { $0.isFinite ? $0 : nil } ?? 0 } ?? 0) + offsetHours
        let ms = hours * 3_600_000
        let moved = guide.slots(id).map { s in
            ms == 0 ? s : GuideSlot(record: s.record, startMs: Int(kotlin: Double(s.startMs) + ms), endMs: Int(kotlin: Double(s.endMs) + ms))
        }
        return Self.withoutOverlaps(moved)
    }

    public func now(_ ch: LiveChannel, _ nowMs: Int) -> (current: Programme?, next: Programme?) {
        let (c, n) = Self.at(slots(ch), nowMs)
        return (c.map(guide.programme), n.map(guide.programme))
    }

    /// Merged guides list a programme twice, or with slightly other times: the longer one stays.
    static func withoutOverlaps(_ slots: [GuideSlot]) -> [GuideSlot] {
        var out: [GuideSlot] = []
        for s in slots.filter({ $0.endMs > $0.startMs }).stableSorted(by: { $0.startMs != $1.startMs ? $0.startMs < $1.startMs : $0.endMs > $1.endMs }) {
            guard let last = out.last, s.startMs < last.endMs else { out.append(s); continue }
            if s.endMs - s.startMs > last.endMs - last.startMs { out[out.count - 1] = s }
        }
        return out
    }

    /// What is on at `now`, and what follows (findCurrent).
    public static func at(_ slots: [GuideSlot], _ now: Int) -> (current: GuideSlot?, next: GuideSlot?) {
        var lo = 0, hi = slots.count - 1
        while lo <= hi {
            let mid = (lo + hi) / 2
            if now < slots[mid].startMs { hi = mid - 1 } else if now >= slots[mid].endMs { lo = mid + 1 } else {
                return (slots[mid], mid + 1 < slots.count ? slots[mid + 1] : nil)
            }
        }
        return (nil, lo < slots.count ? slots[lo] : nil)
    }

    private static let noise: Set<String> = [
        "hd", "fhd", "uhd", "4k", "sd", "raw", "alt", "backup", "channel", "channels", "network", "tv", "the", "and", "of", "for", "us", "usa", "uk", "ca", "mx", "br", "am", "fm",
    ]

    static func bare(_ s: String) -> String {
        String(decoding: JS.lowercased(s).utf8.filter { ($0 >= 0x61 && $0 <= 0x7A) || ($0 >= 0x30 && $0 <= 0x39) }, as: UTF8.self)
    }

    static func nameKey(_ s: String) -> String {
        ArabicText.has(s) ? ArabicText.normalized(s).replacingOccurrences(of: " ", with: "") : bare(s)
    }

    private static func words(_ s: String) -> [String] {
        JS.lowercased(s).utf8.split { !(($0 >= 0x61 && $0 <= 0x7A) || ($0 >= 0x30 && $0 <= 0x39)) }.compactMap { w in
            let t = String(decoding: Array(w), as: UTF8.self)
            return (w.count >= 2 || w.allSatisfy { $0 <= 0x39 }) && !noise.contains(t) ? t : nil
        }
    }

    private static let marks = JSRegex(#"[._\-:]+"#, "g"), camel = JSRegex("([a-z])([A-Z])", "g"), acronym = JSRegex("([A-Z]+)([A-Z][a-z])", "g")
    /// "SkySports.uk" as "Sky Sports uk".
    private static func spaced(_ id: String) -> String {
        func apart(_ h: JSHaystack, _ m: JSMatch) -> String { h.string(m.range(1)!) + " " + h.string(m.range(2)!) }
        let s = camel.replacing(in: marks.replacing(in: id) { _, _ in " " }, apart)
        return acronym.replacing(in: s, apart)
    }
}
