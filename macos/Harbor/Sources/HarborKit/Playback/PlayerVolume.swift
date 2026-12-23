import Foundation

/// The volume and mute as they were left, for the next film and the next launch (player-volume.ts).
/// Kept on this Mac and not per profile: it is about the room and its speakers.
public struct PlayerVolume: Hashable, Sendable {
    /// Percent; past 100 is boosted.
    public var percent = 100.0
    public var muted = false

    public static let key = "harbor.player.volume.v1"

    public init(percent: Double = 100, muted: Bool = false) { self.percent = percent; self.muted = muted }

    /// `most`: how far this profile lets it be boosted.
    public init(_ store: any Store, most: Double) {
        guard let o = (try? JSON(parsing: store.string(Self.key) ?? ""))?.object else { return }
        if let v = o["volume"]?.double, (0...6).contains(v) { percent = min(v * 100, most) }
        muted = o["muted"]?.bool == true
    }

    public func keep(in store: any Store) {
        store.set(JSON.object(["volume": JSON((percent * 100).rounded() / 10000), "muted": .bool(muted)]).serialized, for: Self.key)
    }
}

/// The volume slider: plain from 0 to 100 %, and with a part for the boost once the volume is past
/// that (transport-utils.ts).
public struct VolumeScale: Hashable, Sendable {
    /// How much of a boosted slider the ordinary volume takes.
    public static let ordinary = 0.64

    public var most: Double
    public var boosted: Bool

    public init(most: Double, boosted: Bool) { self.most = max(most, 100); self.boosted = boosted && most > 100 }

    /// Where a volume stands, 0 to 1.
    public func share(_ percent: Double) -> Double {
        let v = min(max(percent, 0), boosted ? most : 100)
        guard boosted else { return v / 100 }
        return v <= 100 ? v / 100 * Self.ordinary : Self.ordinary + (v - 100) / (most - 100) * (1 - Self.ordinary)
    }

    /// The volume at a place; it catches at 100 % and at nothing.
    public func percent(at share: Double) -> Double {
        let f = min(max(share, 0), 1)
        let v = !boosted ? f * 100 : f <= Self.ordinary ? f / Self.ordinary * 100 : 100 + (f - Self.ordinary) / (1 - Self.ordinary) * (most - 100)
        return abs(v - 100) < 6 ? 100 : v < 3 ? 0 : v.rounded()
    }

    /// Amber just past 100 %, red at the most: red, green and blue, 0 to 1.
    public func color(_ percent: Double) -> (Double, Double, Double) {
        guard percent > 100 else { return (1, 1, 1) }
        let t = most > 100 ? min(1, (percent - 100) / (most - 100)) : 0
        return ((249 - t * 29) / 255, (115 - t * 77) / 255, (22 + t * 16) / 255)
    }
}

/// Where the seek bar was let go: it stays there until the picture has come after it (seek-bar.tsx).
public struct SeekHold: Hashable, Sendable {
    public static let longest = 2.5
    public var target: Double
    public var since: Date

    public init(target: Double, since: Date) { self.target = target; self.since = since }

    public func over(at position: Double, now: Date) -> Bool {
        abs(position - target) < 0.75 || now.timeIntervalSince(since) >= Self.longest
    }
}

/// How far the jump buttons and the arrow keys go (seek-step.ts).
public enum SeekStep {
    public static let all = [1, 3, 5, 10, 15, 30, 60, 90]

    /// What the menu offers before "All times": the usual ones, and the one that is set.
    public static func usual(with now: Int) -> [Int] { Set([5, 10, 30, now]).sorted() }
}

/// Speeds and sleep times of the viewer's own (speed-menu.tsx). Nil when one can't be added.
public enum OwnPresets {
    public static func speed(_ text: String, to list: [Double]) -> [Double]? {
        guard let n = number(text) else { return nil }
        let v = (n * 100).rounded() / 100
        guard (0.1...4).contains(v), !list.contains(v), !PlayerExtras.usualSpeeds.contains(v) else { return nil }
        return list + [v]
    }

    public static func minutes(_ text: String, hours: Bool, to list: [Int]) -> [Int]? {
        guard let n = number(text), n < 2000 else { return nil }
        let m = Int((hours ? n * 60 : n).rounded())
        guard (1...1440).contains(m), !list.contains(m), !SleepTimer.minutes.contains(m) else { return nil }
        return list + [m]
    }

    /// "1.35", and "1,35" where that is how it is written.
    private static func number(_ text: String) -> Double? {
        Double(text.trimmed.replacingOccurrences(of: ",", with: ".")).flatMap { $0.isFinite ? $0 : nil }
    }
}

/// A subtitle that can be dropped on the film.
public func isSubtitleFile(_ name: String) -> Bool {
    ["srt", "ass", "ssa", "vtt", "sub"].contains((name as NSString).pathExtension.lowercased())
}
