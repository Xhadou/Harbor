import Foundation

/// The player choices a profile syncs from its Mac (settings/defaults.ts), with the Mac's defaults
/// for what it leaves out or holds out of range.
public struct PlayerPrefs: Hashable, Sendable {
    public var seekBackSec: Double = 10
    public var seekForwardSec: Double = 10
    public var seekShortSec: Double = 3
    public var seekShortForwardSec: Double = 3
    public var autoPlayNext = true
    /// -1: 4% of the length, within 15 to 45 seconds; 0: no Up Next card.
    public var nextEpisodeLeadSec = -1
    public var defaultSpeed: Double = 1
    /// How far the volume goes past 100%, as a multiple (1 to 6).
    public var volumeBoostMax: Double = 2

    public init() {}

    public init(settings: JSON.Object?) {
        self.init()
        guard let s = settings else { return }
        func number(_ k: String, in range: ClosedRange<Double>) -> Double? {
            s[k]?.looseDouble.flatMap { $0.isFinite && range.contains($0) ? $0 : nil }
        }
        seekBackSec = number("seekBackStepSec", in: 1...600) ?? seekBackSec
        seekForwardSec = number("seekForwardStepSec", in: 1...600) ?? seekForwardSec
        seekShortSec = number("seekBackStepShortSec", in: 0.5...120) ?? seekShortSec
        seekShortForwardSec = number("seekForwardStepShortSec", in: 0.5...120) ?? seekShortForwardSec
        autoPlayNext = s["autoPlayNextEpisode"]?.looseBool ?? autoPlayNext
        nextEpisodeLeadSec = number("nextEpisodeLeadSec", in: -1...600).map { Int($0) } ?? nextEpisodeLeadSec
        defaultSpeed = number("defaultPlaybackSpeed", in: 0.25...3) ?? defaultSpeed
        volumeBoostMax = number("volumeBoostMax", in: 1...6) ?? volumeBoostMax
    }
}
