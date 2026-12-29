import Foundation

/// Reads what a source is from the text an addon wrote for it: the quality, the codecs, the size, whether a
/// debrid service holds it, and which episode it is.
public enum StreamParser {
    public static func parse(_ stream: AddonStream) -> ParsedStream {
        let filenameLine = StreamFilename.line(of: stream)
        var joined: [UInt16] = []
        for part in [filenameLine, units(stream.title), units(stream.description), units(stream.name)] where !part.isEmpty {
            if !joined.isEmpty { joined.append(0x20) }
            joined += part
        }
        let text = JSHaystack(units: joined)
        let lineHay = JSHaystack(units: filenameLine)
        let ptt = PTT.parse(filenameLine.isEmpty ? text : lineHay)

        // The package can return "[" as the title of a bracket-prefixed Arabic release.
        var nativeScriptTitle: [UInt16]?
        if let m = arabicRun.firstMatch(lineHay) {
            let t = JS.trim(lineHay.slice(m.range()!))
            if !t.isEmpty { nativeScriptTitle = t }
        }

        let resolution = mapResolution(ptt.resolution)
        let source = detectSource(text)
        let size = parseSize(text, stream.behaviorHints?.videoSize)
        let cached = StreamCacheFlags.parse(
            text, bingeGroup: stream.behaviorHints?.bingeGroup, addonName: stream.addonName, url: stream.url)
        let releaseGroup = ptt.group
        var normalized: String?
        if let g = releaseGroup, !g.isEmpty {
            normalized = String(
                decoding: JS.uppercased(Array(g.utf16)).filter { ($0 >= 0x41 && $0 <= 0x5A) || ($0 >= 0x30 && $0 <= 0x39) },
                as: UTF16.self)
        }
        let span = EpisodeSpan.parse(filenameLine.isEmpty ? text : lineHay)
        let season = span?.season ?? ptt.season
        let episode = span?.episode ?? ptt.episode
        let episodeEnd = span?.episodeEnd ?? episode

        let title: String
        if let native = nativeScriptTitle, JS.trim(ptt.title).count < 3 {
            title = String(decoding: native, as: UTF16.self)
        } else {
            title = String(decoding: ptt.title, as: UTF16.self)
        }

        return ParsedStream(
            stream: stream,
            parsedTitle: title,
            episodeTitle: episodeTitle(filenameLine, ptt.season, ptt.episode),
            resolution: resolution,
            hdrFormat: detectHdr(text),
            codec: mapCodec(ptt.codec ?? ""),
            source: source,
            audio: parseAudio(text, ptt),
            audioLanguages: StreamLanguages.parse(text),
            size: size,
            seeders: parseSeeders(text),
            cached: cached,
            container: parseContainer(units(stream.behaviorHints?.filename), lineHay, text),
            releaseGroup: releaseGroup,
            releaseGroupNormalized: normalized,
            remux: remuxRx.test(text),
            edition: parseEdition(text, ptt),
            year: ptt.year,
            yearRange: parseYearRange(text),
            season: season,
            episode: episode,
            episodeEnd: episodeEnd,
            seasonPack: parseSeasonPack(text, ptt, filenameLine),
            discIndex: parseDisc(text),
            repackIteration: parseRepackIteration(text, ptt),
            proper: ptt.proper,
            hardcoded: hardcodedRx.test(text) || ptt.hardcoded,
            animeHash: parseAnimeHash(text),
            scamScore: scamScore(source, resolution, size))
    }

    private static func units(_ s: String?) -> [UInt16] { s.map { Array($0.utf16) } ?? [] }

