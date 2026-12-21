import Foundation
import Testing
@testable import HarborKit

private func work(
    _ name: String, tv: Bool = false, score: Double = 0, votes: Int = 0, popularity: Double = 1, date: String? = nil, _ more: JSON.Object = [:]
) -> JSON {
    var n = 0
    for u in name.unicodeScalars { n = (n * 31 + Int(u.value)) % 1_000_003 }
    var o: JSON.Object = [
        "id": JSON(n), "media_type": .string(tv ? "tv" : "movie"), tv ? "name" : "title": .string(name), "vote_average": JSON(score), "vote_count": JSON(votes),
        "popularity": JSON(popularity),
    ]
    if let date { o[tv ? "first_air_date" : "release_date"] = .string(date) }
    return .object(o.merging(more))
}

private func credit(
    _ name: String, tv: Bool = false, score: Double = 0, votes: Int = 0, popularity: Double = 1, date: String? = nil, _ more: JSON.Object = [:]
) -> PersonCredit {
    PersonCredit(work(name, tv: tv, score: score, votes: votes, popularity: popularity, date: date, more), options: BrowseOptions())!
}

private func names(_ list: [PersonCredit]) -> [String] { list.map(\.meta.name) }

/// tests/filmography-rank.test.ts
struct FilmographyRankTests {
    let classic = credit("Classic", score: 8.4, votes: 50000)
    let fluke = credit("Fluke", score: 9.8, votes: 6)

    @Test func theVoteFloorLeavesOutThinlyVotedTitles() {
        #expect(names([classic, fluke].best(10)) == ["Classic"])
        #expect(names([fluke, classic].sorted(.rating)) == ["Classic", "Fluke"])
        #expect(names([fluke, classic].rated(atLeast: 8)) == ["Classic"])
    }

    @Test func aBarelyQualifyingRatingLosesToAMassivelyVotedOne() {
        let ordinary = [(6.1, 8000), (5.8, 12000), (6.4, 30000), (6.9, 22000), (5.5, 9000)].enumerated().map { credit("Ordinary \($0)", score: $1.0, votes: $1.1) }
        let ranked = ([credit("Boutique", score: 8.6, votes: 200), credit("Blockbuster", score: 8.4, votes: 400_000)] + ordinary).best(10)
        #expect(names(Array(ranked.prefix(2))) == ["Blockbuster", "Boutique"])
    }

    @Test func thinlyVotedOutliersDontMoveThePrior() {
        let swarm = (0..<40).map { credit("Thin \($0)", score: 9.9, votes: 3) }
        #expect(([credit("Heavy", score: 7, votes: 100_000)] + swarm).ratingPrior < 7.05)
    }

    @Test func theFloorItselfIsEnoughAndLowerForShows() {
        #expect(names([credit("On", score: 7, votes: 200), credit("Under", score: 7, votes: 199)].best(10)) == ["On"])
        #expect(names([credit("Show", tv: true, score: 8, votes: 100), credit("Film", score: 8, votes: 100)].best(10)) == ["Show"])
    }

    @Test func equalRatingsGoByVotesThenName() {
        #expect(names([credit("Few", score: 8, votes: 250), credit("Many", score: 8, votes: 40000)].best(10)) == ["Many", "Few"])
        let a = credit("Alpha", score: 8, votes: 5000), b = credit("Beta", score: 8, votes: 5000)
        #expect(names([b, a].best(10)) == ["Alpha", "Beta"])
        #expect(names([a, b].best(10)) == ["Alpha", "Beta"])
    }

    @Test func nothingGivesNothing() {
        let none: [PersonCredit] = []
        #expect(none.best(10).isEmpty)
        #expect(none.rated(atLeast: 7).isEmpty)
        #expect(none.sorted(.rating).isEmpty)
        #expect(none.ratingPrior == 0)
        #expect([credit("One", score: 10, votes: 1), credit("Two", score: 9.5, votes: 3), credit("Three")].best(12).isEmpty)
    }

    @Test func theLimitCaps() {
        #expect((0..<30).map { credit("T\($0)", score: 7 + Double($0 % 3), votes: 1000 + $0) }.best(12).count == 12)
    }

    @Test func sortingByRatingKeepsEveryCredit() {
        #expect(names([fluke, classic, credit("Mid", score: 7.2, votes: 900)].sorted(.rating)) == ["Classic", "Mid", "Fluke"])
    }

