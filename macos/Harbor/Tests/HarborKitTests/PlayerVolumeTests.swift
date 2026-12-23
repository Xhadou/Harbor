import Foundation
@testable import HarborKit
import Testing

struct PlayerVolumeTests {
    @Test func theVolumeIsThereAgain() {
        let store = MemoryStore()
        #expect(PlayerVolume(store, most: 200) == PlayerVolume(percent: 100, muted: false))
        PlayerVolume(percent: 35, muted: true).keep(in: store)
        #expect(PlayerVolume(store, most: 200) == PlayerVolume(percent: 35, muted: true))
        PlayerVolume(percent: 180).keep(in: store)
        // A profile that may not boost gets the most it may have.
        #expect(PlayerVolume(store, most: 100).percent == 100)
    }

    @Test func theReleasedAppsVolumeIsReadAndNonsenseIsNot() {
        #expect(PlayerVolume(MemoryStore([PlayerVolume.key: #"{"volume":0.4,"muted":false}"#]), most: 200).percent == 40)
        for bad in [#"{"volume":9}"#, #"{"volume":"loud"}"#, "x"] { #expect(PlayerVolume(MemoryStore([PlayerVolume.key: bad]), most: 200) == PlayerVolume()) }
    }

    /// tests/player-transport-utils.test.ts
    @Test func theSliderGoesThereAndBack() {
        let plain = VolumeScale(most: 200, boosted: false), boosted = VolumeScale(most: 200, boosted: true)
        #expect(plain.share(50) == 0.5 && plain.percent(at: 0.5) == 50)
        #expect(boosted.share(100) == VolumeScale.ordinary && boosted.share(200) == 1)
        #expect(boosted.percent(at: 1) == 200)
        for v in [20.0, 60, 130, 170] { #expect(abs(boosted.percent(at: boosted.share(v)) - v) < 1) }
        // It catches at 100 and at nothing.
        #expect(plain.percent(at: 0.96) == 100 && plain.percent(at: 0.02) == 0)
        #expect(VolumeScale(most: 100, boosted: true).boosted == false)
    }

    @Test func theBarWaitsForThePicture() {
        let now = Date(timeIntervalSince1970: 100), hold = SeekHold(target: 600, since: now)
        #expect(!hold.over(at: 20, now: now.addingTimeInterval(1)))
        #expect(hold.over(at: 600.4, now: now.addingTimeInterval(0.1)))
        #expect(hold.over(at: 20, now: now.addingTimeInterval(2.5)))
    }

    @Test func ownSpeedsAndSleepTimes() {
        #expect(OwnPresets.speed("1.35", to: []) == [1.35])
        #expect(OwnPresets.speed("1,1", to: [1.35]) == [1.35, 1.1])
        for bad in ["", "fast", "0.05", "9", "1.5", "1.35", "nan"] { #expect(OwnPresets.speed(bad, to: [1.35]) == nil) }
        #expect(OwnPresets.minutes("20", hours: false, to: []) == [20])
        #expect(OwnPresets.minutes("1.5", hours: true, to: [20]) == [20, 90])
        for bad in ["0", "20", "30", "5000"] { #expect(OwnPresets.minutes(bad, hours: false, to: [20]) == nil) }
        let extras = PlayerExtras(settings: ["customPlaybackSpeeds": [1.35, 9], "customSleepMinutes": [20, 0]])
        #expect(extras.allSpeeds.contains(1.35) && !extras.allSpeeds.contains(9))
        #expect(extras.allSleepMinutes.first == 15 && extras.allSleepMinutes[1] == 20 && extras.sleepMinutes == [20])
    }

    @Test func theSleepTimerInAFewLetters() {
        let now = Date(timeIntervalSince1970: 0)
        #expect(SleepTimer.at(now.addingTimeInterval(125), minutes: 15).short(now) == "2:05")
        #expect(SleepTimer.off.short(now) == nil)
        #expect(SleepTimer.episodes(2).short(now) != SleepTimer.episodes(1).short(now))
        #expect(SleepTimer.label(minutes: 90) != SleepTimer.label(minutes: 60))
    }

    @Test func aTitlesSpeedIsRememberedBesideItsLanguages() {
        let memory = TrackMemory(MemoryStore())
        memory.put(profile: "p", show: "tt1") { _ in ShowTracks(text: "fr") }
        memory.put(profile: "p", show: "tt1") { var t = $0; t.speed = 1.35; return t }
        #expect(memory.get(profile: "p", show: "tt1") == ShowTracks(text: "fr", speed: 1.35))
    }

    @Test func whatCanBeDroppedOnTheFilm() {
        #expect(isSubtitleFile("The Martian.EN.SRT") && isSubtitleFile("a.ass"))
        #expect(!isSubtitleFile("film.mkv") && !isSubtitleFile("srt"))
    }
}
