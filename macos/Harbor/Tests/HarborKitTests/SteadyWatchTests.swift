import Foundation
import Testing
@testable import HarborKit

@Suite struct SteadyWatchTests {
    /// Every combination in one string of the answers `shouldFlagAsStub` (dead-streams.ts) gives.
    @Test func aPlaceholderIsToldFromAShortFilm() {
        let released = "00000000000000000000000000000000000000000000000000000000000000000000001001100000100110000000000000001001100000100110000010011100111001110011100110000010011000000000000000100110000010011000001001110011100111001110011000001001100000000000000010011000001001100000100111001110011100111001100000100110000000000000001001100000100110000010011100111001110011100110000010011000000000000000100110000010011000001001110011100111001100000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000"
        var own = ""
        for d in [0, 1, 30, 149, 150, 179.9, 180, 400] { for r in [nil, 0, 1, 2, 9, 10, 45] { for a in [false, true] { for b in [nil, 1e6, 104_857_599, 104_857_600, 5e9] {
            own += PlaceholderClip.standsIn(durationSec: d, runtimeMinutes: r, anime: a, bytes: b) ? "1" : "0"
        } } } }
        #expect(own == released)
        #expect(PlaceholderClip.tooShort(149.9) && !PlaceholderClip.tooShort(150) && !PlaceholderClip.tooShort(nil) && !PlaceholderClip.tooShort(0))
    }

    @Test func aPlaceholderLeadsNowhere() {
        #expect(FilmEnd.of(durationSec: 1400, hasNext: true, autoPlay: true) == .next)
        #expect(FilmEnd.of(durationSec: 60, hasNext: true, autoPlay: true) == .stay)
        #expect(FilmEnd.of(durationSec: nil, hasNext: true, autoPlay: true) == .stay)
        #expect(FilmEnd.of(durationSec: 1400, hasNext: true, autoPlay: true, nearEnd: true) == .stay)
        #expect(FilmEnd.of(durationSec: 1400, hasNext: true, autoPlay: false) == .close)
        #expect(FilmEnd.of(durationSec: 6000, hasNext: false, autoPlay: true) == .close)
        #expect(FilmEnd.of(durationSec: 6000, hasNext: false, autoPlay: true, nearEnd: true) == .stay)
        #expect(FilmEnd.of(durationSec: 60, hasNext: false, autoPlay: true) == .close)
        #expect(FilmEnd.of(durationSec: 60, hasNext: false, autoPlay: true, queued: true) == .stay)
        #expect(FilmEnd.of(durationSec: 6000, hasNext: false, autoPlay: true, queued: true) == .close)
    }

    @Test func whereItWasOpenedIsMeasuredOnce() {
        var w = SteadyWatch()
        w.began(at: 0, of: 1000, watched: nil)
        w.began(at: 500, of: nil, watched: nil)
        #expect(w.nearEnd == nil)
        w.began(at: 799, of: 1000, watched: nil)
        #expect(w.nearEnd == false)
        w.began(at: 990, of: 1000, watched: nil)
        w.anotherSource()
        #expect(w.nearEnd == false)
        w.another()
        w.began(at: 800, of: 1000, watched: 0.7)
        #expect(w.nearEnd == true)
        w.another()
        w.began(at: 850, of: 1000, watched: 0.9)
        #expect(w.nearEnd == false)
    }

    @Test func sleepIsAGapBetweenTicks() {
        var w = SteadyWatch()
        let ticks = [100.0, 100.25, 129, 159.1, 159.35, 4000, 4000.25]
        #expect(ticks.map { w.slept(now: $0) } == [false, false, false, true, false, true, false])
    }

    @Test func soundWithoutAPictureIsGivenAMoment() {
        var w = SteadyWatch()
        func dark(_ now: Double, picture: Bool = false, playing: Bool = true, peers: Bool = false) -> Bool { w.isDark(picture: picture, playing: playing, peers: peers, now: now) }
        #expect(!dark(0) && !dark(5.9) && dark(6.1))
        w.anotherSource()
        #expect(!dark(10) && !dark(15, playing: false) && !dark(17) && !dark(22) && dark(23.1))
        w.anotherSource()
        #expect(!dark(30, peers: true) && !dark(49, peers: true) && dark(50.1, peers: true))
        w.anotherSource()
        #expect(!dark(60, picture: true) && !dark(90) && !dark(200))
    }

    @Test func moreIsReadAheadOnceThePictureIsThere() {
        func value(_ o: [(String, String)], _ k: String) -> String? { o.last { $0.0 == k }?.1 }
        let gb: UInt64 = 1 << 30
        // autoBufferProfile's answers for 2, 8 and 64 GB, and for a Mac that doesn't say.
        for (memory, ahead, behind) in [(2 * gb, "192MiB", "64MiB"), (8 * gb, "384MiB", "128MiB"), (64 * gb, "768MiB", "256MiB"), (0, "192MiB", "64MiB")] {
            let o = StreamSetup.steady(highBitrate: false, memory: memory)
            #expect(value(o, "demuxer-max-bytes") == ahead && value(o, "demuxer-max-back-bytes") == behind)
            #expect(value(o, "cache-secs") == "300" && value(o, "demuxer-readahead-secs") == "300")
        }
        // The next film starts small again.
        let first = StreamSetup.options(.init(url: "https://a/"), memory: 8 * gb)
        #expect(Set(StreamSetup.steady(highBitrate: true).map(\.0)).isSubset(of: Set(first.map(\.0))))
        #expect(value(StreamSetup.options(.init(url: "https://a/", highBitrate: true), memory: 2 * gb), "demuxer-max-bytes") == "192MiB")
        func own(_ settings: JSON.Object) -> Bool { MpvTuning(settings: settings).ownsBuffer }
        #expect(!own([:]) && !own(["mpvBufferSize": "auto"]) && own(["mpvBufferSize": "large"]))
    }

    @Test func deadSourcesAreRememberedForHours() {
        let store = MemoryStore()
        let clock = Clock()
        let dead = DeadSources(store, now: { clock.now })
        func stream(_ hash: String? = nil, _ file: Double? = nil, url: String? = nil) -> AddonStream {
            var s = AddonStream(addonId: "a", addonName: "A")
            s.infoHash = hash; s.fileIdx = file; s.url = url
            return s
        }
        dead.mark(stream(url: "https://a/secret"), reason: "stub_30s")
        dead.mark(stream("ABC", 3), reason: "load-failed")
        dead.mark(stream("DEF"), reason: "load-failed", for: 1000)
        #expect(store.string(DeadSources.key)?.contains("secret") == false)
        #expect(dead.list.has(stream(url: "https://a/secret")) && !dead.list.has(stream(url: "https://a/other")))
        #expect(dead.list.has(stream("abc", 3)) && !dead.list.has(stream("abc", 4)))
        // The whole torrent is dead, whichever file.
        #expect(dead.list.has(stream("def", 7)))
        clock.now = 1001
        #expect(!dead.list.has(stream("def", 7)))
        clock.now = 4 * 3_600_000
        #expect(dead.list.has(stream("abc", 3)))
        dead.clear(stream("abc", 3))
        #expect(!dead.list.has(stream("abc", 3)))
        clock.now += 1
        #expect(!dead.list.has(stream(url: "https://a/secret")))
    }

    private final class Clock: @unchecked Sendable { var now = 0 }
}
