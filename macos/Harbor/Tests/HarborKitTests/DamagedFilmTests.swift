@testable import HarborKit
import Testing

/// Films whose index says impossible things: each is refused or read, and none ends the app.
struct DamagedFilmTests {
    private struct Bytes: FilmBytes {
        let b: [UInt8]
        func read(_ from: Int, _ count: Int) async throws -> [UInt8] {
            guard from >= 0, from < b.count, count > 0 else { return [] }
            return Array(b[from..<from + min(count, b.count - from)])
        }
    }

    // MARK: Building them

    private static func be(_ n: UInt64, _ width: Int) -> [UInt8] { (0..<width).reversed().map { UInt8(truncatingIfNeeded: n >> UInt64($0 * 8)) } }
    private static func box(_ name: String, _ c: [UInt8]) -> [UInt8] { be(UInt64(c.count + 8), 4) + Array(name.utf8) + c }
    private static func table(_ name: String, _ c: [UInt8]) -> [UInt8] { box(name, [0, 0, 0, 0] + c) }
    private static let most: [UInt8] = [0x7F] + [UInt8](repeating: 0xFF, count: 7), least: [UInt8] = [0x80] + [UInt8](repeating: 0, count: 7)

    /// Two pictures of five bytes; `end` lies at the very end of the file.
    private static func mp4(stts: [UInt8] = be(1, 4) + be(2, 4) + be(10, 4), stsz: [UInt8] = be(0, 4) + be(2, 4) + be(5, 4) + be(5, 4),
                            stsc: [UInt8] = be(1, 4) + be(1, 4) + be(2, 4) + be(1, 4), chunks: [UInt8] = table("stco", be(1, 4) + be(40, 4)), end: [UInt8] = []) -> [UInt8] {
        var entry = [UInt8](repeating: 0, count: 78), hdlr = [UInt8](repeating: 0, count: 24), mdhd = [UInt8](repeating: 0, count: 24)
        (entry[25], entry[27], mdhd[15]) = (64, 36, 100)
        hdlr.replaceSubrange(8..<12, with: Array("vide".utf8))
        let stsd = table("stsd", be(1, 4) + box("avc1", entry + box("avcC", [1, 2, 3, 4, 5, 6, 7, 8])))
        let stbl = box("stbl", stsd + table("stts", stts) + table("stsc", stsc) + table("stsz", stsz) + chunks)
        return box("ftyp", Array("isom0000".utf8)) + box("moov", box("trak", box("mdia", box("mdhd", mdhd) + box("hdlr", hdlr) + box("minf", stbl)) + end))
    }

    private static func el(_ id: [UInt8], _ c: [UInt8]) -> [UInt8] { id + [0x08] + be(UInt64(c.count), 4) + c }

    /// One picture of three bytes. `cluster` nil: where it really is.
    private static func mkv(cluster: [UInt8]? = nil, inside: [UInt8]? = nil, list: [UInt8]? = nil, time: [UInt8] = [0], cue: [UInt8] = [0], block: [UInt8] = [0x81, 0, 0, 0x80, 9, 9, 9], after: UInt8 = 0xEC) -> [UInt8] {
        let track = el([0xAE], el([0xD7], [1]) + el([0x83], [1]) + el([0x86], Array("V_MPEG4/ISO/AVC".utf8)) + el([0x63, 0xA2], [1, 2, 3, 4]) + el([0xE0], el([0xB0], [64]) + el([0xBA], [36])))
        func front(_ at: [UInt8]) -> [UInt8] {
            (list.map { el([0x11, 0x4D, 0x9B, 0x74], el([0x4D, 0xBB], el([0x53, 0xAB], [0x15, 0x49, 0xA9, 0x66]) + el([0x53, 0xAC], $0))) } ?? []) + el([0x16, 0x54, 0xAE, 0x6B], track)
                + el([0x1C, 0x53, 0xBB, 0x6B], el([0xBB], el([0xB3], cue) + el([0xB7], el([0xF7], [1]) + el([0xF1], at) + (inside.map { el([0xF0], $0) } ?? []))))
        }
        let at = cluster ?? be(UInt64(front(be(0, 4)).count), 4)
        return el([0x1A, 0x45, 0xDF, 0xA3], [0]) + el([0x18, 0x53, 0x80, 0x67], front(at) + el([0x1F, 0x43, 0xB6, 0x75], el([0xE7], time) + el([0xA3], block) + [UInt8](repeating: after, count: 64)))
    }

    // MARK: Reading them

    /// Its first picture's length; nil where it was refused.
    private func first(_ file: [UInt8]) async -> Int? {
        guard let index = try? await FilmIndex.read(Bytes(b: file)) else { return nil }
        return try? await index.picture(0, of: Bytes(b: file), guess: 4096).count
    }

    @Test func soundOnesAreRead() async {
        #expect(await first(Self.mp4()) == 5)
        #expect(await first(Self.mkv()) == 3)
    }

    @Test func anEditListMayBeEmptyOrAbsurd() async {
        #expect(await first(Self.mp4(end: Self.box("edts", Self.box("elst", [])))) == 5)
        #expect(await first(Self.mp4(end: Self.box("edts", Self.box("elst", [1, 0, 0, 0] + Self.be(1, 4) + Self.be(0, 8) + Self.least + Self.be(0, 4))))) == 5)
    }

    @Test func timesAndPlacesPastAllBoundsAreRefused() async {
        #expect(await first(Self.mp4(stts: Self.be(1, 4) + Self.be(0xFFFF_FFFF, 4) + Self.be(0xFFFF_FFFF, 4))) == nil)
        #expect(await first(Self.mp4(chunks: Self.table("co64", Self.be(1, 4) + Self.most))) == nil)
        #expect(await first(Self.mp4(chunks: Self.table("co64", Self.be(1, 4) + Self.least))) == nil)
        #expect(await first(Self.mkv(cluster: Self.most)) == nil)
        #expect(await first(Self.mkv(cue: Self.least)) == nil)
        #expect(await first(Self.mkv(time: Self.most)) == nil)
        // The cluster itself is sound, and so is the film without its list.
        #expect(await first(Self.mkv(inside: Self.most)) == 3)
        #expect(await first(Self.mkv(list: Self.most)) == nil)
    }

    @Test func aBlockShorterThanItsHeadIsNone() async {
        #expect(await first(Self.mkv(block: [0x81], after: 0x80)) == nil)
    }

    /// Four billion pictures of four gigabytes in one place: no memory for them, and no time spent counting.
    @Test(.timeLimit(.minutes(1))) func anAbsurdNumberOfPicturesTakesNoTime() async {
        let many = Self.be(0xFFFF_FFFF, 4), run = Self.be(1, 4) + Self.be(1, 4) + many + Self.be(1, 4)
        #expect(await first(Self.mp4(stts: Self.be(1, 4) + many + Self.be(1, 4), stsz: many + many, stsc: run)) == nil)
        #expect(await first(Self.mp4(stts: Self.be(1, 4) + many + Self.be(1, 4), stsz: Self.be(5, 4) + many, stsc: run)) == 5)
    }
}
