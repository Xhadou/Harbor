import Foundation

/// Reads fansub-style file names, `[Group] Title - 05 [1080p][ABCD1234].mkv`, which the general parser does not.
public enum AnimeFilenames {
    struct Fields {
        var animeTitle: String?
        var episodeNumber: Int?
        var episodeTitle: String?
        var season: Int?
        var year: Int?
        var releaseGroup: String?
        var resolution: Resolution?
        var fileChecksum: String?
        var isBatch = false
    }

    private static let extensionAtEnd = JSRegex(#"\.(mkv|mp4|m4v|avi|webm|mov|ts|wmv)$"#, "i")
    private static let videoName = JSRegex(#"\.(mkv|mp4|m4v|avi|webm|mov|ts|wmv)\b"#, "i")
    private static let groupHead = JSRegex(#"^\[([^\]]+)\]\s*"#)
    private static let resolutionRx = JSRegex(#"\b(2160p|1080p|720p|480p|4k|uhd)\b"#, "i")
    private static let hashRx = JSRegex(#"\[([0-9A-Fa-f]{8})\]"#)
    private static let seasonEp = JSRegex(#"\b[Ss](\d{1,2})[\s._-]?[Ee](\d{1,4})\b"#)
    private static let seasonOnly = JSRegex(#"\b(?:Season|S)[\s._-]?(\d{1,2})\b"#, "i")
    private static let yearRx = JSRegex(#"(?:^|[^\d])((?:19|20)\d{2})(?:[^\d]|$)"#)
    private static let groupDash = JSRegex(#"-([A-Za-z0-9_]+)(?:\.[a-z0-9]{2,4})?$"#, "i")
    private static let animeEp = JSRegex(
        #"(?:^|[\s._-])(?:Ep?(?:isode)?[\s._-]?)?(\d{1,4})(?:v\d)?(?=\s*(?:\[|\(|$|[\s._-]))"#, "i")
    private static let batch = JSRegex(#"\b(?:BATCH|COMPLETE|SEASON\s*PACK)\b"#, "i")
    private static let range = JSRegex(#"\b(\d{1,4})\s*[-~]\s*(\d{1,4})\b"#)
    private static let brackets = JSRegex(#"\[[^\]]*\]"#)
    private static let parens = JSRegex(#"\([^)]*\)"#)
    private static let spaces = JSRegex(#"\s+"#)
    private static let bracketEpisode = JSRegex(#"\[(\d{1,3})(?:v\d)?\]"#, "i")
    private static let dashEpisode = JSRegex(#"\s-\s(\d{1,4})(?:v\d)?(?:\s|$)"#)
    private static let digitsOnly = JSRegex(#"^\d+$"#)
    private static let dotsAndUnderscores = JSRegex(#"[._]+"#)
    private static let partBreak = JSRegex(#"\s+\["#)
    private static let notAlnumUpper = JSRegex(#"[^A-Z0-9]"#)
    private static let lineBreak = JSRegex(#"\r?\n"#)

    private static func units(_ s: String) -> [UInt16] { Array(s.utf16) }
    private static func text(_ u: [UInt16]) -> String { String(decoding: u, as: UTF16.self) }

    private static func collapsed(_ u: [UInt16]) -> [UInt16] {
        let s = StreamParser.replaceAll(spaces, u, with: [0x20])
        return JS.trim(s)
    }

    private static func mapResolution(_ v: String) -> Resolution {
        let x = JS.lowercased(v)
        if JS.startsWith(x, "2160") || x == "4k" || x == "uhd" { return .k4 }
        if JS.startsWith(x, "1080") { return .p1080 }
        if JS.startsWith(x, "720") { return .p720 }
        if JS.startsWith(x, "480") { return .p480 }
        return .sd
    }

    static func parse(_ raw: String) -> Fields {
        var out = Fields()
        var working = units(raw)

        if let m = extensionAtEnd.firstMatch(JSHaystack(units: working)) { working.removeLast(m.end - m.start) }

        if let m = groupHead.firstMatch(JSHaystack(units: working)) {
            out.releaseGroup = text(JS.trim(Array(working[m.range(1)!])))
            working.removeFirst(m.end - m.start)
        }

        if let m = hashRx.firstMatch(JSHaystack(units: working)) {
            out.fileChecksum = JS.uppercased(text(Array(working[m.range(1)!])))
            working.replaceSubrange(m.start..<m.end, with: [0x20])
        }

        let h = JSHaystack(units: working)
        if let m = resolutionRx.firstMatch(h) { out.resolution = mapResolution(h.string(m.range(1)!)) }

        if let m = yearRx.firstMatch(h), let y = JS.parseInt(h.units[m.range(1)!]), y >= 1900, y <= 2100 { out.year = Int(y) }

        if let m = seasonEp.firstMatch(h) {
            out.season = Int(JS.parseInt(h.units[m.range(1)!])!)
            out.episodeNumber = Int(JS.parseInt(h.units[m.range(2)!])!)
        } else if let m = seasonOnly.firstMatch(h) {
            out.season = Int(JS.parseInt(h.units[m.range(1)!])!)
        }

        var stripped = StreamParser.replaceAll(brackets, working, with: [0x20])
        stripped = StreamParser.replaceAll(parens, stripped, with: [0x20])
        stripped = collapsed(stripped)
        let sh = JSHaystack(units: stripped)

        if out.episodeNumber == nil, let m = bracketEpisode.firstMatch(h) { out.episodeNumber = Int(JS.parseInt(h.units[m.range(1)!])!) }

        if out.episodeNumber == nil {
            if let m = dashEpisode.firstMatch(sh) {
                out.episodeNumber = Int(JS.parseInt(sh.units[m.range(1)!])!)
            } else if let m = animeEp.firstMatch(sh) {
                out.episodeNumber = Int(JS.parseInt(sh.units[m.range(1)!])!)
            }
        }

        if out.releaseGroup == nil, let m = groupDash.firstMatch(h), !digitsOnly.test(h.string(m.range(1)!)) {
            out.releaseGroup = h.string(m.range(1)!)
        }

        if batch.test(h) {
            out.isBatch = true
        } else if let m = range.firstMatch(sh), let lo = JS.parseInt(sh.units[m.range(1)!]), let hi = JS.parseInt(sh.units[m.range(2)!]) {
            if hi - lo >= 2, hi <= 999 { out.isBatch = true }
        }

        out.animeTitle = extractTitle(stripped, out)
        out.episodeTitle = extractEpisodeTitle(stripped, out)
        return out
    }

    private static func firstIndex(of rx: JSRegex, in u: [UInt16]) -> Int? { rx.firstMatch(JSHaystack(units: u))?.start }

    private static func replaceFirst(_ rx: JSRegex, _ u: [UInt16], _ r: [UInt16]) -> [UInt16] {
        guard let m = rx.firstMatch(JSHaystack(units: u)) else { return u }
        return Array(u[..<m.start]) + r + Array(u[m.end...])
    }

    private static func extractTitle(_ stripped: [UInt16], _ f: Fields) -> String? {
        var s = stripped
        if let n = f.episodeNumber {
            let rx = JSRegex("\\s-\\s\(n)(?:v\\d)?(?:\\s|$)")
            if let idx = firstIndex(of: rx, in: s), idx > 0 { s = Array(s[..<idx]) }
        }
        s = replaceFirst(seasonEp, s, [0x20])
        s = replaceFirst(seasonOnly, s, [0x20])
        s = replaceFirst(resolutionRx, s, [0x20])
        s = StreamParser.removeMatch(extensionAtEnd, s)
        s = collapsed(StreamParser.replaceAll(spaces, StreamParser.replaceAll(dotsAndUnderscores, s, with: [0x20]), with: [0x20]))
        if s.isEmpty || s.count < 2 { return nil }
        return text(s)
    }

    private static func extractEpisodeTitle(_ stripped: [UInt16], _ f: Fields) -> String? {
        guard let n = f.episodeNumber else { return nil }
        let ep = "\(n)"
        guard let idx = firstIndex(of: JSRegex("\\s-\\s\(ep)(?:v\\d)?(\\s+-\\s+)"), in: stripped) else { return nil }
        let tail = Array(stripped[idx...])
        let th = JSHaystack(units: tail)
        guard let m = JSRegex("\\s-\\s\(ep)(?:v\\d)?\\s+-\\s+(.+)").firstMatch(th) else { return nil }
        var title = Array(tail[m.range(1)!])
        if let b = partBreak.firstMatch(JSHaystack(units: title)) { title = Array(title[..<b.start]) }
        title = JS.trim(title)
        return title.count < 2 ? nil : text(title)
    }

    private static func filenameLine(_ s: ParsedStream) -> String? {
        for block in [s.title, s.description, s.name] {
            guard let block, !block.isEmpty else { continue }
            let u = units(block)
            let h = JSHaystack(units: u)
            var last = 0
            var lines: [[UInt16]] = []
            for m in lineBreak.allMatches(h) {
                lines.append(Array(u[last..<m.start]))
                last = m.end
            }
            lines.append(Array(u[last...]))
            for line in lines {
                let trimmed = JS.trim(line)
                if videoName.test(JSHaystack(units: trimmed)) { return text(trimmed) }
            }
        }
        return nil
    }

    /// Fills in what the fansub naming says over what the general parser read.
    public static func enhance(_ streams: inout [ParsedStream]) {
        for i in streams.indices {
            let s = streams[i]
            let filename = s.stream.behaviorHints?.filename ?? filenameLine(s) ?? s.title ?? s.name ?? ""
            if filename.isEmpty { continue }
            let r = parse(filename)
            if let t = r.animeTitle, !t.isEmpty { streams[i].parsedTitle = t }
            if let e = r.episodeNumber { streams[i].episode = e }
            if let t = r.episodeTitle, !t.isEmpty { streams[i].episodeTitle = t }
            if let n = r.season { streams[i].season = n }
            if let y = r.year { streams[i].year = y }
            if let g = r.releaseGroup, !g.isEmpty {
                streams[i].releaseGroup = g
                let up = Array(JS.uppercased(g).utf16)
                streams[i].releaseGroupNormalized = text(StreamParser.replaceAll(notAlnumUpper, up, with: []))
            }
            if let res = r.resolution { streams[i].resolution = res }
            if let c = r.fileChecksum, !c.isEmpty { streams[i].animeHash = c }
            if r.isBatch { streams[i].seasonPack = true }
        }
    }
}
