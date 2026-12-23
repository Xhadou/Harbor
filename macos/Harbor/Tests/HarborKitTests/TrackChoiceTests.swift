import Foundation
import Testing
@testable import HarborKit

struct TrackChoiceTests {
    private func t(_ n: Int, _ lang: String?, _ title: String? = nil, codec: String? = "aac", channels: Int? = 2, outside: Bool = false, first: Bool = false, forced: Bool = false) -> TrackFacts {
        TrackFacts(number: n, lang: lang, title: title, codec: codec, channels: channels, external: outside, isDefault: first, forced: forced)
    }

    @Test func aLanguageIsFoundInTheTitleWhereTheTagIsMissing() {
        #expect(TrackChoice.lang(t(1, nil, "French (Canada) - AC3 5.1")) == "fr")
        #expect(TrackChoice.lang(t(1, "und", "Hindi | DDP 5.1")) == "hi")
        #expect(TrackChoice.lang(t(1, "eng", "French")) == "en")
        #expect(TrackChoice.lang(t(1, nil, "Director's commentary")) == "")
        #expect(TrackChoice.audio([t(1, "eng"), t(2, nil, "Tamil: AAC")], langs: ["ta", "en"])?.number == 2)
    }

    @Test func theFilesDefaultGoesFirstAmongOneLanguage() {
        let tracks = [t(1, "eng", "SDH"), t(2, "eng", "English", first: true), t(3, "fre", first: true)]
        #expect(TrackChoice.subtitle(tracks, langs: ["en"])?.number == 2)
        #expect(TrackChoice.subtitle(tracks, langs: ["fr", "en"])?.number == 3)
        #expect(TrackChoice.subtitle([t(1, "eng"), t(2, "eng")], langs: ["en"])?.number == 1)
        #expect(TrackChoice.subtitle(tracks, langs: ["de"]) == nil)
    }

    @Test func aForcedOneIsKnownByItsNameToo() {
        let tracks = [t(1, "eng", "English (Forced)", first: true), t(2, "eng")]
        #expect(TrackChoice.subtitle(tracks, langs: ["en"])?.number == 2)
        #expect(TrackChoice.forced(tracks, langs: ["en"])?.number == 1)
    }

    @Test func aNearLanguageIsBetterThanTheNextOne() {
        #expect(TrackChoice.audio([t(1, "eng"), t(2, "por")], langs: ["pt-BR", "en"])?.number == 2)
        #expect(TrackChoice.audio([t(1, "por"), t(2, "pt-BR")], langs: ["pt-BR"])?.number == 2)
    }

    @Test func whatIsFoundOnlineReplacesOnlyWhatFitsLess() {
        let own = t(1, "eng"), second = t(1, "fre"), langs = ["en", "fr"]
        func r(_ l: String, _ sure: Int, _ now: TrackFacts?, aligned: Bool = false, ownFirst: Bool = false) -> Bool {
            TrackChoice.replaces(l, sure: sure, aligned: aligned, now: now, langs: langs, ownFirst: ownFirst)
        }
        #expect(r("en", 2, nil))
        // Only the second language is inside.
        #expect(r("en", 2, second))
        #expect(r("en", 2, second, ownFirst: true))
        #expect(!r("fr", 5, own))
        #expect(!r("en", 3, own))
        #expect(r("en", 4, own))
        #expect(r("en", 2, own, aligned: true))
        #expect(!r("en", 5, own, aligned: true, ownFirst: true))
        #expect(!r("en", 5, t(1, "eng", outside: true), aligned: true))
    }

    @Test func theVerySoundComesBack() {
        let tracks = [t(1, "jpn", "Stereo"), t(2, "eng", "Main", codec: "ac3", channels: 6), t(3, "eng", "Commentary")]
        #expect(KeptAudio(tracks[2]).find(in: tracks)?.number == 3)
        // Another file, in which it stands elsewhere.
        #expect(KeptAudio(t(7, "ENG", "commentary ")).find(in: tracks)?.number == 3)
        #expect(KeptAudio(t(1, "eng", "Descriptive")).find(in: tracks) == nil)
        let twins = [t(1, "eng"), t(2, "eng")]
        #expect(KeptAudio(twins[1]).find(in: twins)?.number == 2)
        #expect(KeptAudio(t(5, "eng")).find(in: twins) == nil)
    }