    @Test func popularityKeepsTiesInTheirOrder() {
        let list = [
            credit("A", popularity: 90), credit("B", score: 9.1, votes: 90000, popularity: 40), credit("C", score: 4, votes: 90000, popularity: 40),
            credit("D", popularity: 40), credit("E"),
        ]
        #expect(names(list.sorted(.popularity)) == ["A", "B", "C", "D", "E"])
        #expect(names([credit("A", score: 9, votes: 90000, popularity: 5), credit("B", score: 4, votes: 10, popularity: 90)].sorted(.popularity)) == ["B", "A"])
    }

    @Test func newestGoesByYearAndTheUndatedComeLast() {
        #expect(names([credit("Old", date: "1994-09-23"), credit("Undated"), credit("Recent", date: "2021-01-05")].sorted(.newest)) == ["Recent", "Old", "Undated"])
    }

    @Test func aLeastRatingAsksForVotesToo() {
        #expect(names([credit("Kept", score: 7.5, votes: 4000), credit("Pretender", score: 9.9, votes: 4)].rated(atLeast: 7)) == ["Kept"])
        #expect([classic, fluke].rated(atLeast: 0).count == 2)
    }
}

/// tests/collaborator-rank.test.ts
struct CollaboratorRankTests {
    private typealias Member = TitlePeople.Member

    private func actor(_ id: Int, _ name: String? = nil, popularity: Double = 1, order: Int? = nil) -> Member {
        Member(id: id, name: name ?? "Actor \(id)", photo: "/p\(id).jpg", popularity: popularity, order: order ?? id)
    }

    private func crew(_ id: Int, _ name: String, _ job: String, popularity: Double = 1) -> Member { Member(id: id, name: name, popularity: popularity, job: job) }

    /// Every title has the person themselves, 1, at the top.
    private func title(_ n: Int, _ cast: [Member], _ crew: [Member] = []) -> TitlePeople { TitlePeople(key: "movie:\(n)", cast: [actor(1, order: 0)] + cast, crew: crew) }
    private func ranked(_ titles: [TitlePeople]) -> [Collaborator] { Collaborator.ranked(titles, with: 1) }

    @Test func nobodyIsTheirOwnCollaborator() {
        #expect(ranked([]).isEmpty)
        #expect(ranked((10...12).map { title($0, [actor(2), actor(3)]) }).map(\.id) == [2, 3])
    }

    @Test func oneSharedTitleIsNotEnough() {
        let r = ranked([title(10, [actor(2), actor(3)]), title(11, [actor(2), actor(4)])])
        #expect(r.map(\.id) == [2])
        #expect(r.first?.titles == 2)
    }

    @Test func sharedTitlesCountBeforePopularity() {
        let regular = actor(2, "Regular", popularity: 3, order: 1), star = actor(3, "Star", popularity: 900, order: 2)
        let r = ranked([title(10, [regular, star]), title(11, [regular, star]), title(12, [regular])])
        #expect(r.map(\.name) == ["Regular", "Star"])
        #expect(r.map(\.titles) == [3, 2])
    }

    @Test func popularityBreaksATie() {
        let cast = [actor(2, popularity: 5, order: 1), actor(3, popularity: 80, order: 2)]
        #expect(ranked([title(10, cast), title(11, cast)]).map(\.id) == [3, 2])
    }

    @Test func onlyTheTopBilledCount() {
        let deep = (0..<40).map { actor(100 + $0, order: $0 + 1) }
        #expect(Set(ranked([title(10, deep), title(11, deep)]).map(\.id)) == Set(100..<115))
    }

    @Test func aSecondCreditTakesNoOtherActorsPlace() {
        let doubled = [actor(2, order: 1), actor(2, order: 2)] + (0..<14).map { actor(100 + $0, order: $0 + 3) }
        let r = ranked([title(10, doubled), title(11, doubled)])
        #expect(r.filter { $0.id == 2 }.map(\.titles) == [2])
        #expect(r.count == 15)
        #expect(r.contains { $0.id == 113 })
    }

    @Test func aTitleGivenTwiceCountsOnce() {
        let cast = [actor(2), actor(3)]
        #expect(ranked([title(10, cast), title(10, cast), title(11, cast)]).map(\.titles) == [2, 2])
    }

    @Test func directorsAndWritersRankBesideTheCast() {
        let r = ranked([
            title(10, [actor(2)], [crew(9, "Evan", "Director", popularity: 10), crew(9, "Evan", "Screenplay", popularity: 10)]),
            title(11, [actor(2)], [crew(9, "Evan", "Screenplay", popularity: 10)]),
            title(12, [], [crew(9, "Evan", "Director", popularity: 10)]),
        ])
        #expect(r.map(\.name) == ["Evan", "Actor 2"])
        #expect(r.map(\.titles) == [3, 2])
        #expect(r.map(\.role) == [.director, nil])
    }

