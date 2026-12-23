import Testing
@testable import HarborKit

/// The Mac's movieDoneWith (src/lib/stremio.ts), so a film leaves Continue Watching on both apps alike.
struct ContinueRuleTests {
    private let hour = 3_600_000

    private func at(_ share: Double) -> Int { Int(kotlin: Double(hour) * share) }

    @Test func aFilmPastNinetyPercentIsDone() {
        #expect(movieDoneWith(timeOffset: at(0.9), duration: hour, flaggedWatched: false))
        #expect(movieDoneWith(timeOffset: at(0.97), duration: hour, flaggedWatched: true))
    }

    @Test func aPositionIsFinishedFromNinetyPercent() {
        #expect(positionFinished(timeOffset: at(0.91), duration: hour))
        #expect(positionFinished(timeOffset: at(0.9), duration: hour))
        #expect(!positionFinished(timeOffset: at(0.89), duration: hour))
        #expect(!positionFinished(timeOffset: 60_000, duration: 0))
    }

    @Test func aFilmAtNinetyOnePercentIsDone() {
        #expect(movieDoneWith(timeOffset: at(0.91), duration: hour, flaggedWatched: false))
    }

    @Test func aFilmPlayedHalfwayStays() {
        #expect(!movieDoneWith(timeOffset: hour / 2, duration: hour, flaggedWatched: false))
    }

    @Test func aFilmMarkedWatchedUnderSeventyPercentIsDone() {
        #expect(movieDoneWith(timeOffset: at(0.3), duration: hour, flaggedWatched: true))
        #expect(movieDoneWith(timeOffset: at(0.69), duration: hour, flaggedWatched: true))
    }

    @Test func aFilmMarkedWatchedBetweenSeventyAndNinetyStays() {
        #expect(!movieDoneWith(timeOffset: at(0.7), duration: hour, flaggedWatched: true))
        #expect(!movieDoneWith(timeOffset: at(0.85), duration: hour, flaggedWatched: true))
    }

    @Test func withoutADurationOnlyTheMarkCounts() {
        #expect(movieDoneWith(timeOffset: 60_000, duration: 0, flaggedWatched: true))
        #expect(!movieDoneWith(timeOffset: 60_000, duration: 0, flaggedWatched: false))
    }

    private func item(_ type: String, _ offset: Int, _ flagged: Int, removed: Bool = false, temp: Bool = false) -> LibItem {
        LibItem(id: "tt1", name: "Title", type: type, removed: removed, temp: temp, state: LibState(timeOffset: offset, duration: hour, flaggedWatched: flagged))
    }

    @Test func theLibraryKeepsAPartPlayedFilmOnTheRow() {
        #expect(item("movie", hour / 2, 0).inProgress(point: nil))
    }

    @Test func theLibraryDropsAFilmMarkedWatchedWithLittleProgress() {
        #expect(!item("movie", hour / 4, 1).inProgress(point: nil))
    }

    @Test func theLibraryDropsAFilmAtNinetyPercent() {
        #expect(!item("movie", at(0.91), 0).inProgress(point: nil))
    }

    @Test func theLibraryKeepsAFilmMarkedWatchedAtEightyPercent() {
        #expect(item("movie", at(0.8), 1).inProgress(point: nil))
    }

    @Test func anEpisodeCardIsNotJudgedByTheFilmRule() {
        #expect(item("series", hour / 4, 1).inProgress(point: nil))
        #expect(!item("series", at(0.96), 0).inProgress(point: nil))
    }

    @Test func aFilmWithNoPlaceSavedIsNotOnTheRow() {
        #expect(!item("movie", 0, 0).inProgress(point: nil))
    }

    @Test func aTitleWatchedWithoutSavingIt() {
        // Removed and temp is how Stremio keeps one played without being added: still on the row.
        #expect(item("series", hour / 4, 0, removed: true, temp: true).inProgress(point: nil))
        #expect(!item("series", hour / 4, 0, removed: true, temp: false).inProgress(point: nil))
    }

    @Test func anEpisodeStaysUntilNinetyTwoPercent() {
        #expect(!episodeDoneWith(timeOffset: at(0.91), duration: hour))
        #expect(episodeDoneWith(timeOffset: at(0.92), duration: hour))
        #expect(episodeDoneWith(timeOffset: at(0.99), duration: hour))
        #expect(!episodeDoneWith(timeOffset: 60_000, duration: 0))
    }

    // MARK: One of each

    private func place(_ id: String, _ day: Int, left: Int = 600_000, type: String = "movie") -> LibItem {
        LibItem(id: id, type: type, mtime: "2026-12-\(day < 10 ? "0" : "")\(day)T10:00:00.000Z", state: LibState(timeOffset: left, duration: hour))
    }
    private func imdb(_ id: String) -> String { id == "tmdb:286217" ? "tt3659388" : id }

    @Test func aFilmSavedUnderTwoIdsShowsOnceWithItsLastPlace() {
        let new = place("tmdb:286217", 24), old = place("tt3659388", 20), other = place("tt0068646", 22)
        #expect(oneOfEach([new, other, old], among: [new, other, old], name: imdb) == [new, other])
    }

    @Test func anOlderPlaceDoesNotComeBackOnceTheFilmWasFinished() {
        let done = place("tt3659388", 24, left: hour), old = place("tmdb:286217", 20)
        #expect(oneOfEach([old], among: [done, old], name: imdb).isEmpty)
    }

    @Test func aShowAndAFilmWithOneNumberStayApart() {
        let film = place("tmdb:286217", 24), show = place("tmdb:286217", 20, type: "series")
        #expect(oneOfEach([film, show], among: [film, show], name: imdb) == [film, show])
    }
}
