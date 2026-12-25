import HarborKit
import SwiftUI
import os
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

@MainActor
struct OutSoFarTests {
    private let show = (1...1000).map { Video(id: "tt9:1:\($0)", title: nil, season: 1, episode: $0, released: "\($0 <= 900 ? 2020 : 2040)-01-01T00:00:00.000Z") }
        + (1...3).map { Video(id: "tt9:0:\($0)", title: nil, season: 0, episode: $0, released: "2020-01-01T00:00:00.000Z") }

    @Test func aSeasonOfAThousandIsGoneThroughOnceForAllItsCards() {
        let out = OutSoFar(), now = isoMs("2026-12-24T12:00:00.000Z")
        #expect(show.map { out.upTo($0, in: show, now: now).count } == Array(1...900) + Array(repeating: 900, count: 100) + [1, 2, 3])
        #expect(out.readings == 1)
        for i in [0, 499, 899, 950, 1001] { #expect(Array(out.upTo(show[i], in: show, now: now)) == EpisodeRules.upTo(show[i], in: show, now: now)) }
        _ = out.upTo(show[0], in: Array(show.dropLast()), now: now)
        #expect(out.readings == 2)
    }
}

/// A child gets a title only once it is known that it suits their age.
@MainActor
struct ChildTests {
    private let film = TitleRef(id: "x1", type: "movie", name: "Grown-ups")
    /// TMDB, which knows the film by this rating.
    private struct Rated: HTTPClient {
        var rating: String?
        func send(_ request: HTTPRequest) async throws -> HTTPResponse {
            guard let rating, request.url.contains("/movie/9") else { return HTTPResponse(404, "{}") }
            return HTTPResponse(200, #"{"id":9,"release_date":"2020-05-01","genres":[{"id":10751}],"release_dates":{"results":[{"iso_3166_1":"US","release_dates":[{"certification":"\#(rating)","type":3}]}]}}"#)
        }
    }

    private func session(_ app: AppModel, kid: Bool, rating: String? = nil) -> BrowseSession {
        BrowseSession(profile: Profile(syncId: "p", name: "Mia", avatar: nil, color: "#fff", isPrimary: false, shareWith: nil, kid: kid, age: kid ? 7 : nil),
                      profiles: [], settings: nil, descriptors: [], tmdbKey: "k", watched: [], model: app, service: "http://127.0.0.1:1", http: Rated(rating: rating))
    }

    @Test func aTitleNobodyVouchesForIsKeptFromAChild() async {
        let app = AppModel()
        let child = session(app, kid: true)
        #expect(!child.offered(film))
        #expect(await !child.fits(film))
        #expect(await session(app, kid: false).fits(film))
    }

