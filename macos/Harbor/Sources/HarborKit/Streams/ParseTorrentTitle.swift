import Foundation

/// A port of the `parse-torrent-title` 3.0.1 package, whose default handlers the stream parser relies on.
/// Every handler still runs, and still cuts the title where it matched, but only the fields the parser
/// reads are kept.
struct PTTResult {
    var title: [UInt16] = []
    var year: Int?
    var resolution: String?
    var codec: String?
    var channels: Channels?
    var bitdepth: Int?
    var group: String?
    var season: Int?
    var episode: Int?
    var extended = false, theatrical = false, uncut = false, openmatte = false
    var hardcoded = false, proper = false, repack = false, remastered = false
    var unrated = false, criterion = false
    var audioFound = false

    enum Channels {
        case text(String)
        case number(Double)
    }
}

enum PTT {
    private enum Field {
        case none, year, resolution, extended, theatrical, uncut, openmatte, hardcoded, proper, repack
        case remastered, unrated, criterion, codec, audio, channels, bitdepth, group, season, episode
    }

    private enum Kind { case string, lowercase, boolean, integer }

    private struct Handler {
        let field: Field
        let rx: JSRegex
        let kind: Kind
        let value: String?
        let number: Double?
        let skipIfFound: Bool
    }

    private enum Step {
        case match(Handler)
        case codecFix
        case channelsFix
    }

    private static func h(
        _ field: Field, _ pattern: String, _ flags: String = "", _ kind: Kind = .string,
        value: String? = nil, number: Double? = nil, skip: Bool = false
    ) -> Step {
        .match(Handler(field: field, rx: JSRegex(pattern, flags), kind: kind, value: value, number: number, skipIfFound: skip))
    }

