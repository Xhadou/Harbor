import Foundation
import Testing
@testable import HarborKit

struct SubtitleMemoryTests {
    @Test func aChoiceIsKeptPerEpisodeAndRelease() {
        let store = MemoryStore(), memory = SubtitleMemory(store)
        let release = SubtitleMemory.stream(infoHash: "ABC", file: 2), other = SubtitleMemory.stream(infoHash: nil, file: nil, addon: "A", title: "  Some   Film ")
        #expect(release == "torrent:abc:2" && other == "release:a||some film|||")
        #expect(SubtitleMemory.stream(infoHash: nil, file: nil) == nil)

        let media = SubtitleMemory.media("tt1", season: 1, episode: 2)
        #expect(media == "tt1|1|2" && SubtitleMemory.media("tt1", season: nil, episode: nil) == "tt1||")
        memory.set(media, [("source", .string("/tmp/a.srt")), ("imported", .bool(true)), ("lang", .null), ("streamKey", .string(release!))], now: 5)
        let kept = memory.get(media)!
        #expect(kept["lang"] == nil && kept.double("updatedAt") == 5)
        #expect(SubtitleMemory.file(kept) == "/tmp/a.srt")
        #expect(SubtitleMemory.applies(kept, to: release) && !SubtitleMemory.applies(kept, to: other))
        #expect(memory.get("tt1|1|3") == nil)
        memory.forget(media)
        #expect(memory.get(media) == nil)
    }

    @Test func aLinkIsNotAFileAndOffFitsEveryRelease() {
        let link = JSON.Object([("source", .string("https://x/a.srt")), ("imported", .bool(true)), ("streamKey", .string("a"))])
        #expect(SubtitleMemory.file(link) == nil && !SubtitleMemory.applies(link, to: "b"))
        #expect(SubtitleMemory.applies(.init([("off", .bool(true))]), to: "b"))
    }

    @Test func theOldestGoFirst() {
        let store = MemoryStore(), memory = SubtitleMemory(store)
        for i in 0...SubtitleMemory.limit { memory.set("f\(i)", [("off", .bool(true))], now: i + 1) }
        #expect(memory.get("f0") == nil && memory.get("f1") != nil && memory.get("f\(SubtitleMemory.limit)") != nil)
    }

    @Test func whatALinkCanBeAskedFor() {
        typealias Kind = SyncRequest.Kind
        #expect(Kind(url: "file:///a.mkv", infoHash: nil) == .local && Kind(url: "/a.mkv", infoHash: nil) == .local)
        #expect(Kind(url: "https://x/a.mkv", infoHash: nil) == .http && Kind(url: "https://x/a.mkv", infoHash: "ab") == .debrid)
        #expect(Kind(url: "https://x/a.m3u8?t=1", infoHash: nil) == .hls)
        #expect(Kind(url: "http://127.0.0.1:1/stream/ab/0", infoHash: "ab") == .torrent)
        #expect(Kind(url: "http://127.0.0.1:1/file", infoHash: "ab") == nil && Kind(url: "http://localhost:1/stream/ab/0", infoHash: nil) == nil)
    }

    @Test func theFormatComesFromTheNameThenTheTrack() {
        let srt = Data("1\n00:00:01,000 --> 00:00:02,000\nHello\n".utf8)
        let a = SubtitleFile.opened(srt, name: "https://x/a.srt?k=1", codec: nil, lang: "en")
        #expect(a.format == .srt && a.cues.map(\.text) == ["Hello"] && a.cues.first?.start == 1)
        #expect(SubtitleFile.opened(srt, name: "a", codec: "subrip", lang: nil).format == .srt)
        let vtt = Data("WEBVTT\n\n00:01.000 --> 00:02.000\nHi\n".utf8)
        #expect(SubtitleFile.opened(vtt, name: "a", codec: "webvtt", lang: nil).cues.map(\.text) == ["Hi"])
    }
}