    @Test(arguments: [("R", false), ("PG", true)]) func itsPageAndItsSourcesOpenOnlyForItsAge(rating: String, opens: Bool) async {
        let app = AppModel(), way = Way(), rated = TitleRef(id: "tmdb:movie:9", type: "movie", name: "Film")
        way.app = app
        way.follow(app)
        let b = session(app, kid: true, rating: rating)
        app.active = b.profile
        app.browse = b
        app.go(.main)
        // What is said goes again after a moment, on a busy Mac before anybody has looked.
        let said = OSAllocatedUnfairLock(initialState: false)
        withObservationTracking { _ = app.saying } onChange: { said.withLock { $0 = true } }
        // One after the other: of two presses that wait, only the last counts.
        way.open(rated, from: nil)
        for _ in 0..<1500 where !said.withLock({ $0 }) && way.steps[.home]?.isEmpty != false { try? await Task.sleep(for: .milliseconds(20)) }
        app.showSources(SourcesRequest(title: rated, videoId: rated.id))
        for _ in 0..<1500 where !said.withLock({ $0 }) && app.pages.isEmpty { try? await Task.sleep(for: .milliseconds(20)) }
        for _ in 0..<20 { await Task.yield() }
        #expect((way.steps[.home]?.count ?? 0) == (opens ? 1 : 0))
        #expect(app.pages.count == (opens ? 1 : 0))
        #expect(said.withLock { $0 } != opens)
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

    /// One trade after another, or the same one again, faster than they load. Nobody answers, so the last one ends as a failure and not as waiting.
    @Test(arguments: [PeopleDepartment.directing, .writing]) func aCalledOffListLeavesTheNextOneAlone(next: PeopleDepartment) async {
        let app = AppModel(), s = session(app), people = s.ranks
        await people.load()
        people.department = .writing
        let first = Task { await people.load() }
        await Task.yield()
        #expect(people.state == .loading)
        people.department = next
        first.cancel()
        await people.load()
        await first.value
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

@MainActor
struct TrailerButtonTests {
    /// Answers when it is let.
    @MainActor private final class Finder { var asked = 0; private var waits: [CheckedContinuation<[String]?, Never>] = []
        func find() async -> [String]? { asked += 1; return await withCheckedContinuation { waits.append($0) } }
        func answer(_ ids: [String]?) { waits.forEach { $0.resume(returning: ids) }; waits = [] }
    }
    private func desk(_ f: Finder) -> TitleDesk { TitleDesk(TitleRef(id: "tt1", type: "movie", name: "One")) { _ in await f.find() } }
    private func until(_ yes: () -> Bool) async { for _ in 0..<6000 where !yes() { try? await Task.sleep(for: .milliseconds(5)) } }

    @Test func pressedBeforeTheTrailersAreKnownItWorksUntilTheyAre() async {
        let app = AppModel(), f = Finder(), d = desk(f)
        #expect(d.trailers == nil && !d.seeksTrailer)
        async let first = d.pressTrailer(app)
        await until { f.asked == 1 }
        #expect(d.seeksTrailer)
        // Pressed again meanwhile: one trailer opens, and nothing is asked twice.
        #expect(await d.pressTrailer(app) == [])
        f.answer(["a", "b"])
        #expect(await first == ["a", "b"])
        #expect(!d.seeksTrailer && d.trailers == ["a", "b"] && f.asked == 1)
        #expect(await d.pressTrailer(app) == ["a", "b"])
        #expect(f.asked == 1)
    }

    @Test func itLeavesOnlyWhenThereIsKnownToBeNone() async {
        let app = AppModel(), f = Finder(), d = desk(f)
        async let pressed = d.pressTrailer(app)
        await until { f.asked == 1 }
        #expect(d.trailers == nil)
        f.answer([])
        #expect(await pressed == [])
        #expect(d.trailers == [])
    }

    @Test func whereNobodyCouldBeAskedItStaysAndAsksAgain() async {
        let app = AppModel(), f = Finder(), d = desk(f)
        async let opened = d.trailerIds(app)
        await until { f.asked == 1 }
        f.answer(nil)
        #expect(await opened == nil && d.trailers == nil)
        async let pressed = d.pressTrailer(app)
        await until { f.asked == 2 }
        #expect(d.seeksTrailer)
        f.answer(nil)
        #expect(await pressed == nil && !d.seeksTrailer && d.trailers == nil)
        async let again = d.pressTrailer(app)
        await until { f.asked == 3 }
        f.answer(["a"])
        #expect(await again == ["a"] && d.trailers == ["a"])
    }
}

/// A film ends with several pages open.
@MainActor
struct FilmOverTests {
    @Test func onlyThePageInSightLooksAgainAndTheOthersOnceTheyAreSeen() async {
        // Nobody knows a pasted link's title: its page couldn't be loaded, and looking again tries that anew.
        var asked = 0
        let app = AppModel(), d = TitleDesk(TitleRef(id: "pasted:1", type: "movie", name: "One")) { _ in asked += 1; return ["a"] }
        func until(_ yes: () -> Bool) async { for _ in 0..<6000 where !yes() { try? await Task.sleep(for: .milliseconds(5)) } }
        d.open(app)
        await until { d.title.failed && asked == 1 }
        d.filmOver(app, seen: false)
        try? await Task.sleep(for: .milliseconds(100))
        #expect(d.title.failed && asked == 1)
        d.filmOver(app, seen: true)
        // The trailers too: an answer that comes after the next opening is as good as asking.
        await until { d.title.failed && asked == 2 && d.trailers != nil }
        #expect(d.title.failed && asked == 2)
        d.open(app)
        await until { asked == 3 }
        #expect(asked == 3)
    }
}