    private static let arabicRun = JSRegex(#"[\p{Script=Arabic}][\p{Script=Arabic}\p{M}\s\u200c\u200d'-]*"#, "u")
    private static let remuxRx = JSRegex(#"\bRemux\b"#, "i")
    private static let hardcodedRx = JSRegex(#"\b(HC|HARDCODED|HARDSUB)\b"#, "i")

    // MARK: Resolution, codec, HDR, source

    static func mapResolution(_ r: String?) -> Resolution {
        guard let r, !r.isEmpty else { return .sd }
        let lower = r.lowercased()
        if lower.contains("2160") || lower == "4k" || lower == "uhd" { return .k4 }
        if lower.contains("1080") { return .p1080 }
        if lower.contains("720") { return .p720 }
        if lower.contains("480") { return .p480 }
        return .sd
    }

    static func mapCodec(_ c: String) -> Codec {
        let lower = c.lowercased()
        if lower.contains("265") || lower == "hevc" { return .hevc }
        if lower.contains("264") || lower == "avc" { return .avc }
        if lower.contains("av1") { return .av1 }
        if lower.contains("vp9") { return .vp9 }
        if lower.contains("mpeg") { return .mpeg2 }
        return .other
    }

    private static let hdrFormats: [(JSRegex, HDRFormat)] = [
        (
            JSRegex(
                #"\bDV[+\-\s.]?HDR10\+?\b|\bDoVi[+\-\s.]?HDR10\+?\b|\bDolby[\.\s]?Vision[+\-\s.]?HDR10\+?\b"#, "i"),
            .dvHDR10
        ),
        (JSRegex(#"\bDV\b|\bDoVi\b|\bDolby[\.\s]?Vision\b"#, "i"), .dv),
        (JSRegex(#"\bHDR10\+\b"#, "i"), .hdr10Plus),
        (JSRegex(#"\bHLG\b"#, "i"), .hlg),
        (JSRegex(#"\bHDR10?\b|\bHDR\b"#, "i"), .hdr10),
    ]

    static func detectHdr(_ text: JSHaystack) -> HDRFormat? {
        for (rx, label) in hdrFormats where rx.test(text) { return label }
        return nil
    }

    private static let sourceRx: [(JSRegex, Source)] = [
        (JSRegex(#"\bHC[\s._\-]?(?:HDRip|HD[\s._\-]?Rip|CAM(?:Rip)?)\b"#, "i"), .cam),
        (JSRegex(#"\b(?:HD|Clean|New|HQ|TS)[\s._\-]?CAM(?:Rip)?\b|\bCAM(?:Rip)?\b"#, "i"), .cam),
        (JSRegex(#"\bHD[\s._\-]?TS\b|\bHDTS\b"#, "i"), .hdts),
        (
            JSRegex(
                #"\bTELESYNC\b|\bTS[\s._\-]?Rip\b|\bPDVDRip\b|\bTS\b(?=[\s._\-]\d{3,4}[pi]\b)|(?<=\b(?:19|20)\d{2}[\s._\-])TS\b"#,
                "i"),
            .ts
        ),
        (
            JSRegex(
                #"\bTELECINE\b|\bHD[\s._\-]?TC\b|\bTC\b(?=[\s._\-]\d{3,4}[pi]\b)|(?<=\b(?:19|20)\d{2}[\s._\-])TC\b"#, "i"),
            .tc
        ),
        (JSRegex(#"\bSCREENER\b|\bDVDSCR\b|\bDVDScreener\b|\bBDSCR\b|\bWEB[\s._\-]?SCR\b|\bSCR\b"#, "i"), .scr),
        (JSRegex(#"\bRemux\b"#, "i"), .remux),
        (JSRegex(#"\bBluRay\b|\bBDRip\b|\bBRRip\b"#, "i"), .bluRay),
        (JSRegex(#"\bWEB[\.\-]?DL\b"#, "i"), .webDL),
        (JSRegex(#"\bWEBRip\b|\bWEB-Rip\b"#, "i"), .webRip),
        (JSRegex(#"\bHDRip\b"#, "i"), .hdRip),
        (JSRegex(#"\bDVDRip\b"#, "i"), .dvdRip),
        (JSRegex(#"\bHDTV\b"#, "i"), .hdtv),
        (JSRegex(#"\bWEB\b"#, "i"), .webDL),
    ]

    static func detectSource(_ text: JSHaystack) -> Source {
        for (rx, label) in sourceRx where rx.test(text) { return label }
        return .other
    }

    // MARK: Audio

    private static let audioCodecRx: [(JSRegex, AudioCodec)] = [
        (JSRegex(#"\bTrueHD\b"#, "i"), .trueHD),
        (JSRegex(#"\bDTS-HD\.?MA\b|\bDTS\.?HD\.?MA\b"#, "i"), .dtsHDMA),
        (JSRegex(#"\bDTS\b"#, "i"), .dts),
        (JSRegex(#"\bDDP?5?\.?1\+?\b|\bE-?AC3\b|\bDD\+\b"#, "i"), .ddPlus),
        (JSRegex(#"\bAC3\b"#, "i"), .ac3),
        (JSRegex(#"\bAAC\b"#, "i"), .aac),
        (JSRegex(#"\bFLAC\b"#, "i"), .flac),
        (JSRegex(#"\bOpus\b"#, "i"), .opus),
        (JSRegex(#"\bAtmos\b"#, "i"), .atmos),
    ]
    private static let channelsRx = JSRegex(#"\b(7\.1|5\.1|6\.1|2\.1|2\.0)\b"#)
    private static let bitDepthRx = JSRegex(#"\b(8|10|12)\s*bit\b"#, "i")

    static func parseAudio(_ text: JSHaystack, _ ptt: PTTResult) -> AudioInfo {
        var codec = AudioCodec.other
        for (rx, label) in audioCodecRx where rx.test(text) {
            codec = label
            break
        }
        let channels: Int
        if let m = channelsRx.firstMatch(text) {
            channels = mapChannels(text.string(m.range(1)!))
        } else {
            channels = normalizeChannels(ptt.channels)
        }
        let bitDepth: Int?
        if let m = bitDepthRx.firstMatch(text) {
            bitDepth = Int(JS.parseInt(text.units[m.range(1)!]) ?? 0)
        } else {
            bitDepth = ptt.bitdepth.flatMap { (1...64).contains($0) ? $0 : nil }
        }
        return AudioInfo(codec: codec, channels: channels, bitDepth: bitDepth)
    }

    private static func normalizeChannels(_ raw: PTTResult.Channels?) -> Int {
        var text = ""
        switch raw {
        case .text(let t)?: text = JS.trim(t)
        case .number(let n)?: text = JS.string(n)
        case nil: break
        }
        if text.isEmpty { return 2 }
        let h = JSHaystack(text)
        if let m = channelsRx.firstMatch(h) { return mapChannels(h.string(m.range(1)!)) }
        guard let count = JS.parseInt(text), count == count.rounded(), count > 0, count <= 32 else { return 2 }
        return Int(count)
    }

    private static func mapChannels(_ label: String) -> Int {
        switch label {
        case "7.1": 8
        case "6.1": 7
        case "5.1": 6
        case "2.1": 3
        default: 2
        }
    }

    // MARK: Size, seeders, container

    private static let containerRx = JSRegex(#"\.(mkv|mp4|m4v|avi|webm|mov|ts|wmv)\b"#, "i")
    // Thousands separators ("1,024 MB", "1.234,56 GB") and comma decimals ("2,91Gb") must not be read as
    // the digits after the separator. A dot with no comma decimal stays a decimal point.
    private static let sizeSource =
        #"((?<!\d)\d{1,3}(?:\.\d{3})+,\d{1,2}|(?<!\d)\d{1,3}(?:,\d{3})+(?:\.\d+)?|\d+(?:\.\d+|,\d{1,2})?)\s*(GB|MB|TB|GiB|MiB|TiB)\b"#
    private static let sizeRx = JSRegex(sizeSource, "i")
    private static let markedSizeRx = JSRegex("\u{1F4BE}\\s*" + sizeSource, "iu")
    private static let seedersRx = JSRegex(#"(?:\#u{1F465}|\#u{1F464}|S:|seeds?:?|\bS\s*=\s*)\s*(\d+)"#, "i")

    static func parseContainer(_ hint: [UInt16], _ line: JSHaystack, _ text: JSHaystack) -> Container? {
        if !hint.isEmpty, let m = containerRx.firstMatch(JSHaystack(units: hint)) {
            return Container(rawValue: String(decoding: hint[m.range(1)!], as: UTF16.self).lowercased())
        }
        for h in [line, text] where h.count > 0 {
            if let m = containerRx.firstMatch(h) {
                return Container(rawValue: h.string(m.range(1)!).lowercased())
            }
        }
        return nil
    }

    private static func sizeNumber(_ raw: String) -> Double {
        let comma = raw.firstIndex(of: ",").map { raw.distance(from: raw.startIndex, to: $0) } ?? -1
        let dot = raw.firstIndex(of: ".").map { raw.distance(from: raw.startIndex, to: $0) } ?? -1
        if comma > dot, raw.contains(".") {
            return Double(raw.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".", options: [], range: nil)) ?? .nan
        }
        if commaThousands.test(raw) { return Double(raw.replacingOccurrences(of: ",", with: "")) ?? .nan }
        return Double(raw.replacingOccurrences(of: ",", with: ".")) ?? .nan
    }
    private static let commaThousands = JSRegex(#",\d{3}"#)

    static func parseSize(_ text: JSHaystack, _ hint: Double?) -> Double? {
        if let hint, hint > 0 { return hint }
        guard let m = markedSizeRx.firstMatch(text) ?? sizeRx.firstMatch(text) else { return nil }
        let n = sizeNumber(text.string(m.range(1)!))
        let unit = text.string(m.range(2)!).lowercased()
        if unit.hasPrefix("t") { return JS.round(n * 1_099_511_627_776) }
        if unit.hasPrefix("g") { return JS.round(n * 1_073_741_824) }
        if unit.hasPrefix("m") { return JS.round(n * 1_048_576) }
        return nil
    }

    static func parseSeeders(_ text: JSHaystack) -> Double? {
        guard let m = seedersRx.firstMatch(text) else { return nil }
        return Double(text.string(m.range(1)!))
    }

    // MARK: Episode title, edition, packs

    private static let qualityStop = JSRegex(
        #"\.(?:480p|576p|720p|1080p|1440p|2160p|4k|uhd|hdr|hdr10|dv|dovi|bluray|bdrip|brrip|web[\.\-]?dl|webrip|hdrip|hdtv|remux|cam|ts|hdts|tc|scr|x264|x265|hevc|avc|h\.?264|h\.?265|av1|aac|ac3|ddp?|eac3|dts|truehd|atmos|flac|opus|10bit|8bit|repack|proper|extended|directors?|imax|hybrid|hdr10\+|repack\d?|multi|dual|dubbed|sub|subbed|complete|amzn|nf|hulu|max|atvp|dsnp)"#,
        "i")
    private static let leadingSeparators = JSRegex(#"^[\.\-_\s]+"#)
    private static let separators = JSRegex(#"[\.\-_]+"#)
    private static let spaces = JSRegex(#"\s+"#)
    private static let boringEpisodeTitle = JSRegex(#"^(?:e\d+|episode|hdtv|webrip)$"#, "i")

    static func episodeTitle(_ filename: [UInt16], _ season: Int?, _ episode: Int?) -> String? {
        guard let season, let episode else { return nil }
        let code = Array("S\(pad2(season))E\(pad2(episode))".utf16)
        let upper = JS.uppercased(filename)
        guard let idx = indexOf(upper, code) else { return nil }
        // The index comes from the uppercased text and is applied to the original, as the source does.
        var after = Array(filename.dropFirst(min(idx + code.count, filename.count)))
        after = removeMatch(leadingSeparators, after)
        let h = JSHaystack(units: after)
        if let stop = qualityStop.firstMatch(h)?.start, stop > 0 { after = Array(after[0..<stop]) }
        var cleaned = replaceAll(separators, after, with: [0x20])
        cleaned = replaceAll(spaces, cleaned, with: [0x20])
        cleaned = JS.trim(cleaned)
        if cleaned.count < 2 || cleaned.count > 80 { return nil }
        if boringEpisodeTitle.test(JSHaystack(units: cleaned)) { return nil }
        return String(decoding: cleaned, as: UTF16.self)
    }

    private static func pad2(_ n: Int) -> String { n < 10 ? "0\(n)" : "\(n)" }

    static func indexOf(_ hay: [UInt16], _ needle: [UInt16]) -> Int? {
        if needle.isEmpty { return 0 }
        if hay.count < needle.count { return nil }
        for i in 0...(hay.count - needle.count) where hay[i] == needle[0] {
            if Array(hay[i..<(i + needle.count)]) == needle { return i }
        }
        return nil
    }

    /// `text.replace(rx, "")` for the first match.
    static func removeMatch(_ rx: JSRegex, _ u: [UInt16]) -> [UInt16] {
        guard let m = rx.firstMatch(JSHaystack(units: u)) else { return u }
        var out = u
        out.removeSubrange(m.start..<m.end)
        return out
    }

    /// `text.replace(globalRx, replacement)`.
    static func replaceAll(_ rx: JSRegex, _ u: [UInt16], with r: [UInt16]) -> [UInt16] {
        let h = JSHaystack(units: u)
        var out: [UInt16] = []
        var last = 0
        for m in rx.allMatches(h) {
            out += u[last..<m.start]
            out += r
            last = m.end
        }
        out += u[last...]
        return out
    }

    private static let editionRx = JSRegex(
        #"\b(IMAX|EXTENDED|DIRECTORS?[.\s]?CUT|THEATRICAL|UNRATED|UNCUT|REMASTERED|RESTORATION|CRITERION|OPEN[.\s]?MATTE|HYBRID)\b"#,
        "i")
    private static let dotsAndSpaces = JSRegex(#"[\.\s]+"#)

    static func parseEdition(_ text: JSHaystack, _ ptt: PTTResult) -> String? {
        if ptt.extended { return "EXTENDED" }
        if ptt.unrated { return "UNRATED" }
        if ptt.theatrical { return "THEATRICAL" }
        if ptt.uncut { return "UNCUT" }
        if ptt.remastered { return "REMASTERED" }
        if ptt.criterion { return "CRITERION" }
        if ptt.openmatte { return "OPEN MATTE" }
        guard let m = editionRx.firstMatch(text) else { return nil }
        let up = JS.uppercased(text.slice(m.range(1)!))
        return String(decoding: replaceAll(dotsAndSpaces, up, with: [0x20]), as: UTF16.self)
    }

    private static let yearRangeRx = JSRegex(#"\b(19\d\d|20\d\d)[\-\.](19\d\d|20\d\d)\b"#)

    static func parseYearRange(_ text: JSHaystack) -> [Int]? {
        guard let m = yearRangeRx.firstMatch(text) else { return nil }
        let a = Int(text.string(m.range(1)!))!, b = Int(text.string(m.range(2)!))!
        return b - a > 0 && b - a < 30 ? [a, b] : nil
    }

    private static let batchRx = JSRegex(#"\b(?:batch|season[\s\._]?pack)\b"#, "i")
    private static let episodeRangeRx = JSRegex(#"\b(\d{1,4})\s*[-~]\s*(\d{1,4})\b"#)
    private static let packWord = JSRegex(#"\b(complete|season[\s\.]?pack|s\d{1,2}\b(?!e))\b"#, "i")

    private static func hasBatchMarker(_ text: JSHaystack) -> Bool {
        if batchRx.test(text) { return true }
        guard let m = episodeRangeRx.firstMatch(text) else { return false }
        let lo = Double(text.string(m.range(1)!))!, hi = Double(text.string(m.range(2)!))!
        return hi - lo >= 2 && hi <= 999
    }

    static func parseSeasonPack(_ text: JSHaystack, _ ptt: PTTResult, _ releaseName: [UInt16]) -> Bool {
        if ptt.episode != nil { return false }
        if ptt.season != nil { return packWord.test(text) }
        return hasBatchMarker(releaseName.isEmpty ? text : JSHaystack(units: releaseName))
    }

    private static let discRx = JSRegex(#"\bDISC\s*(\d+)\b"#, "i")
    private static let repackRx = JSRegex(#"\bREPACK(\d+)?\b"#, "i")
    private static let animeHashRx = JSRegex(#"\[([0-9A-F]{8})\]"#, "i")

    static func parseDisc(_ text: JSHaystack) -> Double? {
        guard let m = discRx.firstMatch(text) else { return nil }
        return Double(text.string(m.range(1)!))
    }

    static func parseRepackIteration(_ text: JSHaystack, _ ptt: PTTResult) -> Double {
        guard let m = repackRx.firstMatch(text) else { return ptt.repack ? 1 : 0 }
        if let g = m.range(1) { return Double(text.string(g)) ?? 1 }
        return 1
    }

    static func parseAnimeHash(_ text: JSHaystack) -> String? {
        guard let m = animeHashRx.firstMatch(text) else { return nil }
        return text.string(m.range(1)!).uppercased()
    }

    static func scamScore(_ source: Source, _ resolution: Resolution, _ size: Double?) -> Int {
        var s = 0
        let gib = 1_073_741_824.0, mib = 1_048_576.0
        if let size {
            if resolution == .k4, size < 5 * gib { s += 3 }
            if resolution == .p1080, size < 700 * mib { s += 3 }
            if resolution == .p720, size < 250 * mib { s += 3 }
            if resolution == .sd, size < 250 * mib { s += 3 }
        }
        if resolution == .sd, source == .other { s += 2 }
        return s
    }

    // MARK: Trusted groups

    private static let trustedGroups: Set<String> = [
        "FRDS", "FRAMESTOR", "FORM", "EVO", "RARBG", "ETHEL", "FLUX", "QXR", "MEGUSTA", "ION10", "PSA", "AMIABLE",
        "GALAXYRG", "WEBDV", "RZEROX", "SIC", "TGX", "NTB", "NTG", "TEPES", "GECKOS", "SUCCESSFULCRAB", "SUBSPLEASE",
        "ERAI", "ERAIRAWS", "JUDAS", "ASW", "EMBER", "ANE", "CLEO", "BEATRICERAWS", "AKIHITO", "VODES", "NANDESUKA",
        "SMOL", "TENRAISENSEI", "GST", "ANIMEKAIZOKU", "REINFORCE", "RAWS", "OZR", "PURGATORY", "SHK", "KOTUWA",
        "KIRION", "COMMIE", "DAMEDESUYO", "MTBB", "GJM", "SOFCJ",
    ]

    public static func isTrustedGroup(_ normalized: String?) -> Bool {
        guard let normalized else { return false }
        return trustedGroups.contains(normalized)
    }
}
