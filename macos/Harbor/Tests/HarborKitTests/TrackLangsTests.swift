import Foundation
import Testing
@testable import HarborKit

struct LangKeyTests {
    @Test func everySpellingOfALanguageAgrees() {
        for c in ["eng", "en", "en-US", "EN_gb", "English"] { #expect(langKey(c) == "en", "\(c)") }
    }

    @Test func bibliographicCodesMatchTheirTwins() {
        #expect(langKey("fre") == "fr")
        #expect(langKey("fra") == "fr")
        #expect(langKey("ger") == "de")
        #expect(langKey("chi") == "zh")
    }

    @Test func brazilianPortugueseStaysApart() {
        #expect(langKey("pob") == "pt-BR")
        #expect(langKey("pt-BR") == "pt-BR")
        #expect(langKey("por") == "pt")
    }

    @Test func traditionalChineseStaysApart() {
        #expect(langKey("zht") == "zh-TW")
        #expect(langKey("zh-Hant") == "zh-TW")
        #expect(langKey("chi") == "zh")
        #expect(langName("zh-TW") == "Chinese (Traditional)")
    }

    @Test func missingLanguageIsUnknown() {
        #expect(langKey(nil) == "und")
        #expect(langKey("") == "und")
        #expect(langKey("und") == "und")
    }

    @Test func everyBibliographicTwinAgreesWithItsTerminologyCode() {
        let pairs = [("fre", "fra"), ("ger", "deu"), ("chi", "zho"), ("dut", "nld"), ("gre", "ell"), ("per", "fas"), ("rum", "ron"),
                     ("cze", "ces"), ("slo", "slk"), ("alb", "sqi"), ("arm", "hye"), ("baq", "eus"), ("bur", "mya"), ("geo", "kat"),
                     ("ice", "isl"), ("mac", "mkd"), ("mao", "mri"), ("may", "msa"), ("wel", "cym"), ("tib", "bod")]
        for (b, t) in pairs {
            #expect(langKey(b) == langKey(t), "\(b)")
            #expect(langKey(t).count == 2, "\(t)")
        }
    }

    @Test func namesAndUnknownThings() {
        #expect(langKey("Japanese") == "ja")
        #expect(langKey(" FRENCH ") == "fr")
        #expect(langKey("Portuguese (Brazil)") == "pt-BR")
        #expect(langKey("xyz") == "xyz")
        #expect(langKey("Klingonese") == "klingonese")
        #expect(langKey("und-x") == "und")
    }

    @Test func nameInTheViewersLanguage() {
        let english = Locale(identifier: "en_US")
        #expect(langName("en", in: english) == "English")
        #expect(langName("ja", in: english) == "Japanese")
        #expect(langName("und", in: english) == "Unknown language")
        #expect(langName("pt-BR", in: english) == "Portuguese (Brazil)")
        #expect(langName("zzz", in: english) == "ZZZ")
        #expect(langName("", in: english) == "")
    }

    @Test func theDevicesLanguageComesFirstThenEnglish() {
        #expect(preferredLangs(deviceLanguage: "de") == ["de", "en"])
        #expect(preferredLangs(deviceLanguage: "en") == ["en"])
        #expect(TrackDefaults.fallback(deviceLanguage: "fr") == TrackDefaults(subLangs: ["fr", "en"], audioLangs: ["fr", "en"], subsOff: false))
    }
}

struct TrackPlanTests {
    private func settings(_ json: String) -> TrackDefaults { TrackDefaults.from(try! JSON(parsing: json).object) }

    @Test func macNamesBecomeLanguageKeys() {
        let d = settings(#"{"preferredSubLangs":["English","Portuguese (Brazil)"],"preferredAudioLangs":["Japanese","English"]}"#)
        #expect(d.subLangs == ["en", "pt-BR"])
        #expect(d.audioLangs == ["ja", "en"])
        #expect(!d.subsOff)
    }

    @Test func missingListsFallBackLikeTheMac() {
        let d = settings(#"{"preferredLanguages":["French"],"subtitlesOffByDefault":true}"#)
        #expect(d.subLangs == ["fr"])
        #expect(d.audioLangs == ["fr"])
        #expect(d.subsOff)
        #expect(settings("{}").subLangs == ["en"])
    }

    @Test func japaneseIsDroppedUnlessAnime() {
        let d = TrackDefaults(subLangs: ["ja", "en"], audioLangs: ["ja", "en"], subsOff: false)
        #expect(trackPlan(d, show: nil, anime: false).audio == ["en"])
        #expect(trackPlan(d, show: nil, anime: true).audio == ["ja", "en"])
        // Nothing else left: Japanese stays.
        #expect(trackPlan(TrackDefaults(subLangs: ["ja"], audioLangs: ["ja"], subsOff: false), show: nil, anime: false).text == ["ja"])
    }

    @Test func originalIsTheTitlesLanguage() {
        let d = TrackDefaults(subLangs: ["en"], audioLangs: [originalLanguage, "en"], subsOff: false)
        #expect(trackPlan(d, show: nil, anime: true).audio == ["ja", "en"])
        #expect(trackPlan(d, show: nil, anime: false, original: "ko").audio == ["ko", "en"])
        #expect(trackPlan(d, show: nil, anime: false).audio == ["en"])
    }

    @Test func theShowsChoiceComesFirst() {
        let d = TrackDefaults(subLangs: ["en", "fr"], audioLangs: ["en"], subsOff: false)
        let plan = trackPlan(d, show: ShowTracks(text: "fr", audio: "ja"), anime: true)
        #expect(plan.text == ["fr", "en"])
        #expect(plan.audio == ["ja", "en"])
        #expect(!plan.textOff)
    }

    @Test func offForTheShowOrByDefault() {
        let on = TrackDefaults(subLangs: ["en"], audioLangs: ["en"], subsOff: false)
        var off = on
        off.subsOff = true
        #expect(trackPlan(on, show: ShowTracks(text: offKey), anime: false).textOff)
        #expect(trackPlan(off, show: nil, anime: false).textOff)
        // Turned on for this show overrides "off by default".
        #expect(!trackPlan(off, show: ShowTracks(text: "en"), anime: false).textOff)
    }

    @Test func animeByIdOrGenre() {
        #expect(isAnime(id: "kitsu:123", genres: []))
        #expect(isAnime(id: "tt1", genres: ["Action", "Anime"]))
        #expect(!isAnime(id: "tt1", genres: ["Animation"]))
        #expect(isAnime(id: "mal:9", genres: []))
    }

    @Test func theShowsChoicesAreRememberedPerProfile() {
        nonisolated(unsafe) var clock = 0
        let memory = TrackMemory(MemoryStore()) { clock += 1; return clock }
        memory.put(profile: "p", show: "tt1") { ShowTracks(text: "fr", audio: $0.audio) }
        memory.put(profile: "p", show: "tt1") { ShowTracks(text: $0.text, audio: "ja") }
        #expect(memory.get(profile: "p", show: "tt1") == ShowTracks(text: "fr", audio: "ja"))
        #expect(memory.get(profile: "q", show: "tt1") == nil)
    }

    @Test func onlyTheNewestTwoHundredShowsAreKept() {
        nonisolated(unsafe) var clock = 0
        let memory = TrackMemory(MemoryStore()) { clock += 1; return clock }
        for i in 0..<205 { memory.put(profile: "p", show: "s\(i)") { _ in ShowTracks(text: "en") } }
        #expect(memory.get(profile: "p", show: "s4") == nil)
        #expect(memory.get(profile: "p", show: "s5") == ShowTracks(text: "en"))
    }
}
