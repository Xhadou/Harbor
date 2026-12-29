import Foundation

// Skips from the file's own chapters, as the Mac reads them from mpv (skip-intro/chapters.ts).
// Media3 doesn't hand MKV chapters over, so on the TV they are read from the file: the start of
// it, and, when the chapters are further in, the part its index points to. Other containers have
// none. The reading is the caller's (it fetches byte ranges); what the bytes and the titles mean is here.

public struct Chapter: Hashable, Sendable {
    public var startMs: Int
    public var title: String

    public init(_ startMs: Int, _ title: String) { self.startMs = startMs; self.title = title }
}

/// The skips a file's chapter titles name, and those only their place and length suggest.
public struct ChapterSkips: Hashable, Sendable {
    public var titled: SourceAnswer
    public var shaped: SourceAnswer
}

public enum Chapters {
    public static let timeBoxMs = 4_000

    /// The skips the video's chapters name or shape; none for a file without chapters. A read that
    /// fails or outlasts its time-box counts as failed, so it is tried again on the next playback.
    public static func segments(
        url: String?, durationMs: Int, timeBox: Duration = .milliseconds(timeBoxMs),
        read: @escaping @Sendable (String) async throws -> [Chapter]
    ) async -> ChapterSkips {
        guard let url, url.startsWith("http") else { return ChapterSkips(titled: SourceAnswer(), shaped: SourceAnswer()) }
        let chapters: [Chapter]? = await withTaskGroup(of: [Chapter]?.self) { group in
            group.addTask { try? await read(url) }
            group.addTask {
                try? await Task.sleep(for: timeBox)
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
        guard let chapters else { return ChapterSkips(titled: .failed, shaped: .failed) }
        let (titled, shaped) = split(chapters, durationMs: durationMs)
        return ChapterSkips(titled: SourceAnswer(titled), shaped: SourceAnswer(shaped))
    }

    // MARK: Matroska

    private static let head = 256 * 1024
    private static let ebml = 0x1A45DFA3
    private static let segment = 0x18538067
    private static let seekHead = 0x114D9B74
    private static let seek = 0x4DBB
    private static let seekId = 0x53AB
    private static let seekPosition = 0x53AC
    private static let chaptersId = 0x1043A770
    private static let cluster = 0x1F43B675
    private static let edition = 0x45B9
    private static let atom = 0xB6
    private static let timeStart = 0x91
    private static let hidden = 0x98
    private static let display = 0x80
    private static let string = 0x85

    /// What Kotlin's array index and cast errors were: the file isn't what it says.
    struct Unreadable: Error {}

    private struct VInt {
        let value: Int
        let length: Int
        var unknown = false
    }

    private static func byte(_ b: [UInt8], _ i: Int) throws -> Int {
        guard b.indices.contains(i) else { throw Unreadable() }
        return Int(b[i])
    }

    /// An element's id or size where it starts, and how many bytes that took.
    private static func vint(_ b: [UInt8], _ at: Int, keepMarker: Bool) throws -> VInt? {
        if at >= b.count { return nil }
        let first = try byte(b, at)
        if first == 0 { return nil }
        let len = UInt8(first).leadingZeroBitCount + 1
        if !(1...8).contains(len) || at + len > b.count { return nil }
        var v = keepMarker ? first : first & (0xFF >> len)
        var allOnes = (first & (0xFF >> len)) == (0xFF >> len)
        for i in 1..<max(len, 1) {
            let x = Int(b[at + i])
            if x != 0xFF { allOnes = false }
            v = (v << 8) | x
        }
        return VInt(value: v, length: len, unknown: !keepMarker && allOnes)
    }

    private struct Element {
        let id: Int
        let dataStart: Int
        let size: Int
        let unknown: Bool
        var end: Int { unknown ? .max : dataStart + size }
    }

    private static func element(_ b: [UInt8], _ at: Int) throws -> Element? {
        guard let id = try vint(b, at, keepMarker: true), let size = try vint(b, at + id.length, keepMarker: false) else { return nil }
        return Element(id: id.value, dataStart: at + id.length + size.length, size: size.value, unknown: size.unknown)
    }

    private static func children(_ b: [UInt8], from: Int, to: Int) throws -> [Element] {
        var out: [Element] = []
        var at = from
        while at < min(to, b.count) {
            guard let e = try element(b, at) else { break }
            out.append(e)
            if e.unknown { break }
            let next = e.dataStart + e.size
            if next > Int(Int32.max) { break }
            at = next
        }
        return out
    }

    private static func uint(_ b: [UInt8], _ e: Element) throws -> Int {
        var v = 0
        for i in 0..<max(0, min(Int(Int32(truncatingIfNeeded: e.size)), 8)) { v = (v << 8) | (try byte(b, e.dataStart + i)) }
        return v
    }

    /// The chapters in the start of a file `head`; `fetch(offset, length)` reads more of it when the index
    /// points further in, and gives nil where it can't.
    public static func parse(_ head: [UInt8], fetch: (Int, Int) async throws -> [UInt8]?) async throws -> [Chapter] {
        guard let ebmlEl = try element(head, 0), ebmlEl.id == ebml else { return [] }
        guard let segmentEl = try element(head, Int(Int32(truncatingIfNeeded: ebmlEl.end))), segmentEl.id == segment else { return [] }
        var seekTo: Int?
        scan: for e in try children(head, from: segmentEl.dataStart, to: segmentEl.end) {
            switch e.id {
            case chaptersId: if e.end <= head.count { return try chapters(head, e) }
            case seekHead:
                for s in try children(head, from: e.dataStart, to: e.end) where s.id == seek {
                    let inner = try children(head, from: s.dataStart, to: s.end)
                    let id = try inner.first { $0.id == seekId }.map { try uint(head, $0) }
                    if id == chaptersId { seekTo = try inner.first { $0.id == seekPosition }.map { try uint(head, $0) } }
                }
            case cluster: break scan
            default: break
            }
        }
        guard let pos = seekTo else { return [] }
        // Chapters are small; a first read usually holds them, else one more for the rest.
        let at = segmentEl.dataStart + pos
        guard var part = try await fetch(at, 64 * 1024) else { return [] }
        guard let e = try element(part, 0), e.id == chaptersId, !e.unknown else { return [] }
        if e.end > part.count {
            if e.end > 4 * 1024 * 1024 { return [] }
            guard let more = try await fetch(at, e.end) else { return [] }
            part = more
        }
        return try chapters(part, e)
    }

    /// The first edition's chapters that aren't hidden, by start.
    private static func chapters(_ b: [UInt8], _ chapters: Element) throws -> [Chapter] {
        guard let ed = try children(b, from: chapters.dataStart, to: chapters.end).first(where: { $0.id == edition }) else { return [] }
        var out: [Chapter] = []
        for a in try children(b, from: ed.dataStart, to: ed.end) where a.id == atom {
            let parts = try children(b, from: a.dataStart, to: a.end)
            if try parts.contains(where: { try $0.id == hidden && uint(b, $0) == 1 }) { continue }
            guard let startEl = parts.first(where: { $0.id == timeStart }) else { continue }
            let start = try uint(b, startEl)
            var title = ""
            if let d = parts.first(where: { $0.id == display }), let s = try children(b, from: d.dataStart, to: d.end).first(where: { $0.id == string }) {
                let size = Int(Int32(truncatingIfNeeded: s.size))
                guard size >= 0, s.dataStart >= 0, s.dataStart + size <= b.count else { throw Unreadable() }
                title = String(decoding: b[s.dataStart..<s.dataStart + size], as: UTF8.self).trimmed
            }
            out.append(Chapter(start / 1_000_000, title))
        }
        return out.enumerated().sorted { ($0.element.startMs, $0.offset) < ($1.element.startMs, $1.offset) }.map(\.element)
    }

    // MARK: Titles and shapes

    private static func patterns(_ list: [String]) -> [NSRegularExpression] {
        list.map { try! NSRegularExpression(pattern: $0, options: .caseInsensitive) }
    }

    private static let space = "[ \\t\\n\\x0B\\f\\r]"
    private static let intro = patterns(["\\b(opening|op)\\b", "\\bop\(space)?[0-9]+\\b", "\\bintro\\b", "\\bopening\(space)*credits\\b", "\\btheme\(space)*song\\b"])
    private static let outro = patterns(["\\b(ending|ed)\\b", "\\bed\(space)?[0-9]+\\b", "\\b(outro|outtro)\\b", "\\bend\(space)*credits?\\b", "\\bclosing\(space)*credits?\\b", "\\bcredits?\\b"])
    private static let recap = patterns(["\\b(recap|previously)\\b"])

    private static func matches(_ list: [NSRegularExpression], _ s: String) -> Bool {
        let r = NSRange(location: 0, length: s.utf16.count)
        return list.contains { $0.firstMatch(in: s, range: r) != nil }
    }

    // Anime ships the opening and ending as chapters titled "Chapter 2" or in Japanese, so
    // their place and length are the only sign: 30–110 s, in the first or last fifth of an
    // episode under 35 min.
    private static let episodeMaxMs = 35 * 60_000
    private static let themeMinMs = 30_000
    private static let themeMaxMs = 110_000
    private static let idealIntroMs = 90_000
    private static let edge = 0.2

    private static func classify(_ title: String) -> SkipKind? {
        if title.isBlank { return nil }
        if matches(recap, title) { return .recap }
        if matches(intro, title) { return .intro }
        if matches(outro, title) { return .outro }
        return nil
    }

    /// Each chapter runs to the next one's start (chaptersToSegments on the Mac).
    public static func toSegments(_ chapters: [Chapter], durationMs: Int) -> [SkipSegment] {
        let (titled, shaped) = split(chapters, durationMs: durationMs)
        return (titled + shaped).enumerated().sorted { ($0.element.startMs, $0.offset) < ($1.element.startMs, $1.offset) }.map(\.element)
    }

    /// The skips chapter titles name, and those found by shape where no title names one.
    static func split(_ chapters: [Chapter], durationMs: Int) -> ([SkipSegment], [SkipSegment]) {
        if chapters.isEmpty { return ([], []) }
        let sorted = chapters.enumerated().sorted { ($0.element.startMs, $0.offset) < ($1.element.startMs, $1.offset) }.map(\.element)
        func span(_ i: Int) -> (Int, Int) {
            let next = i + 1 < sorted.count ? sorted[i + 1].startMs : (durationMs > 0 ? durationMs : sorted[i].startMs + idealIntroMs)
            return (sorted[i].startMs, next)
        }
        let named: [SkipSegment] = sorted.indices.compactMap { i in
            guard let kind = classify(sorted[i].title) else { return nil }
            let (s, e) = span(i)
            return e > s ? SkipSegment(kind, s, e) : nil
        }
        var unnamed: [SkipSegment] = []
        if (1...episodeMaxMs).contains(durationMs) {
            let candidates = sorted.indices.map(span).filter { s, e in
                (themeMinMs...themeMaxMs).contains(e - s) && !named.contains { s < $0.endMs && $0.startMs < e }
            }
            if !named.contains(where: { $0.kind == .intro }) {
                var best: (Int, Int)?
                for c in candidates where Double(c.0) <= Double(durationMs) * edge {
                    if best == nil || abs(c.1 - c.0 - idealIntroMs) < abs(best!.1 - best!.0 - idealIntroMs) { best = c }
                }
                if let best { unnamed.append(SkipSegment(.intro, best.0, best.1)) }
            }
            if !named.contains(where: { $0.kind == .outro }) {
                // One ending or none: several late chapters of theme length is a music disc, not an episode.
                let endings = candidates.filter { c in Double(c.1) >= Double(durationMs) * (1 - edge) && !unnamed.contains { $0.startMs == c.0 } }
                if endings.count == 1 { unnamed.append(SkipSegment(.outro, endings[0].0, endings[0].1)) }
            }
        }
        return (named, unnamed.enumerated().sorted { ($0.element.startMs, $0.offset) < ($1.element.startMs, $1.offset) }.map(\.element))
    }
}

extension Chapters {
    /// The skips a chapter list mpv read from the file names or shapes, as the two answers the merge
    /// takes them as (chapters, chapterShapes).
    public static func skips(_ chapters: [Chapter], durationMs: Int) -> ChapterSkips {
        let (titled, shaped) = split(chapters, durationMs: durationMs)
        return ChapterSkips(titled: SourceAnswer(titled), shaped: SourceAnswer(shaped))
    }
}
