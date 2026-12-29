import Testing
@testable import HarborKit

/// hero-ratings.tsx: which scores a title page shows, in what order, and where each leads.
struct TitleScoresTests {
    private let all = TitleRatings(rtCritics: 59, rtAudience: 84, letterboxd: 3.44, metacritic: 40, trakt: 81, simkl: 8.25, mdblist: 73.6)
    private func line(_ settings: JSON.Object?, movie: Bool = true, anime: Bool = false, head: HeadScores = HeadScores(mal: "8.5", imdb: "7.3", rt: 59)) -> [TitleScore] {
        TitleScore.line(head: head, ratings: all, tmdb: 7.04, imdb: "tt1", movie: movie, anime: anime, settings: settings)
    }

    /// Without the two before them, the next ones of the order take their places.
    private func without(_ gone: [String], movie: Bool = true, anime: Bool = false) -> [String] {
        line(gone.reduce(into: JSON.Object()) { $0["show\($1)Detail"] = false }, movie: movie, anime: anime).map(\.id)
    }

    @Test func twoAndTheseFirst() {
        #expect(line(nil).map(\.id) == ["imdb", "rt"] && line(nil).map(\.text) == ["7.3", "59%"])
        #expect(line(nil, movie: false).map(\.id) == ["imdb", "rt"])
    }

    @Test func theNextBest() {
        #expect(without(["Imdb", "Rt"]) == ["letterboxd", "metacritic"])
        #expect(without(["Imdb", "Rt"], movie: false) == ["tmdb", "trakt"])
        #expect(without(["Rt"], movie: false) == ["imdb", "tmdb"])
        #expect(without(["Imdb", "Rt", "Letterboxd", "Metacritic", "Tmdb", "Trakt", "RtAudience", "Simkl"]) == ["mdblist"])
        #expect(line(nil, head: HeadScores(mal: nil, imdb: "7.3", rt: nil)).map(\.id) == ["imdb", "letterboxd"])
    }

    /// An anime leads with MyAnimeList's and has three; TMDB's isn't said of one, nor MyAnimeList's of anything else.
    @Test func animeHasThree() {
        #expect(line(nil, anime: true).map(\.id) == ["mal", "imdb", "rt"])
        #expect(without(["Rt"], anime: true) == ["mal", "imdb", "simkl"])
        #expect(without(["Mal", "Imdb", "Rt", "Simkl", "Trakt", "RtAudience", "Metacritic", "Letterboxd"], anime: true) == ["mdblist"])
    }

    @Test func everySourceIsRanked() {
        for (movie, anime) in [(true, false), (false, false), (true, true)] { #expect(Set(TitleScore.order(movie: movie, anime: anime)) == Set(TitleScore.Source.allCases)) }
    }

    @Test func theProfileChooses() {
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
        #expect(line(["showImdbDetail": false, "showRtDetail": false]).first?.opens == "https://letterboxd.com/imdb/tt1/")
        #expect(TitleScore.line(head: HeadScores(mal: nil, imdb: "7.3", rt: nil), ratings: nil, imdb: "kitsu:1", movie: false, anime: false, settings: nil).first?.opens == nil)
    }

    @Test func worth() {
        #expect(line(nil).first { $0.id == "rt" }?.isFresh == false)
        #expect(line(["showImdbDetail": false, "showRtDetail": false]).first { $0.id == "metacritic" }?.band == .fair)
    }

    @Test func mdbListsOwnAndSimkls() {
        let r = Ratings.parse(omdb: nil, mdb: try! JSON(parsing: #"{"score":74,"ratings":[{"source":"simkl","value":82}]}"#).object)
        #expect(r.simkl == 8.2 && r.mdblist == 74)
    }
}
