import Foundation
import Testing
@testable import HarborKit

/// Fields made by the Mac's stremio-watched.ts, so both apps tick the same episodes.
struct WatchedBitsTests {
    // Seasons 0 (two specials) to 3, ten episodes each, given in reverse to check the ordering.
    private let videos: [Video] = (0...3).flatMap { s in
        (1...(s == 0 ? 2 : 10)).map { e in
            Video(id: "tt0903747:\(s):\(e)", season: s, episode: e, released: "20\(10 + s)-01-\(e < 10 ? "0" : "")\(e)T00:00:00.000Z")
        }
    }.reversed()

    private let macField = "tt0903747:3:10:32:eJyTY2BsAAAA/gCg"
    private let macKeys: Set<String> = ["1:1", "1:2", "1:3", "2:5", "3:10", "0:2"]

    @Test func readsTheMacsField() {
        #expect(WatchedBits.decode(macField, videos) == macKeys)
    }

    @Test func readsAFieldWrittenBeforeANewSeason() {
        // Encoded on the Mac against seasons 0-2 only; season 3 came out later.
        #expect(WatchedBits.decode("tt0903747:2:10:22:eJxjYVAAAAAvACU=", videos) == ["1:1", "2:10"])
    }

    @Test func writesWhatItReads() {
        let field = WatchedBits.encode(macKeys, videos)!
        #expect(field.substringBeforeLast(":") == "tt0903747:3:10:32")
        #expect(WatchedBits.decode(field, videos) == macKeys)
    }

    @Test func writesTheBytesTheMacWrites() {
        // The same zlib stream (header 78 9c, default level) as Java's Deflater and the Mac's pako give.
        #expect(WatchedBits.encode(macKeys, videos) == macField)
    }

    @Test func ticksOneEpisode() {
        let field = WatchedBits.withWatched(macField, videos, videoId: "tt0903747:2:6")!
        #expect(WatchedBits.decode(field, videos) == macKeys.union(["2:6"]))
        #expect(WatchedBits.withWatched(field, videos, videoId: "tt0903747:2:6") == field)
        #expect(WatchedBits.decode(WatchedBits.withWatched(nil, videos, videoId: "tt0903747:1:4"), videos) == ["1:4"])
    }

    @Test func leavesAFieldItCannotLineUp() {
        #expect(WatchedBits.withWatched("tt9999999:1:1:32:eJyTY2BsAAAA/gCg", videos, videoId: "tt0903747:1:4") == nil)
        #expect(WatchedBits.decode("garbage", videos) == nil)
    }

    @Test func aFieldWithoutPaddingOrWithTooMuchIsReadAsJavaReadsIt() {
        #expect(WatchedBits.decode("tt0903747:2:10:22:eJxjYVAAAAAvACU", videos) == ["1:1", "2:10"])
        // Bigger than the 64 KB a watched field may hold: refused, not read.
        let bomb = Data(repeating: 0, count: 100_000)
        let packed = try! WatchedBits.deflate([UInt8](bomb))
        #expect(WatchedBits.decode("tt0903747:3:10:32:\(Data(packed).base64EncodedString())", videos) == nil)
    }

    @Test func noEpisodesOrNoFieldIsNothingWatched() {
        #expect(WatchedBits.decode(nil, videos) == [])
        #expect(WatchedBits.decode("", videos) == [])
        #expect(WatchedBits.decode(macField, []) == [])
        #expect(WatchedBits.encode(["1:1"], []) == nil)
    }
}
