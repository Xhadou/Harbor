import Foundation
import Testing
@testable import HarborKit

struct CardMarksTests {
    @Test func theRulesReadTheReleasedFieldsAndTheirDefaults() {
        let plain = CardRules(nil)
        #expect(plain.status && plain.award == .badge && plain.ribbon == nil && plain.bookmark == .topEnd)
        #expect(plain.scores.contains(.imdb) && plain.scores.contains(.rt) && !plain.scores.contains(.metacritic))
        let s: JSON.Object = ["cardAwardDisplay": "tabs", "awardTabPosition": "top", "top10Ribbon": true, "top10RibbonSide": "left", "watchlistBadge": "off",
                              "showImdbBadge": false, "showMetacriticBadge": true]
        let r = CardRules(s)
        #expect(r.award == .tabs && r.tab == .top && r.ribbon == .left && r.bookmark == nil)
        #expect(!r.scores.contains(.imdb) && r.scores.contains(.metacritic) && r.wantsMdbList)
    }

    @Test func wideCardsLayTheirOwnSetOverTheSharedOne() {
        let s: JSON.Object = ["showDubBadge": true, "showCardBadges": false, "tvCardOptions": ["showDubBadge": false]]
        #expect(CardRules(s).dub && !CardRules(s, wide: true).dub)
        #expect(!CardRules(s, wide: true).status)
    }

    @Test func aPosterCarriesOneBadge() {
        let award = CardAward.classic("oscar", wins: 2)
        #expect(award.label == "2 Oscars")
        #expect(CardAward.classic("cannes", wins: 1).label == "Cannes")
        var r = CardRules()
        #expect(CardBadge.one(status: nil, award: award, dub: true, rules: r) == .award(award))
        r.award = .tabs
        #expect(CardBadge.one(status: nil, award: award, dub: true, rules: r) == .dub)
        r.dub = false
        #expect(CardBadge.one(status: nil, award: award, dub: true, rules: r) == nil)
    }

    @Test func mdblistAnswersForManyTitlesAtOnce() throws {
        let j = try JSON(parsing: #"[{"ids":{"imdb":"tt1"},"score":81,"ratings":[{"source":"metacritic","value":74},{"source":"letterboxd","value":4.1},{"source":"trakt","value":0}]},{"title":"no id"}]"#)
        let found = MdbListScores.read(j)
        #expect(Set(found.keys) == ["tt1"])
        #expect(Set(found["tt1"]!.map(\.source)) == [.metacritic, .letterboxd, .mdblist])
    }

    @Test func postersStayWithinTheirBounds() {
        #expect(PosterShape(["posterScale": 9, "posterRadius": -3]).scale == 1.5)
        #expect(PosterShape(["posterScale": 9, "posterRadius": -3]).radius == 0)
        #expect(PosterShape(nil) == PosterShape())
    }

    @Test func aTmdbPictureIsAskedForInTheSizeItNeeds() {
        let u = "https://image.tmdb.org/t/p/w500/a.jpg"
        #expect(PosterQuality.max.address(u) == "https://image.tmdb.org/t/p/original/a.jpg")
        #expect(heroArt(u, full: false) == "https://image.tmdb.org/t/p/w1280/a.jpg")
        #expect(heroArt("https://x.test/a.jpg", full: true) == "https://x.test/a.jpg")
        #expect(episodeStill("https://episodes.metahub.space/tt1/1/1/w300.jpg", sharp: true) == "https://episodes.metahub.space/tt1/1/1/w780.jpg")
    }

    @Test func aPreviewOpensSoonerRightAfterAnother() {
        #expect(CardPreviewRules.wait(since: nil) == CardPreviewRules.rest)
        #expect(CardPreviewRules.wait(since: 0.5) == CardPreviewRules.next)
        #expect(CardPreviewRules.wait(since: 5) == CardPreviewRules.rest)
    }
}

struct AwardIconPacksTests {
    @Test func theLatestPackLeadsAndAnOwnIconOverAll() {
        var p = AwardIconPacks()
        p.install(.init(name: "A", icons: ["oscar": "a", "emmy": "ae"]))
        p.install(.init(name: "B", icons: ["oscar": "b", "emmy": ""]))
        #expect(p.icon("oscar") == "b" && p.icon("emmy") == "ae")
        p.custom["oscar"] = "own"
        #expect(p.icon("oscar") == "own")
        let back = AwardIconPacks(p.text)
        #expect(back.icon("oscar") == "own" && back.packs.map(\.name) == ["A", "B"])
        p.install(.init(name: "A", icons: ["oscar": "a2"]))
        #expect(p.packs.map(\.name) == ["B", "A"])
    }

    @Test func aFileIsKnownByItsName() {
        #expect(AwardIconPacks.award(file: "oscar.png") == "oscar")
        #expect(AwardIconPacks.award(file: "Golden Globe.svg") == "golden_globe")
        #expect(AwardIconPacks.award(file: "holiday.png") == nil)
    }

    @Test func aBrokenArchiveHasNothingInIt() { #expect(ZipFile.entries(Data([1, 2, 3])).isEmpty) }
}

struct EpisodeExtrasTests {
    @Test func hiddenEpisodesAreKeptPerProfileAndTitle() {
        let store = MemoryStore(), a = HiddenEpisodes(store, profile: "a")
        let e = Video(id: "tt1:1:2", season: 1, episode: 2)
        a.set("tt1", e, hidden: true)
        #expect(a.of("tt1") == ["1:2"] && a.of("tt2").isEmpty)
        #expect(HiddenEpisodes(store, profile: "b").of("tt1").isEmpty)
        a.set("tt1", e, hidden: false)
        #expect(a.of("tt1").isEmpty)
    }

    @Test func theStoryArcsAreTheGroupingWithMostParts() throws {
        #expect(StoryArc.pick([["id": "x", "type": 5, "group_count": 3], ["id": "y", "type": 5, "group_count": 9], ["id": "z", "type": 1, "group_count": 20]]) == "y")
        let o = try JSON(parsing: #"{"groups":[{"id":"2","name":"Second","order":2,"episodes":[{"season_number":1,"episode_number":3,"order":0}]},{"id":"1","name":"First","order":1,"episodes":[{"season_number":1,"episode_number":2,"order":1},{"season_number":1,"episode_number":1,"order":0}]},{"id":"3","name":"None","order":3,"episodes":[]}]}"#).object!
        let arcs = StoryArc.read(o)
        #expect(arcs.map(\.name) == ["First", "Second"])
        #expect(arcs[0].episodes == ["1:1", "1:2"])
    }
}
