import Foundation

/// What a stream's name and description say about it, pulled out for the sources list: its
/// resolution, picture and sound, codec, size, seeders, and whether a debrid service already
/// holds it ("[RD+]", "[TB+]": the plus means cached, so it starts at once).
///
/// Read once per stream, hundreds at a time, so the patterns of the TV's regexes are scanned for
/// by hand over the UTF-8 bytes. Their classes (`\d`, `\s`, `\b`, case) are the ASCII ones.
public struct StreamTags: Hashable, Sendable {
    public var resolution: String
    public var badges: [String]
    public var size: String?
    public var seeders: Int?
    public var instant: Bool

    public init(resolution: String, badges: [String], size: String?, seeders: Int?, instant: Bool) {
        self.resolution = resolution; self.badges = badges; self.size = size; self.seeders = seeders; self.instant = instant
    }
}

private typealias Bytes = [UInt8]

private func isDigit(_ b: UInt8) -> Bool { b >= 0x30 && b <= 0x39 }
private func isLower(_ b: UInt8) -> Bool { b >= 0x61 && b <= 0x7A }
private func isWordChar(_ b: UInt8) -> Bool { isDigit(b) || isLower(b) || (b >= 0x41 && b <= 0x5A) || b == 0x5F }
private func isSpace(_ b: UInt8) -> Bool { b == 0x20 || (b >= 0x09 && b <= 0x0D) }
private func lower(_ b: UInt8) -> UInt8 { b >= 0x41 && b <= 0x5A ? b + 0x20 : b }

/// `word` (lower case) at `at`, whatever the case of what is there.
private func matches(_ h: Bytes, _ at: Int, _ word: StaticString) -> Bool {
    let n = word.utf8CodeUnitCount
    guard at >= 0, at + n <= h.count else { return false }
    return word.withUTF8Buffer { w in
        for i in 0..<n where lower(h[at + i]) != w[i] { return false }
        return true
    }
}

/// `needle` (lower case ASCII, or any bytes when `exact`) anywhere.
private func contains(_ h: Bytes, _ needle: StaticString) -> Bool {
    let n = needle.utf8CodeUnitCount
    guard n <= h.count else { return false }
    return needle.withUTF8Buffer { w in
        var i = 0
        while i + n <= h.count {
            var all = true
            for j in 0..<n where h[i + j] != w[j] { all = false; break }
            if all { return true }
            i += 1
        }
        return false
    }
}

/// `(?<![a-z0-9])w(?![a-z0-9])`
private func word(_ h: Bytes, _ w: StaticString) -> Bool {
    let n = w.utf8CodeUnitCount
    guard n <= h.count else { return false }
    for i in 0...(h.count - n) where matches(h, i, w) && !(i > 0 && (isLower(h[i - 1]) || isDigit(h[i - 1]))) {
        let end = i + n
        if end == h.count || !(isLower(h[end]) || isDigit(h[end])) { return true }
    }
    return false
}

/// `(\d+(?:[.,]\d+)?)\s?(GB|MB|GiB|MiB)\b` at `p`: the number's end, the unit's start and its end.
private func sizeMatch(_ h: Bytes, _ p: Int) -> (numEnd: Int, unit: Range<Int>)? {
    var i = p
    while i < h.count, isDigit(h[i]) { i += 1 }
    if i == p { return nil }
    if i + 1 < h.count, h[i] == 0x2E || h[i] == 0x2C, isDigit(h[i + 1]) {
        i += 1
        while i < h.count, isDigit(h[i]) { i += 1 }
    }
    let numEnd = i
    if i < h.count, isSpace(h[i]) { i += 1 }
    let unitStart = i
    for unit: StaticString in ["gb", "mb", "gib", "mib"] where matches(h, i, unit) {
        let end = i + unit.utf8CodeUnitCount
        if end == h.count || !isWordChar(h[end]) { return (numEnd, unitStart..<end) }
        return nil
    }
    return nil
}

/// The last size in the text, as "1.3 GB".
private func lastSize(_ h: Bytes) -> String? {
    var found: String?
    var p = 0
    while p < h.count {
        if isDigit(h[p]), let m = sizeMatch(h, p) {
            let number = String(decoding: h[p..<m.numEnd], as: UTF8.self).replacingOccurrences(of: ",", with: ".")
            let unit = String(decoding: h[m.unit], as: UTF8.self).uppercased().replacingOccurrences(of: "I", with: "i")
            found = "\(number) \(unit)"
            p = m.unit.upperBound
        } else {
            p += 1
        }
    }
    return found
}

