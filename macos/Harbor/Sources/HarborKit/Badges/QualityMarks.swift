import Foundation

/// What a film's picture and sound are, and what it was made from, each as one mark.
public enum QualityMark: Sendable, Hashable, Identifiable {
    public enum Release: Sendable, Hashable { case disc, web, broadcast, camera }
    public enum Range: Sendable, Hashable { case dolbyVision, hdr10Plus, hdr10, hdr, hlg }
    public enum Sound: Sendable, Hashable { case atmos, trueHD, digitalPlus, digital, dtsHDMA, dts }

    /// "4K", "1080p".
    case picture(String)
    case release(Release, String)
    case range(Range)
    case imax
    case sound(Sound)
    /// "5.1", "7.1".
    case channels(String)

    public var id: Self { self }

    public var label: String {
        switch self {
        case .picture(let t), .channels(let t), .release(_, let t): t
        case .imax: "IMAX"
        case .range(let r):
            switch r { case .dolbyVision: "Dolby Vision"; case .hdr10Plus: "HDR10+"; case .hdr10: "HDR10"; case .hdr: "HDR"; case .hlg: "HLG" }
        case .sound(let s):
            switch s {
            case .atmos: "Dolby Atmos"
            case .trueHD: "Dolby TrueHD"
            case .digitalPlus: "Dolby Digital+"
            case .digital: "Dolby Digital"
            case .dtsHDMA: "DTS-HD Master Audio"
            case .dts: "DTS"
            }
        }
    }

    /// The three that matter while it plays: how sharp, how bright, and the sound.
    public static func brief(_ all: [QualityMark]) -> [QualityMark] {
        all.filter { switch $0 { case .picture, .range, .sound: true; default: false } }
    }

    /// What a source says of itself.
    public static func of(_ p: ParsedStream) -> [QualityMark] {
        guard !p.stream.opensPage else { return [] }
        // The parser answers "SD" where it read nothing at all.
        let picture = SourceTable.resolution(p).map { QualityMark.picture($0.rawValue) }
        return [picture, release(p), range(p.hdrFormat), edition(p), sound(p), channels(p.audio.channels)].compactMap(\.self)
    }

    /// What really plays, as mpv has it, with what only the source can say: what it was made from, and what lies
    /// inside a sound that is otherwise like any other of its kind.
    public static func playing(width: Int, height: Int, gamma: String?, codec: String?, channels n: Int?, source p: ParsedStream?) -> [QualityMark] {
        let picture = PictureLabel.resolution(width: width, height: height).map(QualityMark.picture)
        let bright = gamma == "pq" || gamma == "hlg"
        let light: QualityMark? = !bright ? nil : range(p?.hdrFormat) ?? .range(gamma == "hlg" ? .hlg : .hdr)
        let said = p.flatMap(sound)
        let heard: Sound? = switch codec?.lowercased() {
        case "eac3": said == .sound(.atmos) ? .atmos : .digitalPlus
        case "truehd": said == .sound(.atmos) ? .atmos : .trueHD
        case "ac3": .digital
        case "dts", "dca": said == .sound(.dtsHDMA) ? .dtsHDMA : .dts
        default: nil
        }
        return [picture, p.flatMap(release), light, p.flatMap(edition), heard.map(QualityMark.sound), n.flatMap(channels)].compactMap(\.self)
    }

    private static func release(_ p: ParsedStream) -> QualityMark? {
        if p.remux { return .release(.disc, "Remux") }
        return switch p.source {
        case .remux: .release(.disc, "Remux")
        case .bluRay: .release(.disc, "Blu-ray")
        case .bdRip, .dvdRip: .release(.disc, p.source.rawValue)
        case .webDL, .webRip, .hdRip: .release(.web, p.source.rawValue)
        case .hdtv: .release(.broadcast, p.source.rawValue)
        case .cam, .ts, .hdts, .tc, .scr: .release(.camera, p.source.rawValue)
        case .other: nil
        }
    }

    private static func range(_ f: HDRFormat?) -> QualityMark? {
        switch f {
        case .dv, .dvHDR10: .range(.dolbyVision)
        case .hdr10Plus: .range(.hdr10Plus)
        case .hdr10: .range(.hdr10)
        case .hlg: .range(.hlg)
        case nil: nil
        }
    }

    private static func edition(_ p: ParsedStream) -> QualityMark? { p.edition?.uppercased().contains("IMAX") == true ? .imax : nil }

    private static func sound(_ p: ParsedStream) -> QualityMark? {
        if SourceTable.hasAtmos(p) { return .sound(.atmos) }
        return switch p.audio.codec {
        case .trueHD: .sound(.trueHD)
        case .ddPlus: .sound(.digitalPlus)
        case .ac3: .sound(.digital)
        case .dtsHDMA: .sound(.dtsHDMA)
        case .dts: .sound(.dts)
        default: nil
        }
    }

    /// Only of a sound that comes from around the room.
    private static func channels(_ n: Int) -> QualityMark? { n > 5 ? .channels(TrackLabels.channelLabel(layout: nil, count: Double(n))) : nil }
}
