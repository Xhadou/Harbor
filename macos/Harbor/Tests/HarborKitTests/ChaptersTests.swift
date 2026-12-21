import Testing
@testable import HarborKit

struct ChaptersTests {
    // A minimal EBML writer: an id's own bytes, then an 8-byte size.
    private func el(_ id: Int, _ body: [UInt8]) -> [UInt8] {
        var idBytes: [UInt8] = []
        var v = id
        while v > 0 { idBytes.append(UInt8(v & 0xFF)); v >>= 8 }
        var out = Array(idBytes.reversed())
        out.append(0x01)
        for i in stride(from: 6, through: 0, by: -1) { out.append(UInt8((body.count >> (8 * i)) & 0xFF)) }
        return out + body
    }
    private func uint(_ id: Int, _ v: Int) -> [UInt8] { el(id, (0..<8).map { UInt8((v >> (8 * (7 - $0))) & 0xFF) }) }
    private func cat(_ parts: [UInt8]...) -> [UInt8] { parts.flatMap { $0 } }

    private func atom(_ startMs: Int, _ title: String, hidden: Bool = false) -> [UInt8] {
        el(0xB6, cat(uint(0x91, startMs * 1_000_000), hidden ? uint(0x98, 1) : [], el(0x80, el(0x85, Array(title.utf8)))))
    }
    private var chapters: [UInt8] {
        el(0x1043A770, el(0x45B9, cat(atom(0, "Prologue"), atom(90_000, "Opening"), atom(180_000, "Part A"), atom(1_300_000, "Secret", hidden: true))))
    }
    private var header: [UInt8] { el(0x1A45DFA3, el(0x4282, Array("matroska".utf8))) }

    @Test func inlineChapters() async throws {
        let file = header + el(0x18538067, cat(el(0x1549A966, [UInt8](repeating: 0, count: 4)), chapters, el(0x1F43B675, [UInt8](repeating: 0, count: 16))))
        let got = try await Chapters.parse(file) { _, _ in nil }
        #expect(got == [Chapter(0, "Prologue"), Chapter(90_000, "Opening"), Chapter(180_000, "Part A")])
    }

    @Test func chaptersFoundThroughTheIndex() async throws {
        let info = el(0x1549A966, [UInt8](repeating: 0, count: 4))
        let cluster = el(0x1F43B675, [UInt8](repeating: 0, count: 64))
        // SeekHead's own size is fixed (8-byte position), so the chapters' place can be worked out first.
        func seekHead(_ pos: Int) -> [UInt8] { el(0x114D9B74, el(0x4DBB, cat(el(0x53AB, [0x10, 0x43, 0xA7, 0x70]), uint(0x53AC, pos)))) }
        let pos = seekHead(0).count + info.count + cluster.count
        let body = cat(seekHead(pos), info, cluster, chapters)
        let file = header + el(0x18538067, body)
        let segmentData = header.count + 4 + 8
        let head = Array(file[0..<(segmentData + seekHead(0).count + info.count + 10)]) // the read stops inside the cluster
        let got = try await Chapters.parse(head) { offset, length in Array(file[offset..<min(file.count, offset + length)]) }
        #expect(got.count == 3)
        #expect(got[1].title == "Opening")
    }

    @Test func aFileThatIsNotMatroskaHasNoChapters() async throws {
        #expect(try await Chapters.parse(Array("RIFF....AVI ".utf8)) { _, _ in nil } == [])
        #expect(try await Chapters.parse([]) { _, _ in nil } == [])
    }

    @Test func aTitleLongerThanTheFileIsUnreadableNotACrash() async {
        // The title claims 5 bytes and has 2; every element around it is well formed.
        let lying: [UInt8] = [0x85, 0x01, 0, 0, 0, 0, 0, 0, 5, 0x41, 0x42]
        let bad = header + el(0x18538067, el(0x1043A770, el(0x45B9, el(0xB6, cat(uint(0x91, 5), el(0x80, lying))))))
        await #expect(throws: (any Error).self) { try await Chapters.parse(bad) { _, _ in nil } }
    }

    @Test func namedChaptersBecomeSkips() {
        let segs = Chapters.toSegments([Chapter(0, "Previously on"), Chapter(60_000, "Intro"), Chapter(120_000, "Episode"), Chapter(2_500_000, "End Credits")], durationMs: 2_700_000)
        #expect(segs == [SkipSegment(.recap, 0, 60_000), SkipSegment(.intro, 60_000, 120_000), SkipSegment(.outro, 2_500_000, 2_700_000)])
    }

    @Test func untitledAnimeThemesByShape() {
        // 24 min: cold open, 89 s opening, the episode, 90 s ending, a 25 s preview.
        let segs = Chapters.toSegments([Chapter(0, "Chapter 1"), Chapter(120_000, "Chapter 2"), Chapter(209_000, "Chapter 3"), Chapter(1_320_000, "Chapter 4"), Chapter(1_410_000, "Chapter 5")], durationMs: 1_435_000)
        #expect(segs == [SkipSegment(.intro, 120_000, 209_000), SkipSegment(.outro, 1_320_000, 1_410_000)])
    }

    @Test func titlesAreMatchedAsWordsInAnyCase() {
        func kind(_ t: String) -> SkipKind? { Chapters.toSegments([Chapter(0, t), Chapter(100_000, "Episode")], durationMs: 0).first?.kind }
        #expect(kind("OP 2") == .intro)
        #expect(kind("Theme Song") == .intro)
        #expect(kind("Closing Credits") == .outro)
        #expect(kind("ED") == .outro)
        #expect(kind("Recap") == .recap)
        #expect(kind("Opera") == nil)
        #expect(kind("  ") == nil)
    }
}