/// `(?:👤|seeders?:?|💺)\s*(\d+)`, the first, as an Int where it fits 32 bits.
private func firstSeeders(_ h: Bytes) -> Int? {
    var p = 0
    while p < h.count {
        var i = -1
        if h[p] == 0xF0, p + 4 <= h.count, h[p + 1] == 0x9F,
           (h[p + 2] == 0x91 && h[p + 3] == 0xA4) || (h[p + 2] == 0x92 && h[p + 3] == 0xBA) {
            i = p + 4
        } else if matches(h, p, "seeder") {
            i = p + 6
            if i < h.count, lower(h[i]) == 0x73 { i += 1 }
            if i < h.count, h[i] == 0x3A { i += 1 }
        }
        if i >= 0 {
            while i < h.count, isSpace(h[i]) { i += 1 }
            let start = i
            while i < h.count, isDigit(h[i]) { i += 1 }
            if i > start { return String(decoding: h[start..<i], as: UTF8.self).toInt }
        }
        p += 1
    }
    return nil
}

/// `\[(?:RD|TB|AD|PM|DL|ED|OC|PK)\+]|⚡` at `p`: how long the match is.
private func cachedLength(_ h: Bytes, _ p: Int) -> Int? {
    if h[p] == 0xE2, p + 3 <= h.count, h[p + 1] == 0x9A, h[p + 2] == 0xA1 { return 3 }
    guard h[p] == 0x5B, p + 5 <= h.count, h[p + 3] == 0x2B, h[p + 4] == 0x5D else { return nil }
    let code = (lower(h[p + 1]), lower(h[p + 2]))
    for c in ["rd", "tb", "ad", "pm", "dl", "ed", "oc", "pk"] where code == (c.utf8.first!, c.utf8.last!) { return 5 }
    return nil
}

private func isCached(_ h: Bytes) -> Bool {
    for p in 0..<h.count where cachedLength(h, p) != nil { return true }
    return false
}

public func streamTags(name: String, detail: String) -> StreamTags {
    let all = "\(name) \(detail)"
    let t = Bytes(all.lowercased().utf8)
    func has(_ k: StaticString...) -> Bool { k.contains { contains(t, $0) } }
    let resolution: String
    if has("2160", "4k", "uhd") { resolution = "4K" }
    else if has("1440") { resolution = "1440p" }
    else if has("1080") { resolution = "1080p" }
    else if has("720") { resolution = "720p" }
    else if has("480") || word(t, "sd") { resolution = "SD" }
    else { resolution = "—" }
    var badges: [String] = []
    if has("dolby vision", "dovi") || word(t, "dv") { badges.append("Dolby Vision") }
    else if has("hdr10+") { badges.append("HDR10+") }
    else if has("hdr") { badges.append("HDR") }
    if has("atmos") { badges.append("Atmos") }
    else if has("truehd") { badges.append("TrueHD") }
    else if has("dts-hd", "dts:x") { badges.append("DTS-HD") }
    else if has("ddp", "eac3", "e-ac3", "dd+") { badges.append("DD+") }
    if has("av1") { badges.append("AV1") }
    else if has("x265", "hevc", "h265", "h.265") { badges.append("HEVC") }
    if has("remux") { badges.append("Remux") }
    let original = Bytes(all.utf8)
    return StreamTags(resolution: resolution, badges: badges, size: lastSize(original), seeders: firstSeeders(original), instant: isCached(original))
}

private let resolutionWords: [StaticString] = ["2160p", "1080p", "720p", "480p", "4k", "uhd", "hdr", "sd"]

/// The addon's own label without its cache mark and resolution: "[TB+] Torrentio 1080p" → "Torrentio".
public func streamSource(_ name: String) -> String {
    let h = Bytes(name.utf8)
    var kept = Bytes()
    kept.reserveCapacity(h.count)
    var p = 0
    while p < h.count {
        if let n = cachedLength(h, p) { p += n; continue }
        p += 1
        kept.append(h[p - 1])
    }
    // The cache marks are gone first, so a word they bordered now borders what was beyond them.
    var plain = Bytes()
    plain.reserveCapacity(kept.count)
    p = 0
    while p < kept.count {
        if p == 0 || !isWordChar(kept[p - 1]), isWordChar(kept[p]) {
            var cut = 0
            for w in resolutionWords where matches(kept, p, w) {
                let end = p + w.utf8CodeUnitCount
                if end == kept.count || !isWordChar(kept[end]) { cut = end - p }
                break
            }
            if cut > 0 { p += cut; continue }
        }
        plain.append(kept[p])
        p += 1
    }
    // `\s+` into one space, then trimmed.
    var spaced = Bytes()
    var inSpace = false
    for b in plain {
        if isSpace(b) {
            if !inSpace { spaced.append(0x20) }
            inSpace = true
        } else {
            spaced.append(b)
            inSpace = false
        }
    }
    let result = String(decoding: spaced, as: UTF8.self).trimmed
    return result.isEmpty ? name : result
}
