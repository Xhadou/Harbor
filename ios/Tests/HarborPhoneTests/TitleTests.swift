import HarborKit
import SwiftUI
import Testing
@testable import HarborPhone

@MainActor
struct MainActTests {
    private let now = isoMs("2026-12-24T12:00:00.000Z")
    private let show = [(1, 1, "2025-01-01"), (1, 2, "2025-01-08"), (2, 1, "2026-11-01"), (2, 2, "2027-02-01")].map { s, e, day in
        Video(id: "tt9:\(s):\(e)", title: "\(s) \(e)", season: s, episode: e, released: "\(day)T00:00:00.000Z")
    }

    private func next(_ watched: Set<String>) -> Video? { openingEpisode(show, watched: watched, asked: nil, place: nil, last: nil, now: now)?.episode }

    @Test func aNewFilmPlaysAndABegunOneResumes() {
        #expect(MainAct(film: true, episode: nil, begun: false) == MainAct(words: "Play", symbol: "play.fill", asks: false))
        #expect(MainAct(film: true, episode: nil, begun: true).words == "Resume")
    }

    @Test func aShowNamesItsEpisode() {
        #expect(MainAct(film: false, episode: next([]), begun: false).words == "Play S1 E1")
        #expect(MainAct(film: false, episode: next([]), begun: true).words == "Resume S1 E1")
    }

    @Test func afterAnEpisodeTheNextIsNamed() {
        #expect(MainAct(film: false, episode: next(["1:1"]), begun: false).words == "Play S1 E2")
        #expect(MainAct(film: false, episode: next(["1:1", "1:2"]), begun: false).words == "Play S2 E1")
    }

    @Test func aShowThatIsSeenSoFarNeverOffersWhatIsNotOut() {
        let act = MainAct(film: false, episode: next(["1:1", "1:2", "2:1"]), begun: false)
        #expect(act.words != "Play S2 E2")
        #expect(!act.asks)
    }

    @Test func whatIsNotOutSaysWhenAndStartsNothingByItself() {
        let act = MainAct(film: true, episode: nil, begun: false, upcoming: true, soon: "tomorrow")
        #expect(act == MainAct(words: "Upcoming · tomorrow", symbol: "calendar", asks: true))
        #expect(MainAct(film: false, episode: nil, begun: false, upcoming: true).words == "Upcoming")
    }

    @Test func aShowWithoutEpisodesStillPlays() {
        #expect(MainAct(film: false, episode: nil, begun: false).words == "Play")
    }
}

@MainActor
struct TitleScoresTests {
    private func title(_ id: String, type: String = "movie") -> TitleModel {
        let t = TitleModel(ref: TitleRef(id: id, type: type, name: id))
        t.meta = Meta(id: id, type: type, name: id, imdbRating: "8.7")
        t.ratings = TitleRatings(rtCritics: 96, letterboxd: 4.1, metacritic: 81)
        return t
    }

    @Test func twoInOrder() {
        #expect(title("tt1").scores(kid: false, settings: nil).map(\.source) == [.imdb, .rt])
        #expect(title("tt1", type: "series").scores(kid: false, settings: nil).map(\.text) == ["8.7", "96%"])
    }

    @Test func theNextOneTakesTheMissingOnesPlace() {
        let t = title("tt1")
        t.ratings?.rtCritics = nil
        #expect(t.scores(kid: false, settings: nil).map(\.source) == [.imdb, .letterboxd])
    }

    @Test func anAnimeHasThreeWithMyAnimeListsFirst() {
        let t = title("kitsu:1", type: "series")
        t.animeScores = AnimeScores(mal: "9.1", imdb: "9.0")
        #expect(t.scores(kid: false, settings: nil).map(\.source) == [.mal, .imdb, .rt])
    }

