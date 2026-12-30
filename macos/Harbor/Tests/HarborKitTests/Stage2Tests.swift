import Foundation
import Testing
@testable import HarborKit

// What the first watchable app added to HarborKit: PINs on this Mac, a profile's own progress,
// ranked sources, the service address and the defaults store.

struct PinStoreTests {
    @Test func setCheckClearAndTakeNewer() {
        let clock = TestClock(1_000)
        let pins = PinStore(store: MemoryStore(), now: clock.read)
        #expect(!pins.has("p"))
        let set = pins.set("p", "1234")
        #expect(pins.has("p") && pins.check("p", "1234") && !pins.check("p", "0000"))
        #expect(set.hash == pinHash("1234") && set.t == 1_000)
        // A second change in the same millisecond still moves the stamp on.
        #expect(pins.clear("p").t == 1_001)
        #expect(!pins.has("p"))
        pins.take("p", SharedPin(t: 900, hash: pinHash("9999")))
        #expect(!pins.has("p"))
        pins.take("p", SharedPin(t: 2_000, hash: pinHash("9999")))
        #expect(pins.check("p", "9999"))
    }

    @Test func fiveFreeTriesThenADoublingWait() {
        let clock = TestClock(0)
        let guardian = PinGuard(store: MemoryStore(), now: clock.read)
        for _ in 0..<4 { #expect(!guardian.guarded("p") { false }) }
        #expect(guardian.waitMs("p") == 0)
        #expect(!guardian.guarded("p") { false })
        #expect(guardian.waitMs("p") == 30_000)
        // While waiting even the right PIN is refused, and not counted.
        #expect(!guardian.guarded("p") { true })
        clock.advance(30_000)
        #expect(!guardian.guarded("p") { false })
        #expect(guardian.waitMs("p") == 60_000)
        clock.advance(60_000)
        #expect(guardian.guarded("p") { true })
        #expect(guardian.waitMs("p") == 0)
        // The parent PIN counts apart.
        #expect(guardian.waitMs("p", parent: true) == 0)
    }

    @Test func aClockSetBackDoesNotWaitForDays() {
        let clock = TestClock(10 * 86_400_000)
        let store = MemoryStore()
        let guardian = PinGuard(store: store, now: clock.read)
        for _ in 0..<6 { _ = guardian.guarded("p") { false } }
        let far = TestClock(0)
        #expect(PinGuard(store: store, now: far.read).waitMs("p") == 15 * 60_000)
    }
}

struct OwnProgressTests {
    @Test func anEpisodeWritesTheMacsEntryAndResumeKey() {
        let p = OwnProgress.make(id: "tt1", type: "series", name: "Show", poster: "https://p", videoId: "tt1:2:5",
                                 offsetMs: 600_000, durationMs: 3_000_000, point: nil, now: 42)
        #expect(p.cw == ["id": "tt1", "type": "series", "name": "Show", "poster": "https://p", "source": "library",
                         "season": 2, "episode": 5, "videoId": "tt1:2:5", "positionMs": 600_000, "durationMs": 3_000_000, "t": 42])
        #expect(p.resumeKey == "tt1|s2e5" && p.resume == ["ms": 600_000, "t": 42])
        #expect(!p.watched && !p.done && !p.finishedMovie)
        #expect(p.item(now: 42).state?.videoId == "tt1:2:5")
    }

    @Test func aFilmPastItsEndIsWatchedAndLeavesContinueWatching() {
        let p = OwnProgress.make(id: "tt9", type: "movie", name: "Film", poster: nil, videoId: "tt9",
                                 offsetMs: 5_800_000, durationMs: 6_000_000, point: nil, now: 1)
        #expect(p.cw["videoId"] == nil && p.cw["season"] == nil && p.cw["poster"] == nil)
        #expect(p.resumeKey == "tt9" && p.finishedMovie && p.done && p.watched)
    }

    @Test func anAnimeIdTakesItsEpisodeAsSeasonOne() {
        let p = OwnProgress.make(id: "kitsu:7", type: "series", name: "A", poster: nil, videoId: "kitsu:7:3",
                                 offsetMs: 900_000, durationMs: 1_200_000, point: nil, now: 1)
        #expect(p.season == 1 && p.episode == 3 && p.resumeKey == "kitsu:7|s1e3" && p.watched)
    }

    @Test func ownMarksWinOverTheCloudAndAPlacePastThePoint() {
        let videos = [Video(id: "tt1:1:1", season: 1, episode: 1), Video(id: "tt1:1:2", season: 1, episode: 2), Video(id: "tt1:1:3", season: 1, episode: 3)]
        let marks = WatchedMarks(episodes: ["tt1|1|1"], unwatched: ["tt1|1|2"], movies: [])
        let place = LibItem(id: "tt1", type: "series", state: LibState(timeOffset: 950, duration: 1_000, videoId: "tt1:1:3"))
        #expect(episodesWatched(ids: ["tt1"], cloud: nil, videos: videos, marks: marks, place: place, point: 0.9) == ["1:1", "1:3"])
        // Without a chosen point a place says nothing.
        #expect(episodesWatched(ids: ["tt1"], cloud: nil, videos: videos, marks: marks, place: place, point: nil) == ["1:1"])
        #expect(alreadyMarked(marks, id: "tt1", season: 1, episode: 1) && !alreadyMarked(marks, id: "tt1", season: 1, episode: 2))
        #expect(ownFilmWatched(ids: ["tt5"], marks: WatchedMarks(episodes: [], unwatched: [], movies: ["tt5"]), place: nil, point: nil))
    }
}