    @Test func aSubtitleOfTheFilmsOwnIsFoundAgain() {
        let tracks = [t(1, "eng", "Full"), t(2, "eng", "Signs"), t(3, "spa", outside: true)]
        #expect(TrackChoice.again(tracks, number: 2, lang: "en", title: "Signs")?.number == 2)
        #expect(TrackChoice.again(tracks, number: 9, lang: "en", title: "Signs")?.number == 2)
        #expect(TrackChoice.again(tracks, number: 9, lang: "en", title: "Other")?.number == 1)
        #expect(TrackChoice.again(tracks, number: 3, lang: "es", title: nil) == nil)
    }

    @Test func aFilmKeepsWhatWasSetForItsFile() {
        let store = MemoryStore(), m = FilmTrackMemory(store, now: { 1 })
        let audio = KeptAudio(t(2, "eng", "Main", codec: "ac3", channels: 6))
        m.change(profile: "a", film: "tt1||", file: "torrent:x:0") { $0.audio = audio }
        m.change(profile: "a", film: "tt1||", file: "torrent:x:0") { $0.audioDelay = 0.25; $0.rate = 25; $0.rateOf = "Synced" }
        #expect(m.get(profile: "a", film: "tt1||", file: "torrent:x:0") == FilmTracks(audio: audio, audioDelay: 0.25, rate: 25, rateOf: "Synced"))
        #expect(m.get(profile: "b", film: "tt1||", file: "torrent:x:0") == nil)
        // Another release is timed otherwise.
        #expect(m.get(profile: "a", film: "tt1||", file: "torrent:y:0") == nil)
        m.change(profile: "a", film: "tt1||", file: "torrent:x:0") { $0 = FilmTracks() }
        #expect(m.get(profile: "a", film: "tt1||", file: "torrent:x:0") == nil)
    }

    @Test func theOldestFilmsGoFirst() {
        let store = MemoryStore(), clock = Counter()
        let m = FilmTrackMemory(store, now: { clock.next() })
        for i in 0..<(FilmTrackMemory.limit + 5) { m.change(profile: "a", film: "f\(i)", file: "x") { $0.audioDelay = 1 } }
        #expect(m.get(profile: "a", film: "f4", file: "x") == nil)
        #expect(m.get(profile: "a", film: "f5", file: "x") != nil)
    }
    private final class Counter: @unchecked Sendable { private var n = 0; func next() -> Int { n += 1; return n } }

    @Test func subtitlesMovedForAShowStayMoved() {
        let m = TrackMemory(MemoryStore(), now: { 1 })
        m.put(profile: "a", show: "tt1") { var s = $0; s.delay = -0.4; s.delayOutside = true; return s }
        let kept = m.get(profile: "a", show: "tt1")
        #expect(kept?.delay(outside: true) == -0.4)
        #expect(kept?.delay(outside: false) == 0)
        m.put(profile: "a", show: "tt1") { var s = $0; s.delay = 0; return s }
        #expect(m.get(profile: "a", show: "tt1")?.delay(outside: true) == 0)
        #expect(ShowTracks(delay: 500, delayOutside: true).delay(outside: true) == 0)
        // Kept before it was known which kind it was for.
        #expect(ShowTracks(delay: 2).delay(outside: true) == 2)
        #expect(ShowTracks(delay: 2).delay(outside: false) == 0)
    }

