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
        defaultSpeed = number("defaultPlaybackSpeed", in: 0.1...4) ?? defaultSpeed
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
    public var volumeCard = true
    public var cardPlace = CardPlace.top
    public var speeds: [Double] = []
    public var sleepMinutes: [Int] = []
    public var lockButton = false
    public var delayCard = true
    public var delayPlace = DelayPlace()
    public var chapterMarks = false
    public var seekLook = SeekLook(settings: nil)
    public var clock = ClockLook(settings: nil)
    /// Panels over the film are plain black.
    public var blackMenus = false
    public var layoutStyle = PlayerLayout.Style.standard
    public var queueLeads = true
    public var subtitleFolder = ""
    public var embeddedFirst = false
    /// A better subtitle that is found later takes the place of the one picked by itself.
    public var betterLater = false
    /// Subtitles are chosen before the film starts.
    public var asksSubtitles = false
    public var subtitleDot = true
    public var secondLanguage: String?
    public var volumeMax = 200.0
    public var audioDevice = ""
    var oled = false
    var evenOut = false
    var audioShape = ""

    /// Where the player's short confirmations stand.
    /// Where the subtitle timing shows while it is nudged, and how large.
    public struct DelayPlace: Hashable, Sendable {
        /// -1 left or top, 0 the middle, 1 right or bottom.
        public var x = 0, y = 1
        public var text = 13.0

        public init() {}

        init(_ place: String, size: String) {
            x = place.hasSuffix("left") ? -1 : place.hasSuffix("right") ? 1 : 0
            y = place.hasPrefix("top") ? -1 : place.hasPrefix("bottom") ? 1 : 0
            text = ["small": 11.5, "large": 15][size] ?? 13
        }
    }

    public enum CardPlace: String, Sendable { case top, center, topLeft = "top-left", topRight = "top-right" }

    /// The speeds the menu always has; the viewer's own come between them.
    public static let usualSpeeds = [0.5, 0.75, 1, 1.25, 1.5, 1.75, 2]
    public var allSpeeds: [Double] { Set(Self.usualSpeeds + speeds).sorted() }
    public var allSleepMinutes: [Int] { Set(SleepTimer.minutes + sleepMinutes).sorted() }

    /// HDR shown on an ordinary picture, as the current app asks mpv to do it; nothing touches a
    /// film that is not HDR.
    public var toneMapping: [(String, String)] {
        guard hdrToSdr else {
            return [("tone-mapping", "auto"), ("gamut-mapping-mode", "auto"), ("target-trc", "auto"), ("target-prim", "auto"), ("target-contrast", "auto")]
        }
        return [
            ("tone-mapping", "spline"), ("gamut-mapping-mode", "perceptual"), ("hdr-compute-peak", "yes"),
            ("hdr-contrast-recovery", "0.30"), ("hdr-peak-percentile", "99.995"), ("dither-depth", "auto"),
            ("target-trc", "bt.1886"), ("target-prim", "bt.709"), ("target-contrast", oled ? "inf" : "auto"),
        ]
    }

    /// HDR sent to the display as it is.
    public var showsHDR: Bool { macEDR && !hdrToSdr }

    /// mpv's filter list for the sound; a limiter keeps whatever they add from clipping.
    public var audioFilters: String {
        var parts: [String] = []
        if evenOut { parts.append("dynaudnorm=f=500:g=31:p=0.9:m=4:b=1") }
        switch audioShape {
        case "bass": parts.append("lavfi=[bass=g=7:f=110:w=0.6]")
        case "voice": parts.append("lavfi=[equalizer=f=300:t=q:w=1:g=-3,equalizer=f=2800:t=q:w=1:g=5]")
        case "bass-reduce": parts.append("lavfi=[bass=g=-8:f=110:w=0.6]")
        case "night": parts.append("lavfi=[acompressor=ratio=3:threshold=-20dB:attack=20:release=300:makeup=4dB]")
        default: break
        }
        if !parts.isEmpty { parts.append("lavfi=[alimiter=limit=0.97]") }
        return parts.joined(separator: ",")
    }

    public init(settings s: JSON.Object?) {
        volumeCard = s?.bool("playerVolumeHud") ?? true
        cardPlace = s?.string("playerVolumeHudPosition").flatMap(CardPlace.init(rawValue:)) ?? .top
        speeds = (s?.array("customPlaybackSpeeds") ?? []).compactMap(\.double).filter { (0.1...4).contains($0) }
        sleepMinutes = (s?.array("customSleepMinutes") ?? []).compactMap(\.looseInt).filter { (1...1440).contains($0) }
        lockButton = s?.bool("playerScreenLockEnabled") ?? false
        delayCard = s?.bool("subOffsetIndicatorEnabled") ?? true
        delayPlace = DelayPlace(s?.string("subOffsetIndicatorPosition") ?? "bottom", size: s?.string("subOffsetIndicatorSize") ?? "medium")
        chapterMarks = s?.bool("seekBarChapters") ?? false
        seekLook = SeekLook(settings: s)
        clock = ClockLook(settings: s)
        blackMenus = s?.bool("playerMenuBlack") ?? false
        layoutStyle = s?.string("playerChromeTheme") == "stremio" ? .stremio : .standard
        queueLeads = s?.bool("queueDrivesNav") ?? true
        subtitleFolder = s?.string("localSubtitleFolder") ?? ""
        embeddedFirst = s?.bool("preferEmbeddedSubs") ?? false
        betterLater = s?.bool("subtitleAutoUpgrade") ?? false
        asksSubtitles = s?.bool("subtitlePreselect") ?? false
        subtitleDot = s?.bool("showSubtitleIndicator") ?? true
        secondLanguage = s?.string("secondarySubLang").flatMap { $0.isEmpty ? nil : $0 }
        volumeMax = min(max(s?.double("volumeBoostMax") ?? 2, 1), 6) * 100
        audioDevice = s?.string("audioDevice") ?? ""
        oled = s?.string("playerDisplayPanel") == "oled"
        evenOut = s?.bool("audioNormalize") ?? false
        audioShape = s?.string("audioProfile") ?? ""
        peerChip = s?.bool("playerP2pChip") ?? true
        seekPictures = s?.bool("seekPreviewEnabled") ?? true
        confirmLeave = s?.bool("playerConfirmLeave") ?? true
        escLeavesFullScreen = s?.bool("playerEscExitsFullscreen") ?? true
        castConverts = s?.bool("castAlwaysTranscode") ?? true
        hdrToSdr = s?.bool("playerHdrToSdr") ?? true
        macEDR = s?.bool("playerMacEdr") ?? false
    }
}