    @Test func theCastWinsATieAndProducersDontCount() {
        let director = crew(9, "Aaa", "Director", popularity: 500), exec = crew(8, "Exec", "Executive Producer")
        let both = [10, 11].map { title($0, [actor(2, "Zzz")], [exec, director]) }
        #expect(ranked(both).map(\.name) == ["Zzz", "Aaa"])
    }

    @Test func theRowIsCapped() {
        let wide = (0..<15).map { actor(100 + $0, order: $0 + 1) }, more = (0..<15).map { actor(200 + $0, order: $0 + 1) }
        #expect(ranked([title(10, wide), title(11, wide), title(12, more), title(13, more)]).count == 18)
    }
}

struct PersonPageTests {
    private static func person(_ more: JSON.Object = [:], cast: [JSON] = [], crew: [JSON] = []) -> JSON {
        .object((["id": 7, "name": "Ann Actor", "known_for_department": "Acting", "combined_credits": ["cast": .array(cast), "crew": .array(crew)]] as JSON.Object).merging(more))
    }

    @Test func thePageFromOneAnswerKeptAfterwards() async throws {
        let http = web { a in
            guard a.path == "person/7", a.query["append_to_response"] == "combined_credits,external_ids" else { return nil }
            return Self.person(
                ["birthday": "1970-12-23", "place_of_birth": "Oslo", "profile_path": "/a.jpg", "biography": "Known for *Big Film*. Bigly.", "external_ids": ["imdb_id": "nm1"]],
                cast: [
                    work("Big Film", score: 8, votes: 9000, popularity: 3, ["order": 0, "character": "Hero", "backdrop_path": "/bg.jpg"]),
                    work("Big Film", score: 8, votes: 9000, popularity: 3, ["order": 1, "character": "Twin"]),
                    work("Talk", tv: true, votes: 90000, popularity: 50, ["character": "Self", "episode_count": 1]),
                    work("Long Show", tv: true, score: 7, votes: 5000, popularity: 9, ["order": 1, "episode_count": 64]),
                    work("Dirty", votes: 5, ["adult": true]),
                ],
                crew: [work("Big Film", popularity: 3, ["job": "Director", "department": "Directing"]), work("Big Film", popularity: 3, ["job": "Writer", "department": "Writing"])])
        }
        let people = browsing(http).people()
        let p = try #require(try await people.person(7))
        #expect(names(p.cast) == ["Talk", "Long Show", "Big Film"])
        // 5000 votes, five times as many for 64 episodes in a leading part, beat the film's 9000.
        #expect(names(p.knownFor) == ["Long Show", "Big Film"])
        #expect(p.backdrop?.hasSuffix("/bg.jpg") == true)
        #expect(p.imdbId == "nm1")
        #expect(p.topPerformances.isEmpty)
        #expect(p.age(clock()) == 55)
        #expect(p.age(clock("2026-12-22T23:30:00Z", zone: "Asia/Tokyo")) == 56)
        let work = p.filmography()
        #expect(work.sections.map(\.group) == [.movies, .shows, .directing, .writing])
        #expect(names(work[.shows]) == ["Talk", "Long Show"])
        #expect(work[.movies].first?.role == "Hero")
        #expect((work.total, work.shown) == (5, 5))
        let rated = p.filmography(.rating, minRating: 8)
        #expect((rated.total, rated.shown) == (5, 1))
        #expect(p.bio == "Known for Big Film. Bigly.")
        #expect(p.bioParts.map(\.text) == ["Known for ", "Big Film", ". Bigly."])
        #expect(p.bioParts.map { $0.credit != nil } == [false, true, false])
        _ = try await people.person(7)
        #expect(http.sent.count == 1)
    }

    @Test func aDirectorIsKnownForWhatTheyDirected() async throws {
        let films = (1...6).map { work("Film \($0)", votes: $0 * 100, ["job": "Director", "department": "Directing"]) }
        let odd = (1...5).map { work("Odd \($0)", ["job": "Thanks", "department": "Crew"]) }
        let http = web { _ in Self.person(["known_for_department": "Directing"], cast: [work("Cameo", votes: 99999)], crew: films + odd) }
        let p = try #require(try await browsing(http).people().person(7))
        #expect(names(p.knownFor).prefix(2) == ["Film 6", "Film 5"])
        #expect(p.filmography()[.otherCrew].count == 5)
        let two = Set(films.prefix(2).compactMap { $0["id"].looseInt }.map { "tmdb:movie:\($0)" })
        let done = p.completion { two.contains($0.id) }
        #expect(done?.seen == 2)
        #expect(done?.of == 6)
        #expect(p.completion { _ in false } == nil)
    }

