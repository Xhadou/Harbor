import Foundation
import Testing
@testable import HarborKit

/// The settings for how titles are told: names, stories, artwork, and who says what.
struct TitleLooksTests {
    private func options(_ json: String) throws -> BrowseOptions { BrowseOptions(settings: try JSON(parsing: json).object) }
    private func ok(_ text: String) -> HTTPResponse { HTTPResponse(status: 200, body: Data(text.utf8)) }

    @Test func anAnimeGoesByTheNameAskedFor() throws {
        let page = try JSON(parsing: #"{"data":[{"mal_id":1,"title":"Shingeki no Kyojin","title_english":"Attack on Titan","title_japanese":"進撃の巨人","type":"TV"},{"mal_id":2,"title":"Sousou no Frieren","type":"TV"}]}"#).object!
        #expect(Anime.parse(page).map(\.name) == ["Attack on Titan", "Sousou no Frieren"])
        #expect(Anime.parse(page, naming: .romaji).map(\.name) == ["Shingeki no Kyojin", "Sousou no Frieren"])
        #expect(Anime.parse(page, naming: .native).map(\.name) == ["進撃の巨人", "Sousou no Frieren"])
    }

    @Test func artworkIsTakenByLanguageThenByVotes() throws {
        #expect(!(try options("{}")).art.differs)
        #expect(!(try options(#"{"tmdbImageLangs":["English","Original"]}"#)).art.differs)
        #expect(try options(#"{"tmdbImageLangs":["English"],"tmdbLanguage":"de-DE"}"#).art.differs)
        let list = try JSON(parsing: #"[{"file_path":"/en","iso_639_1":"en","vote_average":9},{"file_path":"/fr1","iso_639_1":"fr","vote_average":2},{"file_path":"/fr2","iso_639_1":"fr","vote_average":5},{"file_path":"/ja","iso_639_1":"ja","vote_average":1},{"file_path":"/none","iso_639_1":null,"vote_average":8}]"#).array
        #expect(try options(#"{"tmdbImageLangs":["French","English"]}"#).art.best(list, original: "ja") == "/fr2")
        #expect(try options(#"{"tmdbImageLangs":["Original","English"]}"#).art.best(list, original: "ja") == "/ja")
        // One nobody made falls to the next.
        #expect(try options(#"{"tmdbImageLangs":["Korean","English"]}"#).art.best(list, original: "ja") == "/en")
        #expect(try options("{}").art.best([], original: "ja") == nil)
    }

    @Test func whatIsStillToComeIsToldByItsDateElseItsYear() {
        let now = 1_800_000_000_000 // January 2027
        #expect(comesLater(released: "2027-03-01T00:00:00.000Z", year: "2020", now: now))
        #expect(comesLater(released: "2027-03-01", year: nil, now: now))
        #expect(!comesLater(released: "2026-03-01", year: "2030", now: now))
        #expect(comesLater(released: nil, year: "2028", now: now))
        #expect(!comesLater(released: nil, year: "2027-", now: now) && !comesLater(released: nil, year: nil, now: now))
    }

    /// The names translated and the stories left in English, and the other way round.
    @Test func namesAndStoriesAreTranslatedApart() async throws {
        let http = StubHTTP { r in
            let en = r.url.contains("language=en-US")
            return HTTPResponse(status: 200, body: Data((en
                ? #"{"results":[{"id":1,"title":"The Film","original_title":"Der Film","original_language":"de","overview":"English story","poster_path":"/p"}]}"#
                : #"{"results":[{"id":1,"title":"Le Film","original_title":"Der Film","original_language":"de","overview":"Histoire","poster_path":"/p"}]}"#).utf8))
        }
        func first(_ settings: String) async throws -> Meta { try await TmdbBrowse(http: http, key: "k", options: options(settings)).trending("movie")[0].meta }
        var m = try await first(#"{"tmdbLanguage":"fr-FR"}"#)
        #expect(m.name == "Le Film" && m.description == "Histoire")
        m = try await first(#"{"tmdbLanguage":"fr-FR","translateDescriptions":false}"#)
        #expect(m.name == "Le Film" && m.description == "English story")
        m = try await first(#"{"tmdbLanguage":"fr-FR","translateTitles":false}"#)
        #expect(m.name == "Der Film" && m.description == "Histoire")
        m = try await first(#"{"tmdbLanguage":"fr-FR","translateTitles":false,"translateDescriptions":false}"#)
        #expect(m.name == "Der Film" && m.description == "English story")
    }

    @Test func aTitlesPageIsTranslatedFromOneAnswer() async throws {
        let http = StubHTTP { r in
            HTTPResponse(status: 200, body: Data(#"{"title":"The Film","overview":"English","original_language":"de","backdrop_path":"/b","translations":{"translations":[{"iso_639_1":"pt","iso_3166_1":"PT","data":{"title":"O Filme PT","overview":"História"}},{"iso_639_1":"pt","iso_3166_1":"BR","data":{"title":"","overview":"Historia BR"}}]},"images":{"logos":[{"file_path":"/en.png","iso_639_1":"en"},{"file_path":"/pt.svg","iso_639_1":"pt","vote_average":9},{"file_path":"/pt.png","iso_639_1":"pt"}]}}"#.utf8))
        }
        let t = Tmdb(http: http), film = Meta(id: "tmdb:movie:1", type: "movie", name: "The Film")
        let brazil = try #require(await t.extras("k", film, options: options(#"{"tmdbLanguage":"pt-BR","tmdbImageLangs":["Portuguese"]}"#)))
        #expect(brazil.overview == "Historia BR" && brazil.translatesOverview && brazil.name == "The Film" && !brazil.translatesName)
        #expect(brazil.logo?.hasSuffix("/pt.png") == true)
        let plain = try #require(await t.extras("k", film))
        #expect(plain.overview == "English" && !plain.translatesOverview && plain.logo == nil)
        #expect(http.sent.last?.url.contains("translations") == false && http.sent.last?.url.contains("images") == false)
    }

    // MARK: Who says what

    private func addon(_ base: String, _ name: String) -> Addon {
        Addon(base: base, name: name, resources: [.init(name: "meta", types: ["movie", "series"], prefixes: nil)], catalogs: [])
    }

    @Test func eachPartComesFromTheFirstSourceThatHasIt() async throws {
        let http = StubHTTP { r in
            HTTPResponse(status: 200, body: Data((r.url.hasPrefix("https://one")
                ? #"{"meta":{"id":"tt1","type":"series","name":"One","description":"","videos":[{"id":"tt1:1:1","season":1,"episode":1}]}}"#
                : #"{"meta":{"id":"tt1","type":"series","name":"Two","description":"From two","logo":"l2"}}"#).utf8))
        }
        let addons = [addon("https://one", "First"), addon("https://two", "Second")]
        var tmdb = TitleExtras(cast: [], related: [])
        tmdb.name = "Theirs"; tmdb.overview = "From TMDB"
        let start = Meta(id: "tt1", type: "series", name: "Card")

        #expect(!MetaSources([:], addons: addons, tmdb: true).strict)
        var settings: JSON.Object = ["addonOnlyMetadata": true]
        let plain = MetaSources(settings, addons: addons, tmdb: true)
        #expect(plain.chain(.title).map(\.name) == ["First", "Second", "TMDB"] && plain.chain(.episodes).map(\.name) == ["First", "Second"])
        var got = await plain.resolve(start, client: AddonClient(http: http), tmdb: tmdb)
        #expect(got.name == "One" && got.description == "From two" && got.logo == "l2" && got.videos.count == 1)

        let ids = plain.chain(.title).map(\.id)
        settings["metadataSources"] = MetaSources.placing(settings, .title, [ids[2], ids[1], ids[0]])
        settings["metadataSources"] = MetaSources.placing(settings, .cast, ["tmdb", "addon:gone"])
        let placed = MetaSources(settings, addons: addons, tmdb: true)
        got = await placed.resolve(start, client: AddonClient(http: http), tmdb: tmdb)
        #expect(got.name == "Theirs" && got.description == "From two")
        // One that is no longer installed takes no place, one never placed comes last.
        #expect(placed.chain(.cast).map(\.name) == ["TMDB", "First", "Second"] && placed.tmdbLeads(.cast))
        // Without the key TMDB is no source at all.
        #expect(MetaSources(settings, addons: addons, tmdb: false).chain(.title).map(\.name) == ["Second", "First"])
        // An address may hold a key: only its hash is ever written.
        #expect(ids[0].count == 6 + 64 && !ids[0].contains("one"))
    }

    @Test func strictlyOnlyWhatIsInstalledIsAsked() async throws {
        let http = StubHTTP { _ in HTTPResponse(status: 404, body: Data()) }
        await #expect(throws: (any Error).self) { try await AddonClient(http: http).meta([addon("https://one", "First")], type: "movie", id: "tt1", name: "x", strict: true) }
        #expect(http.sent.map(\.url) == ["https://one/meta/movie/tt1.json"])
    }

    // MARK: The big picture

    private func trackers(_ http: StubHTTP) -> Trackers { Trackers(store: MemoryStore(), secrets: MemoryStore(), version: "test", primary: { "me" }, http: http, malApp: "") }

    @Test func theBigPictureTakesFilmsAndShowsByTurns() async throws {
        let http = StubHTTP { r in
            if r.url.contains("simkl.in") { return HTTPResponse(status: 200, body: Data(#"{"movies":[{"title":"M","ids":{"imdb":"tt1"},"release_date":"01/02/2024"},{"title":"No id","ids":{}}],"tv":[{"title":"S","ids":{"imdb":"tt2"}}]}"#.utf8)) }
            let film = r.url.contains("/movie/")
            return HTTPResponse(status: 200, body: Data((film
                ? #"{"results":[{"id":1,"title":"A","original_language":"en","backdrop_path":"/a"},{"id":2,"title":"B","original_language":"ko","backdrop_path":"/b"},{"id":3,"title":"C","original_language":"en"}]}"#
                : #"{"results":[{"id":4,"name":"D","original_language":"ja","backdrop_path":"/d"}]}"#).utf8))
        }
        func hero(_ feed: HeroFeed, _ settings: String) async throws -> [String] {
            await Browsing(profile: nil, settings: try JSON(parsing: settings).object, tmdbKey: "k", http: http).hero(feed, profile: "me", trackers: trackers(http), outside: http).map(\.name)
        }
        #expect(try await hero(.trending, "{}") == ["A", "D", "B"])
        #expect(try await hero(.trending, #"{"homeLanguages":["en"]}"#) == ["A"])
        #expect(try await hero(.simkl, "{}") == ["M", "S"])
        #expect(try await hero(.classic, "{}").isEmpty)
        // Nobody is signed in there: Home's own rows fill it.
        #expect(try await hero(.trakt, "{}").isEmpty)
    }
}

extension TitleLooksTests {
    @Test func theLanguageATitleWasMadeInIsAskedForEachOnce() async throws {
        let http = StubHTTP { r in
            if r.url.contains("/tt3?") { return HTTPResponse(status: 404, body: Data()) }
            if r.url.contains("/tt2?") { return HTTPResponse(status: 200, body: Data(#"{"movie_results":[]}"#.utf8)) }
            return HTTPResponse(status: 200, body: Data(#"{"movie_results":[{"id":1,"title":"A","original_language":"ko"}],"original_language":"ja"}"#.utf8))
        }
        let b = Browsing(profile: nil, settings: nil, tmdbKey: "k", http: http)
        let many = (10..<200).map { ("tt\($0 * 100 + 11)", "movie") }
        let got = await b.languages(of: [("tt1", "movie"), ("tt2", "movie"), ("tt3", "movie"), ("tmdb:tv:5", "series")] + many)
        #expect(got["tt1"] == "ko" && got["tt2"] == "" && got["tt3"] == nil && got["tmdb:tv:5"] == "ja" && got.count == 193)
    }

    /// MyAnimeList's own name for an anime is the romaji one; an empty other name is none.
    @Test func anAnimeOnMyAnimeListIsNamedAsChosen() throws {
        let one = try #require(try JSON(parsing: #"{"title":"Sousou no Frieren","alternative_titles":{"en":"Frieren","ja":"葬送のフリーレン"}}"#).object)
        #expect([AnimeNaming.english, .romaji, .native].map { $0.ofMal(one) } == ["Frieren", "Sousou no Frieren", "葬送のフリーレン"])
        let bare = try #require(try JSON(parsing: #"{"title":"Ippo","alternative_titles":{"en":"","ja":""}}"#).object)
        #expect([AnimeNaming.english, .romaji, .native].map { $0.ofMal(bare) } == ["Ippo", "Ippo", "Ippo"])
    }
}
