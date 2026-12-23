import Testing
@testable import HarborKit

@Suite struct SubtitleRateTests {
    @Test func readsWhatWasTyped() {
        #expect(SubtitleRate.parse(" 25 ") == 25)
        #expect(SubtitleRate.parse("23,976") == 23.976)
        for s in ["", "abc", "0.5", "241", "inf", "-24"] { #expect(SubtitleRate.parse(s) == nil) }
        #expect(SubtitleRate.parse("240") == 240)
    }

    @Test func namesTheCommonRates() {
        #expect(SubtitleRate.text(24_000 / 1_001) == "23.976")
        #expect(SubtitleRate.text(23.976024) == "23.976")
        #expect(SubtitleRate.text(29.97003) == "29.97")
        #expect(SubtitleRate.text(25) == "25")
        #expect(SubtitleRate.text(100) == "100")
        #expect(SubtitleRate.text(24.5) == "24.5")
        #expect(SubtitleRate.text(nil) == "-")
        #expect(SubtitleRate.preset(24.01) == nil)
    }

    @Test func saysWhyItCant() {
        func why(_ t: Bool = true, _ p: Bool = false, _ s: Bool = false, _ y: Bool = false, _ f: Double? = 24) -> String? { SubtitleRate.refusal(hasTrack: t, pictures: p, second: s, synced: y, film: f) }
        #expect(why() == nil)
        #expect(why(false, true) == "Select a subtitle track first.")
        #expect(why(true, true, true)?.contains("text-based") == true)
        #expect(why(true, false, true, true)?.contains("secondary") == true)
        #expect(why(true, false, false, true)?.contains("Auto Sync") == true)
        #expect(why(true, false, false, false, nil) == "Video FPS is unavailable.")
        #expect(SubtitleRate.isPictures("hdmv_pgs_subtitle") && SubtitleRate.isPictures("dvd_subtitle") && !SubtitleRate.isPictures("subrip") && !SubtitleRate.isPictures(nil))
    }

    @Test func aSavedFileHasANameTheDiskTakes() {
        #expect(SubtitleFile.saveName("A/B: C?", ext: "SRT") == "A_B_ C_.srt")
        #expect(SubtitleFile.saveName("", ext: "") == "subtitle.srt")
        #expect(SubtitleFile.saveName(String(repeating: "x", count: 99), ext: "ass").count == 84)
    }
}