    @Test func namesAreInEnglishWhereTheLanguageHasNone() async throws {
        let http = web { a in
            let en = a.query["language"] == "en-US"
            return Self.person(
                ["name": .string(en ? "Hayao Miyazaki" : "宮崎駿"), "original_name": "宮崎駿"],
                cast: [work(en ? "Spirited Away" : "千と千尋の神隠し", ["id": 1, "original_title": "千と千尋の神隠し", "original_language": "ja"])])
        }
        let p = try #require(try await browsing(http, settings: ["tmdbLanguage": "fr-FR"]).people().person(7))
        #expect(p.name == "Hayao Miyazaki")
        #expect(names(p.cast) == ["Spirited Away"])
        #expect(http.sent.count == 2)
    }

    @Test func aMissingPersonAndAFailureAreNotTheSame() async throws {
        #expect(try await browsing(web { _ in nil }).people().person(7) == nil)
        await #expect(throws: BrowseFailure.noKey) { try await browsing(web { _ in nil }, key: nil).people().person(7) }
        await #expect(throws: BrowseFailure.refused(401)) { try await browsing(StubHTTP { _ in HTTPResponse(401, "{}") }).people().person(7) }
    }

    @Test func thoseTheyOftenWorkWith() async throws {
        let http = web { a in
            if a.path == "person/7" { return Self.person(cast: [work("One", ["id": 1]), work("Two", ["id": 2]), work("Gone", ["id": 3])]) }
            guard a.path == "movie/1/credits" || a.path == "movie/2/credits" else { return nil }
            return ["cast": [["id": 7, "name": "Ann Actor", "order": 0], ["id": 8, "name": "Bo", "order": 1, "profile_path": "/b.jpg"], ["id": 9, "name": "Cy", "order": 2]],
                    "crew": [["id": 10, "name": "Di", "job": "Director", "department": "Directing"], ["id": 11, "name": "Ed", "job": "Editor", "department": "Editing"]]]
        }
        let people = browsing(http).people()
        let p = try #require(try await people.person(7))
        let row = try await people.collaborators(of: p)
        #expect(row.map(\.name) == ["Bo", "Cy", "Di"])
        #expect(row.last?.role == .director)
        #expect(row.first?.photo?.hasSuffix("/w185/b.jpg") == true)
        let asked = http.sent.count
        _ = try await people.collaborators(of: p)
        #expect(http.sent.count == asked)
    }
}

struct PeopleListTests {
    private static func popular(_ id: Int, _ department: String = "Acting", _ more: JSON.Object = [:]) -> JSON {
        .object(([
            "id": JSON(id), "name": .string("Person \(id)"), "known_for_department": .string(department), "profile_path": "/x.jpg",
            "known_for": [["id": 1, "title": "A film", "media_type": "movie", "vote_count": 500, "release_date": "2020-01-01", "poster_path": "/f.jpg"]],
        ] as JSON.Object).merging(more))
    }

    private static let manifest: JSON = ["computedAt": 1, "sources": ["trending", "tmdb", "consensus", "harbor"], "departments": ["Acting"], "countries": []]
    /// As service/scripts/rankings-lib.mjs writes them.
    private static let acting: JSON = [
        ["id": 5, "rank": 1, "name": "Zoë", "profilePath": "/z.jpg", "department": "Acting", "previousRank": 3, "delta": 2, "blendSources": ["trending", "tmdb"],
         "knownFor": [["id": 9, "title": "A show", "mediaType": "tv", "posterPath": nil, "releaseInfo": "2019"]]],
        ["id": 6, "rank": 2, "name": "Al", "profilePath": nil, "department": "Acting", "previousRank": nil, "delta": nil, "knownFor": []],
        ["id": 7, "rank": 3, "name": "Cy", "department": "Acting"],
    ]

    private static func service(_ up: Locked<Bool>) -> StubHTTP {
        web { a in
            if a.host == "api.themoviedb.org" { return nil }
            guard a.host == "service.test", up.withLock({ $0 }) else { return nil }
            switch a.path {
            case "/rank/manifest.json": return manifest
            case "/rank/trending-acting-all.json": return acting
            default: return nil
            }
        }
    }

