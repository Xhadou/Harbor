import Foundation

/// Picks the line of an addon's text that is the release's file name.
enum StreamFilename {
    // Written out as code points, one for each emoji in the original class, so none is lost on the way.
    private static let noise =
        #"\s\#u{1F464}\#u{1F465}\#u{1F4BE}\#u{1F4E6}\#u{26A1}\#u{1F310}\#u{1F4FA}\#u{1F3AC}\#u{1F50A}\#u{1F4C5}\#u{2699}\#u{FE0F}\#u{1F517}\#u{1F4C2}\#u{1F9D1}\#u{200D}\#u{1F4BB}\#u{1F1EC}\#u{1F1E7}\#u{1F1FA}\#u{1F1F8}\#u{1F30D}\#u{1F575}\#u{FE0F}\#u{200D}\#u{2642}\#u{FE0F}\#u{1F511}"#
    private static let noiseClass = JSRegex("[" + noise + "]", "u")
    private static let emojiStart = JSRegex(
        "^[" + String(noise.dropFirst(2)) + "]", "u")

    private static let providerName = JSRegex(
        #"^(?:torrentio|comet|mediafusion|aiostreams|knightcrawler|jackettio|torbox)\b"#, "i")
    private static let bareQuality = JSRegex(#"^(?:4k|1080p|720p|480p|sd|hd|hdr|dv|uhd)$"#, "i")
    private static let labelLine = JSRegex(#"^(?:size|seeders?|peers?|languages?)\s*[:=]"#, "i")
    private static let libraryLine = JSRegex(#"^\[(?:RD|TB|AD|PM|DL)\+\]\s+\S+\s+library"#, "i")
    private static let year = JSRegex(#"\b(?:19|20)\d{2}\b"#)
    private static let resolutionP = JSRegex(#"\b\d{3,4}p\b"#, "i")
    private static let resolutionName = JSRegex(#"\b(?:4k|uhd|2160p)\b"#, "i")
    private static let episode = JSRegex(#"\bS\d{1,2}E\d{1,3}\b"#, "i")
    private static let sourceName = JSRegex(
        #"\b(?:Blu[\.\-]?Ray|WEB[\.\-]?DL|WEBRip|HDRip|BDRip|HDTV|REMUX|Remux|HDCAM|TELESYNC|TELECINE|CAM|HDTS|DVDRip)\b"#, "i")
    private static let codecName = JSRegex(#"\b(?:x264|x265|HEVC|AVC|h264|h265|AV1|MPEG2|MPEG-2)\b"#, "i")
    private static let containerExt = JSRegex(#"\.(?:mkv|mp4|m4v|avi|ts)\b"#, "i")

    /// The line most like a release name among the title, file name, description and name of a stream.
    static func line(of stream: AddonStream) -> [UInt16] {
        var lines: [[UInt16]] = []
        for raw in [stream.title, stream.hintedFilename, stream.description, stream.name] {
            guard let raw, !raw.isEmpty else { continue }
            for piece in splitLines(Array(raw.utf16)) {
                let trimmed = JS.trim(stripNoise(piece))
                if !trimmed.isEmpty { lines.append(trimmed) }
            }
        }
        var best: [UInt16] = []
        var bestScore = -Double.infinity
        for line in lines {
            let s = score(line)
            if s > bestScore {
                bestScore = s
                best = line
            }
        }
        return best
    }

    /// `text.split(/\r?\n/)`.
    static func splitLines(_ u: [UInt16]) -> [[UInt16]] {
        var out: [[UInt16]] = []
        var start = 0
        for i in 0..<u.count where u[i] == 0x0A {
            let end = i > start && u[i - 1] == 0x0D ? i - 1 : i
            out.append(Array(u[start..<end]))
            start = i + 1
        }
        out.append(Array(u[start...]))
        return out
    }

    /// `line.replace(NOISE, "")`: the decoration the addons put around a line, at its start and end.
    private static func stripNoise(_ u: [UInt16]) -> [UInt16] {
        var start = 0
        while start < u.count {
            var c = UInt32(u[start]), width = 1
            if u[start] & 0xFC00 == 0xD800, start + 1 < u.count, u[start + 1] & 0xFC00 == 0xDC00 {
                c = 0x10000 + ((c - 0xD800) << 10) + UInt32(u[start + 1] - 0xDC00)
                width = 2
            }
            if !noiseClass.classContains(c) { break }
            start += width
        }
        var end = u.count
        while end > start {
            var c = UInt32(u[end - 1]), width = 1
            if end - 2 >= start, u[end - 1] & 0xFC00 == 0xDC00, u[end - 2] & 0xFC00 == 0xD800 {
                c = 0x10000 + ((UInt32(u[end - 2]) - 0xD800) << 10) + UInt32(u[end - 1] - 0xDC00)
                width = 2
            }
            if !noiseClass.classContains(c) { break }
            end -= width
        }
        return start == 0 && end == u.count ? u : Array(u[start..<end])
    }

    private static func score(_ line: [UInt16]) -> Double {
        if line.count < 8 { return -100 }
        let h = JSHaystack(units: line)
        if providerName.test(h) { return -100 }
        if bareQuality.test(h) { return -100 }
        if emojiStart.test(h) { return -100 }
        if labelLine.test(h) { return -50 }
        if libraryLine.test(h) { return -50 }

        let hasYear = year.test(h)
        let hasResolution = resolutionP.test(h) || resolutionName.test(h)
        let hasEpisode = episode.test(h)
        let hasSource = sourceName.test(h)
        let hasCodec = codecName.test(h)
        let hasContainer = containerExt.test(h)
        let hasDots = line.reduce(0) { $0 + ($1 == 0x2E ? 1 : 0) } >= 3
        let markers = [hasYear, hasResolution, hasEpisode, hasSource, hasCodec, hasContainer, hasDots].filter { $0 }.count
        if markers == 0 { return -20 }

        var s = 0.0
        if line.count >= 20 { s += 2 }
        if hasDots { s += 3 }
        if hasYear { s += 2 }
        if hasResolution { s += 2 }
        if hasEpisode { s += 3 }
        if hasSource { s += 3 }
        if hasCodec { s += 1 }
        if hasContainer { s += 2 }
        return s
    }
}