struct RankedSourcesTests {
    let addon = Addon(base: "https://a.example.invalid", name: "A", resources: [.init(name: "stream", types: nil, prefixes: ["tt"])], id: "a.addon")

    @Test func eachStreamCarriesItsAddonAndPlace() {
        let body = try! JSON(parsing: #"{"streams":[{"name":"A\n1080p","url":"https://x/1"},"junk",{"infoHash":"abc"}]}"#)
        let list = RankedSources.read(body, addon: addon)
        #expect(list.count == 2)
        #expect(list[0].addonId == "a.addon" && list[0].addonName == "A" && list[0].addonUrl == "https://a.example.invalid" && list[0].addonReturnIdx == 0)
        #expect(RankedSources.playable(list[0]) && !RankedSources.playable(list[1]))
    }

    @Test func rankingPutsTheBetterFileFirstAndDropsTorrents() async {
        let http = StubHTTP { _ in HTTPResponse(200, #"{"streams":[{"name":"A","title":"Film.2020.720p.WEB-DL.x264","url":"https://x/720"},{"name":"A","title":"Film.2020.1080p.WEB-DL.x265","url":"https://x/1080"},{"infoHash":"abc","title":"Film.2020.2160p"}]}"#) }
        let streams = await AddonClient(http: http).addonStreams([addon], type: "movie", id: "tt1")
        #expect(streams.count == 3)
        let ranked = RankedSources.rank(streams, type: "movie", clock: StreamClock(now: Date(timeIntervalSince1970: 1_700_000_000), year: 2023, timeZone: .gmt))
        #expect(ranked.map { $0.parsed.stream.url } == ["https://x/1080", "https://x/720"])
        #expect(http.sent.map(\.url) == ["https://a.example.invalid/stream/movie/tt1.json"])
    }

    @Test func theManifestIdIsKept() {
        let a = Stremio.addonOf(["transportUrl": "https://c.example.invalid/manifest.json", "manifest": ["id": "com.c", "name": "C", "resources": ["stream"]]])
        #expect(a?.id == "com.c" && a?.base == "https://c.example.invalid")
    }
}

struct ChapterSkipTests {
    @Test func titledChaptersFromMpvNameTheIntro() {
        let skips = Chapters.skips([Chapter(0, "Cold open"), Chapter(30_000, "Opening titles"), Chapter(70_000, "The harbour at night")], durationMs: 300_000)
        #expect(skips.titled.segments == [SkipSegment(.intro, 30_000, 70_000)])
    }
}

struct EnvironmentTests {
    @Test func theServiceIsProductionUnlessAValidAddressIsGiven() {
        #expect(HarborEnvironment.serviceURL([:]) == harborService)
        #expect(HarborEnvironment.serviceURL(["HARBOR_SERVICE_URL": "http://127.0.0.1:8791/"]) == "http://127.0.0.1:8791")
        #expect(HarborEnvironment.serviceURL(["HARBOR_SERVICE_URL": "ftp://x"]) == harborService)
        #expect(HarborEnvironment.serviceURL(["HARBOR_SERVICE_URL": "  "]) == harborService)
    }

    /// Whatever the run was started with.
    @Test func aTestNeverReachesTheDeployedService() {
        #expect(HarborEnvironment.serviceURL() != harborService)
        #expect(HarborEnvironment.titlesURL() != harborTitles)
        #expect(HarborEnvironment.relayURL() != nil)
    }

    @Test func aReleasedAppReadsNoSwitches() {
        let set = ["HARBOR_DEV_OUTSIDE": "http://x", "HARBOR_SERVICE_URL": "http://x", "HOME": "/Users/a"]
        #expect(HarborEnvironment.withoutSwitches(set) == ["HOME": "/Users/a"])
    }

    @Test func defaultsStoreKeepsItsOwnKeys() {
        // One name, always the same: the system keeps an empty file for each.
        let suite = "app.harbor.tests"
        let d = UserDefaults(suiteName: suite)!
        defer { d.removePersistentDomain(forName: suite) }
        let s = DefaultsStore(d)
        s.set("v", for: "k")
        d.set("x", forKey: "other")
        #expect(s.string("k") == "v" && s.keys == ["k"])
        s.remove("k")
        #expect(s.string("k") == nil)
    }
}

struct PlayerPrefsTests {
    @Test func theMacsDefaultsAndItsChoices() {
        #expect(PlayerPrefs(settings: nil) == PlayerPrefs())
        let p = PlayerPrefs(settings: ["seekBackStepSec": 5, "seekForwardStepSec": 30, "autoPlayNextEpisode": false,
                                       "nextEpisodeLeadSec": 0, "defaultPlaybackSpeed": 9, "volumeBoostMax": 4])
        #expect(p.seekBackSec == 5 && p.seekForwardSec == 30 && !p.autoPlayNext && p.nextEpisodeLeadSec == 0)
        // Out of range is the default.
        #expect(p.defaultSpeed == 1 && p.volumeBoostMax == 4)
    }
}

struct SkipLookUpTests {
    @Test func theFilesOwnChaptersStayWhenOtherSourcesAnswerLater() async {
        let own = Chapters.skips([Chapter(0, "Cold open"), Chapter(30_000, "Opening titles"), Chapter(70_000, "The harbour at night")], durationMs: 300_000)
        var seen: [[SkipSegment]] = []
        for await merged in lookUp(key: "t", cache: SkipCache(), durationMs: 300_000, asks: { [
            .chapters: { own.titled },
            .chapterShapes: { own.shaped },
            .skipDb: { try await Task.sleep(for: .milliseconds(50)); return SourceAnswer([SkipSegment(.recap, 4_000, 93_000)]) },
        ] }) { seen.append(merged) }
        #expect(seen.last == [SkipSegment(.intro, 30_000, 70_000)])
    }
}

struct SubtitleLookTests {
    @Test func sitsAtTheMarginAndAboveTheControls() {
        let look = SubtitleLook()
        #expect(look.position(coverShare: 0, area: nil, styled: false) == 88)
        #expect(look.position(coverShare: 0, area: nil, styled: true) == 100)
        // A fifth of the window covered: its lower edge is 21% up, less mpv's own margin.
        let lifted = look.position(coverShare: 0.2, area: nil, styled: false)
        #expect(abs(lifted - 80.34) < 0.01)
        // Bars as tall as the controls: nothing to clear.
        let bars = SubtitleLook.Area(height: 1000, top: 200, bottom: 200)
        #expect(look.position(coverShare: 0.2, area: bars, styled: true) == 100)
    }

    @Test func staysInsideThePictureUnlessItsOwnLayoutIsPutAside() {
        #expect(!SubtitleLook().usesBars(track: "subrip"))
        #expect(SubtitleLook(settings: ["subAssOverride": "force"]).usesBars(track: "ass"))
        #expect(!SubtitleLook(settings: ["subAssOverride": "no"]).usesBars(track: "ass"))
        #expect(!SubtitleLook(settings: ["subAssOverride": "font"]).usesBars(track: "ssa"))
    }

    @Test func readsTheProfilesChoices() {
        let look = SubtitleLook(settings: ["subFontSize": 48, "subStyle": "box", "subBoxOpacity": 0.5, "subLiftAboveControls": false])
        let props = Dictionary(uniqueKeysWithValues: look.properties)
        #expect(props["sub-scale"] == "1.50")
        #expect(look.scale(by: 0.5) == "0.75")
        #expect(props["sub-shadow-color"] == "#80000000")
        #expect(props["sub-border-style"] == "background-box")
        #expect(look.position(coverShare: 0.3, area: nil, styled: false) == 88)
    }
}