    @Test func aListOfTheServices() async throws {
        let http = Self.service(Locked(true))
        let people = browsing(http).people(service: "https://service.test")
        #expect(await people.sources() == [.trending, .tmdb, .consensus])
        let list = try await people.list(.trending)
        #expect(list.origin == .service)
        #expect(list.people.map(\.name) == ["Zoë", "Al", "Cy"])
        #expect(list.people.map(\.movement) == [.moved(2), .new, nil])
        #expect(list.people[0].blend == [.trending, .tmdb])
        #expect(list.people[0].knownFor.map(\.id) == ["tmdb:tv:9"])
        #expect(list.people[0].knownFor.first?.type == "series")
        let asked = http.sent.count
        _ = try await people.list(.trending)
        #expect(http.sent.count == asked)
    }

    @Test func aKeptCopyStandsInForTwoWeeks() async throws {
        let up = Locked(true), saved = MemoryStore()
        _ = try await browsing(Self.service(up)).people(service: "https://service.test", saved: saved).list(.trending)
        up.withLock { $0 = false }
        let later = try await browsing(Self.service(up), clock: clock("2027-01-04T12:00:00Z")).people(service: "https://service.test", saved: saved).list(.trending)
        #expect(later.origin == .kept)
        #expect(later.people.count == 3)
        await #expect(throws: BrowseFailure.self) {
            try await browsing(Self.service(up), clock: clock("2027-01-06T12:00:00Z")).people(service: "https://service.test", saved: saved).list(.trending)
        }
    }

    @Test func tmdbItselfWhenTheServiceHasNone() async throws {
        let http = web { a in
            guard a.path == "person/popular" else { return nil }
            if a.page > 1 { return results([Self.popular(1), Self.popular(a.page * 10)]) }
            return results([
                Self.popular(1), Self.popular(2, "Directing"), Self.popular(3, "Acting", ["adult": true]), Self.popular(4, "Sound"),
                Self.popular(5, "Acting", ["known_for": [["id": 1, "title": "A film", "media_type": "movie", "vote_count": 50]]]),
                Self.popular(6, "Acting", ["known_for": [["id": 1, "title": "A film", "media_type": "movie", "vote_count": 900, "adult": true]]]),
            ])
        }
        let people = browsing(http).people(service: "https://service.test")
        let list = try await people.list(.tmdb)
        #expect(list.origin == .tmdb)
        #expect(list.people.map(\.id) == [1, 20, 30, 40, 50])
        #expect(list.people.map(\.rank) == [1, 2, 3, 4, 5])
        #expect(list.people[0].knownFor.first?.releaseInfo == "2020")
        #expect(await people.place(2, "Directing") == 1)
        #expect(await people.place(2, "Acting") == nil)
        #expect(await people.place(30, nil) == 3)
        #expect(http.sent.filter { $0.url.contains("person/popular") }.count == 5)
        await #expect(throws: BrowseFailure.unreachable) { try await people.list(.consensus) }
        await #expect(throws: BrowseFailure.noKey) { try await browsing(http, key: nil).people(service: "https://service.test").list(.tmdb) }
    }

    @Test func theBarCutsAListDownAndNumbersItAgain() {
        func one(_ id: Int, _ name: String, _ more: JSON.Object) -> RankedPerson { RankedPerson(.object((["id": JSON(id), "name": .string(name), "rank": JSON(id)] as JSON.Object).merging(more)), place: id, .acting)! }
        let all = [
            one(1, "Ann", ["country": "NO", "genreScores": ["Drama": 0.2]]), one(2, "Bo", ["genres": ["Comedy"]]),
            one(3, "Annika", ["country": "NO", "genreScores": ["Drama": 0.9, "War": 0]]),
        ]
        #expect(PeopleFilter()(all) == all)
        #expect(PeopleFilter(text: " ANN")(all).map(\.id) == [1, 3])
        #expect(PeopleFilter(genre: "Drama")(all).map(\.id) == [3, 1])
        #expect(PeopleFilter(genre: "Drama")(all).map(\.rank) == [1, 2])
        #expect(PeopleFilter(genre: "Comedy")(all).map(\.id) == [2])
        #expect(PeopleFilter(genre: "War")(all).isEmpty)
        #expect(PeopleFilter(country: "NO")(all).count == 2)
        #expect([1, 10, 11, 50, 100, 101].map(PeopleBand.init(rank:)) == [.ten, .ten, .twentyFive, .fifty, .hundred, .rest])
    }

    @Test func aKidIsShownNobody() async throws {
        let http = web { _ in Self.manifest }
        let people = browsing(http, profile: child(9)).people(service: "https://service.test")
        #expect(try await people.person(7) == nil)
        #expect(try await people.list(.trending).people.isEmpty)
        #expect(await people.sources().isEmpty)
        #expect(await people.place(1, nil) == nil)
        #expect(http.sent.isEmpty)
    }
}
