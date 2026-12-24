import Testing
@testable import HarborKit

/// hero-ratings.tsx: which scores a title page shows, in what order, and where each leads.
struct TitleScoresTests {
    private let all = TitleRatings(rtCritics: 59, rtAudience: 84, letterboxd: 3.44, metacritic: 40, trakt: 81, simkl: 8.25, mdblist: 73.6)
    private func line(_ settings: JSON.Object?, anime: Bool = false, head: HeadScores = HeadScores(mal: "8.5", imdb: "7.3", rt: 59)) -> [TitleScore] {
        TitleScore.line(head: head, ratings: all, tmdb: 7.04, imdb: "tt1", movie: true, anime: anime, settings: settings)
    }

    @Test func everyScoreInItsPlace() {
        #expect(line(nil).map(\.id) == ["imdb", "tmdb", "rt", "audience", "letterboxd", "metacritic", "trakt", "simkl", "mdblist"])
        #expect(line(nil).map(\.text) == ["7.3", "7.0", "59%", "84%", "3.4", "40", "81%", "8.3", "74"])
    }

    /// An anime leads with MyAnimeList's; TMDB's isn't said of one.
    @Test func animeLeadsWithMal() { #expect(line(nil, anime: true).map(\.id).prefix(3) == ["mal", "imdb", "rt"]) }

    @Test func theProfileChooses() {
        #expect(line(["showImdbDetail": false, "showRtAudienceDetail": false, "showMdblistDetail": false]).map(\.id) == ["tmdb", "rt", "letterboxd", "metacritic", "trakt", "simkl"])
        // The card's own switches say nothing about the page.
        #expect(line(["showImdbBadge": false]).first?.id == "imdb")
        #expect(line(["showDetailRatings": false]).isEmpty)
    }

    @Test func settingsNames() {
        #expect(TitleScore.Source.allCases.map(\.pageField) == ["showMalDetail", "showImdbDetail", "showTmdbDetail", "showRtDetail", "showRtAudienceDetail", "showLetterboxdDetail", "showMetacriticDetail", "showTraktDetail", "showSimklDetail", "showMdblistDetail"])
        #expect(TitleScore.Source.allCases.map(\.cardField) == ["showMalBadge", "showImdbBadge", "showTmdbBadge", "showRtBadge", "showPopcornBadge", "showLetterboxdBadge", "showMetacriticBadge", "showTraktBadge", "showSimklBadge", "showMdblistBadge"])
    }

    @Test func leadsToItsPage() {
        #expect(line(nil).first?.opens == "https://www.imdb.com/title/tt1/")
        #expect(line(nil).last?.opens == "https://mdblist.com/movie/tt1")
        #expect(TitleScore.line(head: HeadScores(mal: nil, imdb: "7.3", rt: nil), ratings: nil, imdb: "kitsu:1", movie: false, anime: false, settings: nil).first?.opens == nil)
    }

    @Test func worth() {
        #expect(line(nil).first { $0.id == "rt" }?.isFresh == false)
        #expect(line(nil).first { $0.id == "metacritic" }?.band == .fair)
    }

    @Test func mdbListsOwnAndSimkls() {
        let r = Ratings.parse(omdb: nil, mdb: try! JSON(parsing: #"{"score":74,"ratings":[{"source":"simkl","value":82}]}"#).object)
        #expect(r.simkl == 8.2 && r.mdblist == 74)
    }
}