    @Test func aChildHasNone() { #expect(title("tt1").scores(kid: true, settings: nil).isEmpty) }
}

@MainActor
struct TitleLineTests {
    @Test func factsStandOnOneLineWithoutHoles() {
        #expect(TitleLine.words(kind: "TV show", genres: ["Drama", "Mystery", "Thriller"], year: "2022–", length: "2 seasons", rated: nil, seen: nil) == "TV show · Drama, Mystery · 2022 · 2 seasons")
        #expect(TitleLine.words(kind: "Movie", genres: [], year: nil, length: "", rated: "PG-13", seen: "Watched") == "Movie · PG-13 · Watched")
    }

    @Test func anEpisodeSaysOneThingAboutItself() {
        #expect(EpisodeWords.line(seen: true, left: "31m left", ahead: nil, minutes: "52 min", date: "1 Jan 2025") == "Watched · 52 min")
        #expect(EpisodeWords.line(seen: false, left: "31m left", ahead: nil, minutes: "52 min", date: "1 Jan 2025") == "31m left")
        #expect(EpisodeWords.line(seen: false, left: nil, ahead: "Tomorrow", minutes: "52 min", date: "1 Jan 2025") == "Tomorrow")
        #expect(EpisodeWords.line(seen: false, left: nil, ahead: nil, minutes: "52 min", date: "1 Jan 2025") == "52 min · 1 Jan 2025")
    }
}

/// A child gets a title only once it is known that it suits their age.
@MainActor
struct ChildTests {
    private let film = TitleRef(id: "x1", type: "movie", name: "Grown-ups")
    private func session(_ app: AppModel, kid: Bool) -> BrowseSession {
        BrowseSession(profile: Profile(syncId: "p", name: "Mia", avatar: nil, color: "#fff", isPrimary: false, shareWith: nil, kid: kid, age: kid ? 7 : nil),
                      profiles: [], settings: nil, descriptors: [], tmdbKey: nil, watched: [], model: app, service: "http://127.0.0.1:1")
    }

    @Test func aTitleNobodyVouchesForIsKeptFromAChild() async {
        let app = AppModel()
        let child = session(app, kid: true)
        #expect(!child.offered(film))
        #expect(await !child.fits(film))
        #expect(await session(app, kid: false).fits(film))
    }

    @Test func neitherItsPageNorItsSourcesOpen() {
        let app = AppModel(), way = Way()
        way.app = app
        way.follow(app)
        app.enter(Profile(syncId: "p", name: "Mia", avatar: nil, color: "#fff", isPrimary: false, shareWith: nil, kid: true, age: 7))
        way.open(film, from: nil)
        app.showSources(SourcesRequest(title: film, videoId: "x1"))
        #expect(way.steps[.home]?.isEmpty != false)
        #expect(app.pages.isEmpty)
        app.stepOut()
    }
}

/// A session is made anew when a key or a setting changes, under a page that is open and still reading.
@MainActor
struct OutlivedSessionTests {
    private func session(_ app: AppModel) -> BrowseSession {
        BrowseSession(profile: Profile(syncId: "p", name: "Ada", avatar: nil, color: "#fff", isPrimary: true, shareWith: nil, kid: false, age: nil),
                      profiles: [], settings: nil, descriptors: [], tmdbKey: nil, watched: [], model: app, service: "http://127.0.0.1:1")
    }

    @Test func peopleBeingReadKeepTheirSessionUntilTheyAreRead() async {
        let app = AppModel()
        var s: BrowseSession? = session(app)
        weak let gone = s
        let people = s!.ranks, reading = Task { await people.load() }
        await Task.yield()
        s = nil
        #expect(gone != nil)
        await reading.value
        #expect(people.state != .loading)
    }

    @Test func peopleWhoseSessionIsGoneAskNothing() async {
        let app = AppModel()
        var s: BrowseSession? = session(app)
        weak let gone = s
        let people = s!.ranks
        s = nil
        #expect(gone == nil)
        await people.load(again: true)
        await people.loadFront()
        #expect(people.list.isEmpty && people.front.isEmpty)
    }
}
