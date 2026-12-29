import Foundation
@testable import HarborKit
import Testing

@Suite struct TrailerRulesTests {
    @Test func skipsTheRatingsCardOnlyWhenThereIsTime() {
        #expect(TrailerRules.start(duration: 120) == 7)
        #expect(TrailerRules.start(duration: 27) == 0)
    }

    @Test func picksIds() {
        #expect(TrailerRules.merge(["a", " b "], ["", "a", "c"]) == ["a", "b", "c"])
        #expect(TrailerRules.ids([Clip(ytId: "1", name: "", kind: "Trailer"), Clip(ytId: "2", name: "", kind: "Bloopers"), Clip(ytId: "3", name: "", kind: "Clip")]) == ["1", "3"])
        #expect(TrailerRules.quality("auto") == "720p")
        #expect(TrailerRules.quality("best") == "best")
    }

    @Test func anAddressIsDroppedBeforeItEnds() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        #expect(TrailerRules.expiry(["https://x/v?a=1"], now: now) == now.addingTimeInterval(1800))
        #expect(TrailerRules.expiry(["https://x/v?expire=1000600", "https://x/a?expire=1000900"], now: now) == now.addingTimeInterval(570))
        #expect(TrailerRules.expiry(["https://x/v?expire=999000"], now: now) == now.addingTimeInterval(30))
    }

    @Test func optionsKeepAddressesWhole() {
        let o = TrailerRules.options(start: 7, audio: "https://x/a,b", headers: ["User-Agent": "A, B"], loop: false)
        #expect(o == "start=7.0,loop-file=no,audio-file=%13%https://x/a,b,http-header-fields=%17%User-Agent: A\\, B")
    }

    @Test func soundFollowsTheSettingUntilItIsPressed() {
        let sound = HeroSound(MemoryStore())
        sound.follow(setting: false)
        #expect(sound.muted)
        sound.set(muted: false)
        sound.follow(setting: false)
        #expect(!sound.muted)
        sound.follow(setting: true)
        #expect(!sound.muted)
        sound.follow(setting: false)
        #expect(sound.muted)
    }
}
