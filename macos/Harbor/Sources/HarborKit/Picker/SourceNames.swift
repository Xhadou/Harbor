import Foundation

// What the Table calls a source (play-picker/modern/modern-rules.ts): its release group, else its
// file, else the addon's label; and what the addon says of it besides.

public struct SourceTitle: Sendable, Hashable {
    public enum Kind: String, Sendable { case group, file, label }
    public var kind: Kind
    public var text: String
}

public struct SourceLine: Sendable, Hashable {
    public enum Kind: String, Sendable { case file, words }
    public var kind: Kind
    public var text: String
}

public enum SourceNames {
    private static let blanks = JSRegex(#"[\s\p{DI}\u2800]+"#, "u")
    private static let visible = JSRegex(#"[^\s\p{DI}\u2800]"#, "u")
    private static let videoEnding = JSRegex(
        #"\.(?:mkv|mp4|m4v|avi|mov|webm|ts|mts|m2ts|wmv|asf|flv|f4v|mpg|mpeg|vob|iso|ogm|ogv|3gp|divx|rmvb)$"#, "i")
    private static let episodeTag = JSRegex(#"^(?:s\d{1,3}(?:e\d{1,4})*|e(?:p|pisode)?\d{1,4}|\d{1,3}x\d{1,4})(?:v\d)?$"#, "i")
    /// What is left behind a name's last dash: WEB-DL, WEB-DL.H264, Blu-Ray, HDTV-720p, X-Men.2000.
    private static let technicalWord = JSRegex(
        #"^(?:\d+|\d{3,4}[pi]|[48]k|[xh]26[45]|hevc|avc|av1|vp9|xvid|divx|(?:8|10|12)?bits?|e?ac3|aac\d*|ddp?\d*|dts|truehd|atmos|flac\d*|opus|mp3|audio|subs?|multi|dual|lat(?:ino)?|dl|rip|ray|hd|hq|web|webrip|bluray|bd|bdrip|brrip|dvd|dvdrip|hdrip|hdtv|hdts|hdcam|cam|ts|remux|hdr\d*|dv|sdr|complete|proper|repack)$"#,
        "i")

    /// Words of a text, and not parts of words.
    static func mark(_ words: String) -> JSRegex { JSRegex("(?<![a-z\\d])(?:\(words))(?![a-z\\d])", "i") }

    private static let year = mark(#"(?:19|20)\d{2}"#)
    private static let episode = mark(
        #"s\d{1,3}(?:[ ._-]?e\d{1,4})?|season[ ._-]?\d{1,2}|\d{1,2}x\d{2,4}|第\d{1,4}(?:[-~]\d{1,4})?[話话集回]"#)
    /// A title with " - 05 ", " - 01-12 " or "(01-12)" behind it that counts nothing else.
    private static func numbered(_ inFront: String, _ digits: Int) -> JSRegex {
        JSRegex("^\(inFront)[\\p{L}\\p{N}].*?(?:[\\s_]-[\\s_]\\d{\(digits),4}(?:\\.5|v\\d)?(?![\\p{L}\\p{N}.])(?!\\s(?:[kmg]i?b|[km]bps|fps|bits?|min(?:ute)?s?|seed(?:er)?s?|peers?)\\b)|[([]\\d{\(digits),4}[-~]\\d{\(digits),4}[)\\]])", "iu")
    }
    /// With its group in brackets in front one digit is enough, without it there have to be two.
    private static let fansubEpisodes = [numbered(#"(?:[[【][^\]】]+[\]】][\s_]*)+"#, 1), numbered("", 2)]
    private static let madeOf = [
        #"\d{3,4}[pi]|[48]k|uhd"#,
        #"blu-?ray|bdrip|brrip|web-?dl|webrip|hdrip|hdtv|dvdrip|remux|hdcam|hdts"#,
        #"[xh][. ]?26[45]|hevc|avc|av1|xvid"#,
    ].map(mark)

    private static let separator = JSRegex(#"\s[|•·]\s"#)
    private static let sign = JSRegex(#"\p{So}"#, "u")
    private static let letterOrNumber = JSRegex(#"[\p{L}\p{N}]"#, "u")
    private static let labelBefore = JSRegex(#"^\p{L}+:\s*$"#, "u")
    private static let bracketOrOneWord = JSRegex(#"^[[【]|^\S+$"#)
    private static let signsInFront = JSRegex(#"^[\p{So}\p{M}\p{Cf}\s]+"#, "u")
    private static let nameLabel = JSRegex(#"^name:\s+"#, "i")
    private static let libraryAddon = JSRegex(#"^(?:rd|tb|ad|pm|dl)-library$"#)
    private static let opensName = JSRegex(#"^[\p{L}\p{N}[(【]"#, "u")
    private static let webAddress = JSRegex(#"\.[a-z]{2,}$"#, "i")
    /// What an uploader's tag has in front of it, a dashed word: -GROUP[
    private static let dashedWord = JSRegex(#"-[\s([{【]*[\p{L}\p{N}_]+[\s\])}】]*[[({【]$"#, "u")
    private static let openBracketLast = JSRegex(#"[[({【]$"#)
    private static let blankLast = JSRegex(#"\s$"#)
    private static let wordBreaks = JSRegex(#"[.\s_]+"#)

    // MARK: Text as JavaScript has it

    private static func string(_ u: [UInt16]) -> String { String(decoding: u, as: UTF16.self) }
    private static func replacing(_ rx: JSRegex, in s: String, with r: String) -> String {
        string(StreamParser.replaceAll(rx, Array(s.utf16), with: Array(r.utf16)))
    }
    private static func contains(_ s: String, _ part: String) -> Bool { StreamParser.indexOf(Array(s.utf16), Array(part.utf16)) != nil }
    private static func rawLines(_ s: String?) -> [String] {
        s.map { $0.utf16.split(separator: 10, omittingEmptySubsequences: false).map { string(Array($0)) } } ?? []
    }
    private static func head(_ s: String) -> String {
        let h = JSHaystack(s)
        return separator.firstMatch(h).map { h.string(0..<$0.start) } ?? s
    }
    static func evenly(_ s: String) -> String { JS.trim(replacing(blanks, in: s, with: " ")) }
    static func lines(_ s: String?) -> [String] { rawLines(s).map { JS.trim($0) } }
    static func firstLine(_ s: String?) -> String? { lines(s).first { visible.test($0) } }

    // MARK: What a line is

    private static func firstFact(_ s: String) -> Int? {
        let h = JSHaystack(s)
        return ([episode] + madeOf).compactMap { $0.firstMatch(h)?.start }.min()
    }

    /// Facts in a row stand behind signs or a separator, or have a label or nothing before them.
    private static func listsFacts(_ line: String) -> Bool {
        if sign.test(line) { return true }
        let head = head(line)
        guard let at = firstFact(head) else { return firstFact(line) != nil }
        let before = string(Array(Array(head.utf16)[..<at])), h = JSHaystack(before)
        let title = year.firstMatch(h).map { h.string(0..<$0.start) + h.string($0.end..<h.count) } ?? before
        return !letterOrNumber.test(title) || labelBefore.test(title)
    }

    /// The name of a release ends as a file, or says which film or episode it is and what it is made
    /// of. One that is a single word or opens with its group in brackets need not say which, but more
    /// of the rest.
    private static func namesRelease(_ line: String) -> Bool {
        if videoEnding.test(line) { return true }
        if listsFacts(line) { return false }
        let head = JSHaystack(head(line))
        let made = madeOf.count { $0.test(head) }
        let saysWhich = ([year, episode] + fansubEpisodes).contains { $0.test(head) }
        return saysWhich ? made > 0 : made > 1 && bracketOrOneWord.test(head)
    }

    private static func unmarked(_ line: String) -> String {
        replacing(nameLabel, in: replacing(signsInFront, in: line, with: ""), with: "")
    }

    private static func bareName(_ line: String) -> String {
        let name = Array(unmarked(line).utf16)
        guard let slash = name.lastIndex(of: 0x2F), slash > 0, namesRelease(string(Array(name[..<slash]))) else { return string(name) }
        return string(Array(name[(slash + 1)...]))
    }

    /// Of an addon's two texts the one the plain list prints.
    private static func ownText(_ s: AddonStream) -> String? { firstLine(s.title) != nil ? s.title : s.description }

    /// Harbor's own debrid library keeps the file's name where addons have their label.
    static func fileInLabel(_ s: AddonStream) -> String? { libraryAddon.test(s.addonId) ? firstLine(s.name) : nil }

    private static func handedName(_ s: AddonStream) -> String? {
        firstLine(s.behaviorHints?.filename) ?? firstLine(s.behaviorHints?.fileName) ?? fileInLabel(s)
    }

    // MARK: Its line, title and words

    /// A torrent's first line is its name. An addon that gathers others hands over a plain title where
    /// it knows no file name; that is its words.
    public static func line(_ s: AddonStream) -> SourceLine? {
        let handed = handedName(s), first = firstLine(ownText(s))
        guard let words = handed ?? first else { return nil }
        if s.opensPage { return SourceLine(kind: .words, text: words) }
        if let handed, namesRelease(handed) || handed == fileInLabel(s) { return SourceLine(kind: .file, text: handed) }
        let own = first.flatMap { l in handed.map { evenly(l) == evenly($0) } == true ? nil : l } ?? ""
        let named = JS.truthy(s.infoHash) && opensName.test(own)
        if named, firstLine(s.title) != nil { return SourceLine(kind: .file, text: own) }
        var plain = AddonStream(addonId: "", addonName: "")
        plain.title = s.title
        plain.description = s.description
        if let written = [string(StreamFilename.line(of: plain)), own].map(bareName).first(where: namesRelease) {
            return SourceLine(kind: .file, text: written)
        }
        if named, !listsFacts(own) { return SourceLine(kind: .file, text: own) }
        return SourceLine(kind: .words, text: words)
    }

    /// A bracket that opens the text does not count: the whole name can stand in it.
    private static func endsInBracket(_ s: String) -> Bool {
        var open: [Int] = []
        for (at, u) in s.utf16.enumerated() {
            if [0x5B, 0x28, 0x7B, 0x3010].contains(u) { open.append(at) } else if [0x5D, 0x29, 0x7D, 0x3011].contains(u) { _ = open.popLast() }
        }
        return open.contains { $0 > 0 }
    }

    /// A group stands right behind a bracket, or behind a dash and what its release says of itself.
    /// Behind a dash in a later bracket stands a language: [POR-BR]
    private static func endsRelease(_ line: String, _ group: String) -> Bool {
        let l = Array(line.utf16), g = Array(group.utf16)
        // JavaScript's slice(0, -1) where the group is not in the line.
        let at = l.count < g.count ? nil : (0...(l.count - g.count)).last { l[$0..<($0 + g.count)].elementsEqual(g) }
        let before = string(Array(l[..<(at ?? max(l.count - 1, 0))])), h = JSHaystack(before)
        if openBracketLast.test(h) { return !dashedWord.test(h) }
        if blankLast.test(h) || endsInBracket(before) { return false }
        return ([year, episode] + madeOf).contains { $0.test(h) }
    }

    /// The parser takes what stands last in a text for the group, so it reads one where there is none.
    /// A group has words of its own and a place of its own in the name of a release; a word that stands
    /// only elsewhere, in the addon's label or among its other words, is a word of those.
    private static func believableGroup(_ p: ParsedStream) -> String? {
        let s = p.stream
        guard let read = p.releaseGroup else { return nil }
        let group = replacing(videoEnding, in: JS.trim(read), with: "")
        if group.isEmpty || webAddress.test(group) { return nil }
        let words = replacing(wordBreaks, in: group, with: " ").components(separatedBy: " ")
        if words.contains(where: { technicalWord.test($0) || episodeTag.test($0) }) { return nil }
        func inIt(_ t: String) -> Bool { contains(t, group) }
        let handed = [s.behaviorHints?.filename, s.behaviorHints?.fileName, fileInLabel(s)].compactMap(\.self).filter(inIt)
        if handed.contains(where: { namesRelease($0) && endsRelease($0, group) }) { return group }
        let said = handed + (rawLines(s.title) + rawLines(s.description)).filter(inIt)
        if said.map(unmarked).contains(where: { !listsFacts($0) && endsRelease($0, group) }) { return group }
        return (said + [s.name].compactMap(\.self)).contains(where: inIt) ? nil : group
    }

    public static func title(_ p: ParsedStream) -> SourceTitle {
        if let group = believableGroup(p) { return SourceTitle(kind: .group, text: group) }
        if let l = line(p.stream), l.kind == .file { return SourceTitle(kind: .file, text: l.text) }
        return SourceTitle(kind: .label, text: firstLine(p.stream.name) ?? p.stream.addonName)
    }

    /// The rest of the addon's label, and then all or the first of its other words, none twice. Of a
    /// web page only the words.
    public static func words(_ p: ParsedStream, all: Bool = true) -> [String] {
        let s = p.stream
        var said = Set<String>()
        /// The same words behind two signs are two things: what is spoken, and what is written.
        func isFresh(_ text: String) -> Bool {
            let line = evenly(text), words = unmarked(line)
            if line.isEmpty || said.contains(line) || said.contains(words) || said.contains("\n\(line)") { return false }
            said.formUnion([line, "\n\(words)"])
            return true
        }
        _ = isFresh(title(p).text)
        let label = s.opensPage ? [] : lines(s.name).filter(isFresh)
        let words = lines(handedName(s)).filter(isFresh) + lines(ownText(s)).filter(isFresh)
        return label + (all ? words : Array(words.prefix(1)))
    }
}

extension AddonStream {
    /// An entry that only opens a web page has no file behind it, whatever its text says of one.
    public var opensPage: Bool { !JS.truthy(url) && !JS.truthy(infoHash) && JS.truthy(externalUrl) }
}

extension AddonStream {
    /// What can be given to another program: the link, the page, or a magnet with the file's name and trackers.
    public var copyLink: String? {
        if let link = [url, externalUrl].compactMap(\.self).first(where: { !$0.isEmpty }) { return link }
        guard let hash = infoHash?.trimmed.lowercased(), hash.count == 40, hash.allSatisfy(\.isHexDigit) else { return nil }
        let t = TorrentSource(infoHash: hash, trackers: TorrentSource.trackers(sources))
        return "magnet:?" + (["xt=urn%3Abtih%3A\(hash)"] + (behaviorHints?.filename.map { ["dn=\($0.queryEncoded)"] } ?? []) + t.trackers.map { "tr=\($0.queryEncoded)" }).joined(separator: "&")
    }
}
