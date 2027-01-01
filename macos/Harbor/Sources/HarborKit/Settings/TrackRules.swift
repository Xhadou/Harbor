import Foundation

/// Which tracks a playback may pick by itself, and the second subtitle (track-preferences.ts, use-secondary-sub.ts).
public struct TrackRules: Sendable {
    /// Words that keep a track from being picked.
    public var blocked: [String] = []
    /// With the audio in one of the subtitle languages: only a forced track, or none.
    public var forcedWithNativeAudio = false
    public var secondLanguage: String?
    public var secondOnTop = true
    /// Its size against the main one.
    public var secondScale = 0.85

    public init() {}

    public init(settings: JSON.Object?) {
        guard let s = settings else { return }
        blocked = (s.strings("trackBlockWords") ?? []).map { $0.trimmingCharacters(in: .whitespaces).lowercased() }.filter { !$0.isEmpty }
        forcedWithNativeAudio = s.bool("forcedSubsWhenNativeAudio") ?? false
        secondLanguage = s.string("secondarySubLang").flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : langKey($0) }
        secondScale = min(max(s.double("subSecondaryScale") ?? secondScale, 0.4), 1.4)
        secondOnTop = (s.string("subSecondaryPlacement") ?? "top") == "top"
    }

    /// `tracks` without the blocked ones, or all of them when every one is.
    public func allowed<T>(_ tracks: [T], name: (T) -> String?) -> [T] {
        if blocked.isEmpty { return tracks }
        let kept = tracks.filter { t in
            let n = name(t)?.lowercased() ?? ""
            return !blocked.contains { n.contains($0) }
        }
        return kept.isEmpty ? tracks : kept
    }

    /// Drawn as a picture, so it can't be the second subtitle.
    public static func isPicture(codec: String?) -> Bool {
        let c = codec?.uppercased() ?? ""
        return ["PGS", "HDMV", "DVD_SUB", "DVD SUBTITLE", "DVB", "VOBSUB", "XSUB"].contains { c.contains($0) }
    }

    /// mpv's `secondary-sub-pos`, with the main line at `main`.
    public func secondPosition(main: Double) -> Double { secondOnTop ? 0 : min(max(main - 8, 0), 100) }
}

/// The badges under the player's title: what the picture and sound really are (resolution-label.ts).
public enum PictureLabel {
    /// Named after the nearest size, not the one it reaches: without its black bars a 1080p film is 1920 by 800, and
    /// trimmed at the sides 1916 by 796.
    public static func resolution(width: Int, height: Int) -> String? {
        if width <= 0 && height <= 0 { return nil }
        if height >= 1944 || width >= 3456 { return "4K" }
        if height >= 1296 || width >= 2304 { return "1440p" }
        if height >= 972 || width >= 1728 { return "1080p" }
        if height >= 648 || width >= 1152 { return "720p" }
        if height >= 432 || width >= 768 { return "480p" }
        return "SD"
    }

    /// `gamma` is mpv's; `format` what the source said it was.
    public static func hdr(gamma: String?, format: String?) -> String? {
        guard gamma == "pq" || gamma == "hlg" else { return nil }
        let f = format?.uppercased() ?? ""
        return f.hasPrefix("DV") ? "DV" : f.contains("HDR10+") ? "HDR10+" : "HDR"
    }

    public static func audio(codec: String?, channels: Int?) -> String? {
        let name: String? = switch codec?.lowercased() {
        case "eac3": "Dolby Digital+"
        case "ac3": "Dolby Digital"
        case "truehd": "Dolby TrueHD"
        case "dts", "dca": "DTS"
        case let c?: c.uppercased()
        case nil: nil
        }
        let layout = channels.map { TrackLabels.channelLabel(layout: nil, count: Double($0)) } ?? ""
        let text = [name, layout.isEmpty ? nil : layout].compactMap { $0 }.joined(separator: " ")
        return text.isEmpty ? nil : text
    }
}
