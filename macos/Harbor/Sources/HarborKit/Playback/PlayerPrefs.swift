import Foundation

/// The player choices a profile syncs from its Mac (settings/defaults.ts), with the Mac's defaults
/// for what it leaves out or holds out of range.
public struct PlayerPrefs: Hashable, Sendable {
    public var seekBackSec: Double = 10
    public var seekForwardSec: Double = 10
    public var seekShortSec: Double = 3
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
        autoPlayNext = s["autoPlayNextEpisode"]?.looseBool ?? autoPlayNext
        nextEpisodeLeadSec = number("nextEpisodeLeadSec", in: -1...600).map { Int($0) } ?? nextEpisodeLeadSec
        defaultSpeed = number("defaultPlaybackSpeed", in: 0.25...3) ?? defaultSpeed
        volumeBoostMax = number("volumeBoostMax", in: 1...6) ?? volumeBoostMax
    }
}

/// More of the player's choices, for what the Mac shows around the film (settings/defaults.ts).
public struct PlayerExtras: Hashable, Sendable {
    public var peerChip = true
    public var seekPictures = true
    public var confirmLeave = true
    public var escLeavesFullScreen = true
    public var castConverts = true
    public var hdrToSdr = true
    public var macEDR = false

    public init(settings s: JSON.Object?) {
        peerChip = s?.bool("playerP2pChip") ?? true
        seekPictures = s?.bool("seekPreviewEnabled") ?? true
        confirmLeave = s?.bool("playerConfirmLeave") ?? true
        escLeavesFullScreen = s?.bool("playerEscExitsFullscreen") ?? true
        castConverts = s?.bool("castAlwaysTranscode") ?? true
        hdrToSdr = s?.bool("playerHdrToSdr") ?? true
        macEDR = s?.bool("playerMacEdr") ?? false
    }
}