    @Test func notesForTheHardOfHearingStayWhereTheyCantBeTold() {
        let look = SubtitleLook(settings: ["subHideSdh": true])
        #expect(look.hidesNotes(lang: "eng", forced: false))
        #expect(look.hidesNotes(lang: nil, forced: false))
        #expect(!look.hidesNotes(lang: "eng", forced: true))
        for l in ["ara", "ja", "zh-TW", "rus", "Hindi"] { #expect(!look.hidesNotes(lang: l, forced: false), "\(l)") }
        #expect(!SubtitleLook(settings: nil).hidesNotes(lang: "eng", forced: false))
    }
}

struct SubtitlePreflightTests {
    private let cues = (0..<10).map { SubCue(start: Double($0) * 5, end: Double($0) * 5 + 2, text: "a") }
    private func q(_ n: Double, _ c: Double = 0.8, _ z: Double = 6) -> SubtitlePreflight.Quality { .init(ncc: n, coverage: c, z: z) }

    @Test func whatTheSoundSaysOfOne() {
        func t(_ m: SubtitlePreflight.Measure?) -> SubtitlePreflight.Timing { SubtitlePreflight.timing(m, cues: cues, duration: 3000) }
        #expect(t(.init(asIs: q(0.8))) == .aligned)
        #expect(t(.init(asIs: q(0.3), best: q(0.7), offset: 3, ratio: 1)) == .shifted)
        #expect(t(.init(asIs: q(0.3), best: q(0.7), offset: 3, ratio: 1.04)) == .drifting)
        #expect(t(.init(asIs: q(0.3), best: q(0.35), offset: 3, ratio: 1)) == .otherCut)
        #expect(t(.init(asIs: q(0.3))) == .otherCut)
        #expect(t(nil) == .unknown)
        #expect(t(.init(asIs: q(.nan))) == .unknown)
    }

    @Test func brokenTimesAreNeverShown() {
        var broken = cues
        broken[4].start = 1
        #expect(SubtitlePreflight.timing(.init(asIs: q(0.9)), cues: broken, duration: 3000) == .invalid)
        #expect(SubtitlePreflight.timing(.init(asIs: q(0.9)), cues: [SubCue(start: 0, end: 90_000, text: "a")] + cues, duration: 3000) == .invalid)
        #expect(SubtitlePreflight.timing(.init(asIs: q(0.9)), cues: Array(cues.prefix(3)), duration: 3000) == .unknown)
    }

    @Test func theOneThatFitsGoesFirst() {
        #expect(SubtitlePreflight.pick([.unknown, .otherCut, .aligned]) == 2)
        #expect(SubtitlePreflight.pick([.otherCut, .shifted, .unknown]) == 1)
        #expect(SubtitlePreflight.pick([.otherCut, .invalid]) == nil)
        #expect(SubtitlePreflight.pick([]) == nil)
    }
}

struct AnimeNumbersTests {
    private func page(_ s: String) -> JSON.Object { try! JSON(parsing: s).object! }

    @Test func aCourGoesBySeasonAndEpisode() {
        let p = page(#"{"mappings":{"imdb_id":"tt5607616"},"episodes":{"1":{"seasonNumber":2,"episodeNumber":14},"2":{"seasonNumber":2,"episodeNumber":15},"S1":{"episodeNumber":1}}}"#)
        #expect(AnimeNumbers.read(p, episode: 2) == AnimeNumbers(imdb: "tt5607616", season: 2, episode: 15))
        #expect(AnimeNumbers.read(p, episode: 9) == AnimeNumbers(imdb: "tt5607616"))
    }

    @Test func aLongRunIsCountedThrough() {
        let p = page(#"{"mappings":{"imdb_id":"tt0388629"},"episodes":{"1":{"seasonNumber":1,"episodeNumber":1},"1000":{"seasonNumber":21,"episodeNumber":109}}}"#)
        #expect(AnimeNumbers.read(p, episode: 1000) == AnimeNumbers(imdb: "tt0388629", season: nil, episode: 1000))
    }

    @Test func onlyAnEntryOfAnAnimeSiteIsLookedUp() async {
        #expect(AnimeNumbers.entry("kitsu:7442:5")?.number == 7442)
        #expect(AnimeNumbers.entry("tt0388629:21:5") == nil)
        #expect(await AnimeNumberBook().find("tt1:1:1", episode: 1, http: URLSessionHTTP()) == nil)
    }
}
