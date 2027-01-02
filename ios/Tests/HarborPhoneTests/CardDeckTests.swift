import SwiftUI
import Testing
@testable import HarborKit
@testable import HarborPhone

@MainActor
struct CardDeckTests {
    private func film(_ id: String) -> TitleRef { TitleRef(id: id, type: "movie", name: id) }
    private func films(_ ids: String...) -> [TitleRef] { ids.map(film) }
    private func source(_ titles: [TitleRef]) -> DeckSource { DeckSource(row: "r", titles: { titles }) }

    @Test func deckStartsAtTheTappedTitle() {
        let deck = CardDeck(titles: films("a", "b", "c"), at: "b", row: "r")
        #expect(deck?.index == 1)
        #expect(CardDeck(titles: films("a"), at: "z", row: "r") == nil)
    }

    @Test func newTitlesKeepTheShownOne() {
        var deck = CardDeck(titles: films("a", "b"), at: "b", row: "r")!
        deck.takes(films("x", "a", "b", "c"))
        #expect(deck.shown == "b")
        #expect(deck.titles.count == 4)
        deck.takes(films("x"))
        #expect(deck.shown == "x")
        deck.takes([])
        #expect(deck.shown == "x")
    }

    @Test func oneTitleDeck() {
        let deck = CardDeck(titles: films("a"), at: "a", row: "r")!
        #expect(deck.index == 0 && deck.shown == "a")
    }

    @Test func sidewaysDragStays() { #expect(CardDrag.end(moved: CGSize(width: 300, height: 200), predicted: CGSize(width: 600, height: 400), height: 800) == .stay) }
    @Test func longPullUpOpens() { #expect(CardDrag.end(moved: CGSize(width: 10, height: -200), predicted: CGSize(width: 10, height: -210), height: 800) == .open) }
    @Test func flickDownCloses() { #expect(CardDrag.end(moved: CGSize(width: 5, height: 60), predicted: CGSize(width: 5, height: 400), height: 800) == .close) }
    @Test func smallDragStays() { #expect(CardDrag.end(moved: CGSize(width: 0, height: 60), predicted: CGSize(width: 0, height: 90), height: 800) == .stay) }

    /// Drawn far and then flicked the other way: it is meant to stay.
    @Test(arguments: [(400.0, 250.0), (-300.0, -150.0)]) func aFlickBackTakesItBack(moved: Double, predicted: Double) {
        #expect(CardDrag.end(moved: CGSize(width: 0, height: moved), predicted: CGSize(width: 0, height: predicted), height: 800) == .stay)
    }

    /// A finger that shifts a little as it lifts takes nothing back.
    @Test func aSmallShiftOnLiftingStillCloses() { #expect(CardDrag.end(moved: CGSize(width: 0, height: 300), predicted: CGSize(width: 0, height: 285), height: 800) == .close) }

    @Test func theWatchlistCardShowsTheWholeList() {
        var view = LibraryView()
        view.kind = .movie; view.hideWatched = true
        #expect(!view.everything.isNarrowed)
    }

    @Test func lockClosesTheDeck() {
        let way = Way()
        way.deals(source(films("a", "b")), at: "a")
        #expect(way.deck != nil)
        way.leave([.movies])
        #expect(way.deck == nil)
    }

    @Test func aChildHasNoDeck() {
        let app = AppModel()
        app.browse = BrowseSession(profile: Profile(syncId: "k", name: "Kid", color: "#fff", isPrimary: false, kid: true), profiles: [], settings: nil, descriptors: [], tmdbKey: "key", watched: [], model: app,
                                   service: "http://127.0.0.1:1", http: Held(open: true))
        let way = Way()
        way.app = app
        #expect(!way.mayDeal)
    }

    @Test func closingTheFullPageBringsTheCardBack() {
        let way = Way()
        way.deals(source(films("a", "b")), at: "b")
        let deck = way.deck
        way.steps[way.tab] = [Step(what: .page(.title(film("b"))), deck: deck)]
        way.deck = nil
        way.back()
        #expect(way.deck == deck)
        way.startOver()
        #expect(way.deck == nil)
    }

    private func onHome(_ way: Way, _ deck: CardDeck?) { way.steps[.home] = [Step(what: .page(.title(film("b"))), deck: deck)] }

    @Test func emptyingTheWayBringsNoCards() {
        let way = Way()
        onHome(way, CardDeck(titles: films("a", "b"), at: "b", row: "r"))
        way.steps[.home] = []
        #expect(way.deck == nil)
    }

    @Test func aCollectionOfAnAddonDealsNoCard() {
        var set = film("a")
        set.members = []
        let way = Way()
        way.deals(source([set, film("b")]), at: "a")
        #expect(way.deck == nil)
    }

    @Test func aLockLeavesTheWholeOfTheRowAboutWhatWasWatched() {
        let way = Way()
        way.steps[.home] = [Step(what: .page(.list(.home(Because.key, title: "Because you watched a"))))]
        way.leave([.movies])
        #expect(way.steps[.home]?.isEmpty == true)
    }

    @Test func aLinkTakesTheCardsWithIt() {
        let app = AppModel()
        let way = Way()
        way.follow(app)
        way.deals(source(films("a", "b")), at: "a")
        app.open(Page.people)
        #expect(way.deck == nil)
        way.back()
        #expect(way.deck?.shown == "a")
    }

    @Test func aCardComesBackWithItsOwnRow() {
        let way = Way()
        way.deals(source(films("a", "b")), at: "a")
        let mine = way.deck
        way.steps[.home] = [Step(what: .page(.title(film("a"))), deck: mine, source: DeckSource(row: "r", titles: { [] }))]
        way.deck = nil
        way.deals(DeckSource(row: "other", titles: { [self.film("z")] }), at: "z")
        way.deck = nil
        way.back()
        #expect(way.deck == mine)
        #expect(way.deckSource?.row == "r")
    }

    @Test func onlyAPullThatBeganAtTheTopGoesBack() {
        var pull = PullBack()
        pull.touched(at: 200)
        #expect(!pull.goes(at: -150))
        pull.ended()
        #expect(!pull.goes(at: -150))
        pull.touched(at: 0)
        #expect(!pull.goes(at: -60))
        #expect(pull.goes(at: -150))
    }

    @Test func aChildGetsNoLargeFirstTitle() {
        let all = films("a", "b", "c", "d")
        #expect(WallHead.feature(all, child: true).head == nil)
        #expect(WallHead.feature(all, child: true).rest.count == 4)
        #expect(WallHead.feature(all).head?.id == "a")
    }
}