    private static let steps: [Step] = [
        // Year
        h(.year, #"[^a-zA-Z0-9](?!^)[([]?((?:19[0-9]|20[012])[0-9])[)\]]?"#, "", .integer),
        // Resolution
        h(.resolution, #"([0-9]{3,4}[pi])"#, "i", .lowercase),
        h(.resolution, #"\b(4k)"#, "i", .lowercase),
        h(.resolution, #"FHD|\b1080\b"#, "i", value: "1080p"),
        h(.resolution, #"UHD"#, "i", value: "4k"),
        h(.extended, #"EXTENDED(?:[\s.]CUT)?"#, "i", .boolean),
        h(.theatrical, #"Theatrical(?:[. ]Cut)?"#, "", .boolean),
        h(.uncut, #".+\bUNCUT\b"#, "i", .boolean),
        h(.openmatte, #"OPEN[. ]MATTE"#, "i", .boolean),
        h(.none, #"\bDS4K\b"#, "i"),
        h(.none, #"\bhybrid(\b|\d)"#, "i"),
        h(.none, #"CONVERT"#),
        h(.hardcoded, #"HC|HARDCODED"#, "", .boolean),
        h(.none, #"REMUX"#, "i"),
        h(.proper, #"\b(?:REAL.)?PROPER\b"#, "i", .boolean),
        h(.repack, #"REPACK|RERIP"#, "i", .boolean),
        h(.none, #"\b[iI]NTERNAL\b"#),
        h(.none, #"\bRetail\b"#, "i"),
        h(.remastered, #"\bRemaster(?:ed)?\b"#, "i", .boolean),
        h(.unrated, #"\bunrated|uncensored\b"#, "i", .boolean),
        h(.none, #"(?<=\b[12]\d{3}\b).*(\b|\.)\b(Extras?|Bonus|Extended[ ._-]Clip|Special Feature[s]?)\b"#, "i"),
        h(.criterion, #"\bCriterion\b"#, "", .boolean),
        h(.none, #"(?:\b|[Dd](?:vd|VD))(R[0-9])"#),
        h(.none, #"\b(MKV|AVI|MP4)\b"#, "i"),
        // Source
        h(.none, #"\b(?:HD-?)?CAM\b"#),
        h(.none, #"\b(?:HD-?)?T(?:ELE)?S(?:YNC)?\b"#, "i"),
        h(.none, #"\bHD-?Rip\b"#, "i"),
        h(.none, #"\bBRRip\b"#, "i"),
        h(.none, #"\bBDRip|BluRayRip\b"#, "i"),
        h(.none, #"\bDVDRip\b"#, "i"),
        h(.none, #"\bDVD(?:R[0-9])?\b"#, "i"),
        h(.none, #"\bDVDscr\b"#, "i"),
        h(.none, #"\b(?:HD-?)?TVRip\b"#, "i"),
        h(.none, #"\bTC\b"#),
        h(.none, #"\bPPVRip\b"#, "i"),
        h(.none, #"\bR5\b"#, "i"),
        h(.none, #"\bVHSSCR\b"#, "i"),
        h(.none, #"((?:\bBlu-?Ray)|((?:\b|\d)BR))\b"#, "i"),
        h(.none, #"\bWEB(?:-?DL)?\b(?!-?RIP)"#, "i"),
        h(.none, #"\bWEB-?Rip\b"#, "i"),
        h(.none, #"\b(?:DL|WEB|BD|BR)MUX\b"#, "i"),
        h(.none, #"\b(DivX|XviD)\b"#),
        h(.none, #"HDTV"#, "i"),
        h(.none, #"\bIMAX[. -]Enhanced\b"#, "i"),
        h(.none, #"\bIMAX\b"#, "i"),
        h(.none, #"\bHDDVD\b"#, "i"),
        h(.none, #"\bNTSC\b"#, "i"),
        h(.none, #"\bPAL\b"#, "i"),
        // Service
        h(.none, #"\bAMZN|Amazon\b"#, "i"),
        h(.none, #"\bAUBC\b"#, "i"),
        h(.none, #"\bATVP\b"#, "i"),
        h(.none, #"\bBNGE\b"#, "i"),
        h(.none, #"\bDLWP\b"#, "i"),
        h(.none, #"\bDSCP\b"#, "i"),
        h(.none, #"\bDSNP\b"#, "i"),
        h(.none, #"\bFDNG\b"#, "i"),
        h(.none, #"\bHULU\b"#, "i"),
        h(.none, #"\bH?MAX\b"#),
        h(.none, #"\b(?<!DTS-HD[\s\-\.])MA\b"#, "i"),
        h(.none, #"\b(NFLX|NF|Netflix)\b"#, "i"),
        h(.none, #"\biT(?:unes)\b"#),
        h(.none, #"\bPCOK\b"#, "i"),
        h(.none, #"\bROKU\b"#, "i"),
        h(.none, #"\bSKST\b"#, "i"),
        h(.none, #"\bSTAN\b"#, "i"),
        // Codec
        h(.codec, #"h[-. ]?265|hevc"#, "i", value: "h265"),
        h(.codec, #"h[-. ]?264|avc"#, "i", value: "h264"),
        h(.codec, #"dvix|mpeg2|divx|xvid|x[-. ]?26[45]"#, "i", .lowercase),
        .codecFix,
        // Color
        h(.none, #"\bHDR(?:10)?\b"#, "i"),
        h(.none, #"\bSDR\b"#, "i"),
        h(.none, #"\b(?:DV|DoVi|Dolby\sVision)\b"#, "i"),
        // Audio
        h(.audio, #"\bATMOS\b|DA\d"#, "i", value: "atmos"),
        h(.audio, #"MD|MP3|mp3|FLAC|TrueHD"#, "", .lowercase),
        h(.audio, #"\bDD-EX(\b|\d)"#, "i", value: "dd-ex"),
        h(.audio, #"\bDD(?:\+|P)|EAC-?3"#, "i", value: "ddp"),
        h(.audio, #"\b(DD(?!-EX)(?:\b|\d)|AC-?3)"#, "i", value: "dd"),
        h(.audio, #"AAC(?:[. ]?2[. ]0)?"#, "", value: "aac"),
        h(.audio, #"DTS-ES"#, "", .lowercase),
        h(.audio, #"DTS-HD[\s-.]?(MA|Master Audio)"#, "", value: "dts-hd-ma"),
        h(.audio, #"DTS(?:[- ]?HD)"#, "", value: "dts-hd", skip: true),
        h(.audio, #"DTS"#, "", value: "dts", skip: true),
        // Channels
        h(.channels, #"\d+[.\s](?:1|0)\b"#, "i"),
        h(.channels, #"2(?:ch)"#, "", number: 2.0),
        h(.channels, #"6(?:ch)"#, "", number: 5.1),
        h(.channels, #"8(?:ch)"#, "", number: 7.1),
        .channelsFix,
        // Bit depth, sample rate
        h(.bitdepth, #"\b(8|10|12|16|24)[-\s.]?bits?\b"#, "i", .integer),
        h(.none, #"\b((?:\d+)(?:\.\d+)?)[-\s.]?kHz?\b"#, "i"),
        // Group, encoder
        h(.group, #"-[ ([]*(?:\w+[ \][)]+)?(\w+(?:\.\w+)?(?<!\.mkv|\.mp4))[)\]]?(?:\.(?:mkv|mp4))?$"#, "i"),
        h(.none, #"-[ ([]*(?:(\w+)[ \][)]+)\w+(?:\.\w+)?(?<!\.mkv|\.mp4)[)\]]?(?:\.(?:mkv|mp4))?$"#, "i"),
        // Season
        h(.season, #"([0-9]{1,2})xall"#, "i", .integer),
        h(.season, #"S([0-9]{1,2}) ?E[0-9]{1,2}"#, "i", .integer),
        h(.season, #"([0-9]{1,2})x[0-9]{1,2}"#, "", .integer),
        h(.season, #"(?:Saison|Season)[. _-]?([0-9]{1,2})"#, "i", .integer),
        h(.season, #"\bS([0-9]{1,2})(?![0-9])"#, "i", .integer),
        // Episode
        h(.episode, #"S[0-9]{1,2} ?E([0-9]{1,5})"#, "i", .integer),
        h(.episode, #"[0-9]{1,2}x([0-9]{1,5})"#, "", .integer),
        h(.episode, #"[ée]p(?:isode)?[. _-]?([0-9]{1,5})"#, "i", .integer),
        // Language
        h(.none, #"\bMULTi(?:Lang|-audio|-VF2)?\b"#, "i"),
        h(.none, #"Dual(?:[- ]Audio)?|[ .]DL[ .]"#, "i"),
        h(.none, #"\bRUS\b"#, "i"),
        h(.none, #"\bUKR\b"#, "i"),
        h(.none, #"\bJPN\b"#, "i"),
        h(.none, #"\bENG(?:LISH)?\b"#, "i"),
        h(.none, #"\bNL\b"#),
        h(.none, #"\bNORDiC\b"#),
        h(.none, #"\bViETNAM\b"#),
        h(.none, #"\bFLEMISH\b"#),
        h(.none, #"\bGERMAN\b"#, "i"),
        h(.none, #"\bDUBBED\b"#),
        h(.none, #"\bNORDIC\b"#),
        h(.none, #"\bRoSubbed\b"#, "i"),
        h(.none, #"\b(ITA(?:LIAN)?|iTA(?:LiAN)?)\b"#),
        h(.none, #"\bFR(?:ENCH)?\b"#),
        h(.none, #"\bTruefrench|VF(?:[FI])\b"#, "i"),
        h(.none, #"\bVOST(?:(?:F(?:R)?)|A)?|SUBFRENCH\b"#, "i"),
    ]

    /// `parse(title)` of the package.
    static func parse(_ hay: JSHaystack) -> PTTResult {
        var r = PTTResult()
        let n = hay.count
        var endOfTitle = n
        for step in steps {
            var index = 0
            switch step {
            case .match(let hd):
                if hd.skipIfFound, hd.field == .audio, r.audioFound { continue }
                guard let m = hd.rx.firstMatch(hay), m.end > m.start else { continue }
                index = m.start
                store(hd, m, hay, &r)
            case .codecFix:
                if let c = r.codec, !c.isEmpty {
                    var s = c
                    if let i = s.firstIndex(where: { $0 == " " || $0 == "." || $0 == "-" }) { s.remove(at: i) }
                    r.codec = s
                }
            case .channelsFix:
                if case .text(let t)? = r.channels, !t.isEmpty {
                    var s = t
                    if let i = s.firstIndex(of: " ") { s.replaceSubrange(i...i, with: ".") }
                    r.channels = .number(JS.parseFloat(s) ?? .nan)
                }
            }
            if index > 0, index < endOfTitle { endOfTitle = index }
        }
        r.title = cleanTitle(Array(hay.units[0..<endOfTitle]))
        return r
    }

    private static func store(_ hd: Handler, _ m: JSMatch, _ hay: JSHaystack, _ r: inout PTTResult) {
        if hd.field == .none { return }
        // The first group when it matched something, else the whole match.
        var range = m.range(0)!
        if let g = m.range(1), g.count > 0 { range = g }
        let text: () -> String = { hay.string(range) }
        switch hd.field {
        case .none: break
        case .year:
            if r.year == nil { r.year = Int(JS.parseInt(hay.units[range]) ?? 0) }
        case .resolution:
            if r.resolution == nil { r.resolution = hd.value ?? (hd.kind == .lowercase ? JS.lowercased(text()) : text()) }
        case .extended: r.extended = true
        case .theatrical: r.theatrical = true
        case .uncut: r.uncut = true
        case .openmatte: r.openmatte = true
        case .hardcoded: r.hardcoded = true
        case .proper: r.proper = true
        case .repack: r.repack = true
        case .remastered: r.remastered = true
        case .unrated: r.unrated = true
        case .criterion: r.criterion = true
        case .codec:
            if r.codec == nil { r.codec = hd.value ?? (hd.kind == .lowercase ? JS.lowercased(text()) : text()) }
        case .audio: r.audioFound = true
        case .channels:
            if r.channels == nil {
                if let v = hd.number { r.channels = .number(v) } else { r.channels = .text(text()) }
            }
        case .bitdepth:
            if r.bitdepth == nil { r.bitdepth = Int(JS.parseInt(hay.units[range]) ?? 0) }
        case .group:
            if r.group == nil { r.group = text() }
        case .season:
            if r.season == nil { r.season = Int(JS.parseInt(hay.units[range]) ?? 0) }
        case .episode:
            if r.episode == nil { r.episode = Int(JS.parseInt(hay.units[range]) ?? 0) }
        }
    }

    /// The package's `cleanTitle`.
    private static func cleanTitle(_ raw: [UInt16]) -> [UInt16] {
        var a = 0, b = raw.count
        while a < b, raw[a] == 0x2E { a += 1 }
        while b > a, raw[b - 1] == 0x2E { b -= 1 }
        var t = Array(raw[a..<b])
        if !t.contains(0x20), t.contains(0x2E) { t = t.map { $0 == 0x2E ? 0x20 : $0 } }
        t = t.map { $0 == 0x5F ? 0x20 : $0 }
        if t.last == 0x28 {
            t.removeLast()
        } else if t.count >= 2, t[t.count - 2] == 0x2D, t[t.count - 1] == 0x20 {
            t.removeLast(2)
        }
        return JS.trim(t)
    }
}
