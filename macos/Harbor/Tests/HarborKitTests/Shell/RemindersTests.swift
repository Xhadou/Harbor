import Foundation
import Testing
@testable import HarborKit

struct RemindersTests {
    private let now = isoMs("2026-12-20T12:00:00.000Z"), hour = 3_600_000
    private func out(_ s: Int, _ e: Int, _ hoursAgo: Int) -> Video { Video(id: "t:\(s):\(e)", season: s, episode: e, released: isoOf(now - hoursAgo * hour)) }
    private func reminder(_ change: (inout Reminder) -> Void = { _ in }) -> Reminder {
        var r = Reminder(id: "tt1", name: "Show", now: now - 240 * hour)
        change(&r)
        return r
    }

    @Test func theFirstLookOnlyNotesWhatIsOut() {
        var r = reminder()
        #expect(r.look(at: [out(1, 1, 50), out(1, 2, 2), out(1, 3, -20)], now: now) == nil)
        #expect(r.seenKeys == ["1x1", "1x2"])
    }

    @Test func aNewEpisodeIsToldOnce() {
        var r = reminder { $0.seenKeys = ["1x1"] }
        #expect(r.look(at: [out(1, 1, 170), out(1, 2, 2)], now: now) == .episode(1, 2))
        #expect(r.look(at: [out(1, 1, 170), out(1, 2, 2)], now: now + hour) == nil)
    }

    @Test func severalAreCountedAndASeasonIsNamed() {
        var several = reminder { $0.seenKeys = ["1x1"] }
        #expect(several.look(at: [out(1, 1, 170), out(1, 2, 3), out(1, 3, 2)], now: now) == .episodes(2))
        var season = reminder { $0.seenKeys = ["1x1"] }
        #expect(season.look(at: [out(1, 1, 170), out(2, 1, 3), out(2, 2, 3)], now: now) == .season(2))
        var noSeasons = reminder { $0.seenKeys = ["1x1"]; $0.seasons = false }
        #expect(noSeasons.look(at: [out(1, 1, 170), out(2, 1, 3)], now: now) == .episode(2, 1))
        var onlySeasons = reminder { $0.seenKeys = ["1x1"]; $0.episodes = false }
        #expect(onlySeasons.look(at: [out(1, 1, 170), out(1, 2, 3)], now: now) == nil)
    }

    @Test func oldNewsAndWhatWasOutBeforeItWasSetStayQuiet() {
        var late = reminder { $0.seenKeys = ["1x1"] }
        #expect(late.look(at: [out(1, 1, 170), out(1, 2, 40)], now: now) == nil)
        #expect(late.seenKeys == ["1x1", "1x2"])
        var early = reminder { $0.seenKeys = []; $0.createdAt = now - hour }
        #expect(early.look(at: [out(1, 1, 2)], now: now) == nil)
    }

    @Test func eachProfileKeepsItsOwnInTheReleasedAppsForm() {
        let store = MemoryStore(["reminders.a": #"{"tt1":{"id":"tt1","name":"Show","type":"series","episodes":true,"seasons":false,"tone":"pulse","lastNotifiedAt":5,"createdAt":4,"seenKeys":["1x1"]}}"#])
        let mine = ReminderStore(store)
        #expect(mine.all("a")["tt1"]?.tone == .pulse && mine.all("a")["tt1"]?.seenKeys == ["1x1"])
        #expect(mine.all("b").isEmpty)
        mine.keepUnseen(["tt1", "tt2"], "a")
        #expect(mine.unseen("a") == ["tt1", "tt2"] && mine.unseen("b").isEmpty)
        mine.keepUnseen([], "a"); mine.keep([:], "a")
        #expect(store.keys.isEmpty)
    }
}

struct SharedTitleTests {
    @Test func aSharedAddressGoesThereAndBack() {
        let link = SharedTitle(type: "series", id: "kitsu:7442")
        #expect(link.address == "harbor://detail/series/kitsu%3A7442")
        #expect(SharedTitle(link.address) == link)
        #expect(SharedTitle("loaf://detail/movie/tt1160419") == SharedTitle(type: "movie", id: "tt1160419"))
        #expect(SharedTitle("harbor-mac://detail/movie/tt1160419?x=1") == SharedTitle(type: "movie", id: "tt1160419"))
        for no in ["harbor://together?room=AB", "harbor://detail/manga/1", "https://example.com/detail/movie/tt1", "harbor://detail/movie/"] { #expect(SharedTitle(no) == nil) }
    }
}
