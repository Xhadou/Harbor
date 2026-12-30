import Foundation

/// A source described from what was parsed out of it, not the text its addon wrote.
public struct SourceFacts: Sendable, Hashable {
    /// "4K Remux", "1080p WEB-DL", or "Unknown quality".
    public var quality: String
    /// HDR, video format, audio, edition, size: each already display text.
    public var facts: [String]
}

public enum SourceSort: String, Sendable, CaseIterable {
    case `default` = "default"
    case sizeDesc = "size-desc"
    case sizeAsc = "size-asc"
    case seedersDesc = "seeders-desc"
}

public protocol SourceSortable {
    var size: Double? { get }
    var seeders: Double? { get }
}

extension ParsedStream: SourceSortable {}
extension TableSource: SourceSortable {}

public enum TrackLabels {
    private static let channelsByCount: [Int: String] = [1: "Mono", 2: "Stereo", 3: "2.1", 6: "5.1", 7: "6.1", 8: "7.1"]
    private static let layoutParens = JSRegex(#"\(.*\)$"#)
    private static let layoutNumbers = JSRegex(#"^\d\.\d(\.\d)?$"#)
    private static let unknownCount = JSRegex(#"^unknown(\d+)$"#)

    /// "5.1" for what the player reports as "5.1(side)" or as six channels.
    public static func channelLabel(layout: String?, count: Double?) -> String {
        let raw = JS.lowercased(JS.trim(layout ?? ""))
        let rawUnits = Array(raw.utf16)
        let base = JS.trim(String(decoding: StreamParser.replaceAll(layoutParens, rawUnits, with: []), as: UTF16.self))
        if base == "mono" { return "Mono" }
        if base == "stereo" { return "Stereo" }
        let h = JSHaystack(base)
        if layoutNumbers.test(h) { return base }
        let unknown = unknownCount.firstMatch(h)
        var channels = 0.0
        if let count, count > 0 {
            channels = count
        } else if let unknown {
            channels = JS.parseInt(h.units[unknown.range(1)!]) ?? 0
        }
        if channels > 0 {
            if channels == channels.rounded(), channels < 100, let known = channelsByCount[Int(channels)] { return known }
            return "\(JS.string(channels)) ch"
        }
        return base
    }
}

public enum SourceDescription {
    private static func sourceLabel(_ s: Source) -> String { s == .bluRay ? "Blu-ray" : s == .remux ? "Remux" : s.rawValue }

    private static func hdrLabel(_ h: HDRFormat) -> String {
        switch h {
        case .dv, .dvHDR10: "Dolby Vision"
        default: h.rawValue
        }
    }

    private static func videoLabel(_ c: Codec) -> String? {
        switch c {
        case .hevc: "HEVC"
        case .avc: "H.264"
        case .av1: "AV1"
        case .vp9: "VP9"
        case .mpeg2: "MPEG-2"
        case .other: nil
        }
    }

    private static func audioLabel(_ c: AudioCodec) -> String? {
        switch c {
        case .atmos: "Dolby Atmos"
        case .trueHD: "Dolby TrueHD"
        case .dtsHDMA: "DTS-HD MA"
        case .dts: "DTS"
        case .ddPlus: "Dolby Digital+"
        case .ac3: "Dolby Digital"
        case .aac: "AAC"
        case .opus: "Opus"
        case .flac: "FLAC"
        case .other: nil
        }
    }

    public static func formatSize(_ bytes: Double?) -> String? {
        guard let bytes, bytes.isFinite, bytes > 0 else { return nil }
        let gb = bytes / 1_073_741_824
        if gb >= 1 { return "\(JS.string(Double(JS.toFixed(gb, 1))!)) GB" }
        return "\(JS.string(max(1, JS.round(bytes / 1_048_576)))) MB"
    }

    private static func audioFact(_ s: ParsedStream) -> String? {
        let codec = audioLabel(s.audio.codec)
        let layout = s.audio.channels > 2 ? TrackLabels.channelLabel(layout: nil, count: Double(s.audio.channels)) : ""
        let text = [codec, layout].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
        return text.isEmpty ? nil : text
    }

    public static func facts(_ s: ParsedStream) -> SourceFacts {
        let statesNothing = s.resolution == .sd && s.source == .other && s.codec == .other && s.hdrFormat == nil
            && s.audio.codec == .other
        let release = s.remux ? "Remux" : s.source == .other ? "" : sourceLabel(s.source)
        let quality = statesNothing ? "Unknown quality" : [s.resolution.rawValue, release].filter { !$0.isEmpty }.joined(separator: " ")
        var facts: [String] = []
        if let h = s.hdrFormat { facts.append(hdrLabel(h)) }
        if let v = videoLabel(s.codec) { facts.append(v) }
        if let a = audioFact(s) { facts.append(a) }
        if let e = s.edition.map({ JS.trim($0) }), !e.isEmpty { facts.append(e) }
        if let size = formatSize(s.size) { facts.append(size) }
        return SourceFacts(quality: quality, facts: facts)
    }

    /// The facts no `QualityMark` stands for: the codec of the picture, a plain sound, the edition.
    public static func unmarked(_ s: ParsedStream) -> [String] {
        let marks = QualityMark.of(s), sounds = marks.contains { if case .sound = $0 { true } else { false } }
        let edition = s.edition.map { JS.trim($0) }.flatMap { $0.isEmpty || (marks.contains(.imax) && $0.uppercased() == "IMAX") ? nil : $0 }
        return [videoLabel(s.codec), sounds ? nil : audioLabel(s.audio.codec), edition].compactMap(\.self)
    }

    /// A stable sort; sources without the sorted value always stay at the end.
    public static func sort<T: SourceSortable>(_ streams: [T], by order: SourceSort) -> [T] {
        func sizeOf(_ s: T) -> Double? { s.size.flatMap { $0 > 0 ? $0 : nil } }
        func seedersOf(_ s: T) -> Double? { s.seeders.flatMap { $0 >= 0 ? $0 : nil } }
        let pick: (T) -> Double?
        switch order {
        case .sizeDesc, .sizeAsc: pick = sizeOf
        case .seedersDesc: pick = seedersOf
        case .default: return streams
        }
        let direction: Double = order == .sizeAsc ? 1 : -1
        return StreamScoring.stableSorted(streams) { a, b in
            let av = pick(a), bv = pick(b)
            guard let x = av, let y = bv else { return av == nil && bv == nil ? 0 : av == nil ? 1 : -1 }
            return (x - y) * direction
        }
    }
}
