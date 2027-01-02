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

    /// A drag that began on the card: a fifth of the way up is meant, and however hard it is thrown it stops at the top of the full view.
    @Test(arguments: [(60.0, 0.0), (100.0, 400.0), (1200.0, 400.0), (-80.0, 0.0)] as [(CGFloat, CGFloat)]) func aCardDrawnUp(aim: CGFloat, rests: CGFloat) {
        #expect(CardLift.rest(aim: aim, began: 0, rise: 400) == rests)
    }

    /// A drag that began on the full view at its top: back to the card, or on down the page.
    @Test(arguments: [(350.0, 400.0), (300.0, 0.0), (-200.0, 0.0), (700.0, 700.0)] as [(CGFloat, CGFloat)]) func theFullViewDrawnDown(aim: CGFloat, rests: CGFloat) {
        #expect(CardLift.rest(aim: aim, began: 400, rise: 400) == rests)
    }

    /// Further down the page, going back up stops at its top: another pull takes it to the card.
    @Test(arguments: [(100.0, 400.0), (1100.0, 1100.0)] as [(CGFloat, CGFloat)]) func thePageScrolledBackUp(aim: CGFloat, rests: CGFloat) {
        #expect(CardLift.rest(aim: aim, began: 900, rise: 400) == rests)
    }

    /// Only a pull that began on the card closes it, so one long pull from the full view doesn't go through to the page below.
    /// The speed is the scroll view's own, in points a millisecond, and below nothing on the way down.
    @Test func onlyACardIsPulledAway() {
        #expect(CardLift.closes(pull: 45, speed: 0, began: 0))
        #expect(!CardLift.closes(pull: 30, speed: 0, began: 0))
        #expect(!CardLift.closes(pull: 90, speed: -1.5, began: 400))
    }

    /// A short quick flick, as a simulator reported them: little way pulled at the moment of letting go.
    @Test func aCardIsFlickedAway() {
        #expect(CardLift.closes(pull: 14.7, speed: -1.56, began: 0))
        #expect(!CardLift.closes(pull: 14.7, speed: -0.2, began: 0))
        #expect(!CardLift.closes(pull: 4, speed: -1.5, began: 0))
    }

    /// A row follows the cards only to a poster that isn't wholly seen: one that is, stays where it is.
    @Test func theRowComesToAPosterOutOfSight() {
        let window = CGRect(x: 0, y: 0, width: 400, height: 800)
        #expect(CardLift.unseen(nil, in: window))
        #expect(CardLift.unseen(CGRect(x: 350, y: 300, width: 120, height: 180), in: window))
        #expect(!CardLift.unseen(CGRect(x: 100, y: 300, width: 120, height: 180), in: window))
    }

    /// Cards swiped on to a title far along the row: closed, they need its poster there to go back into.
    /// Its own way: a deck in the app's would keep every trailer pressed beside this one from opening.
    @Test func theRowUnderTheCardsComesToTheTitleInTheMiddle() async throws {
        let titles = (0..<20).map { film("far\($0)") }, deck = DeckSource(row: "far", titles: { titles }), way = Way()
        let window = System.window?.bounds ?? CGRect(x: 0, y: 0, width: 402, height: 874)
        let row = ScrollView(.horizontal) { LazyHStack { ForEach(titles) { t in Color.red.frame(width: 120, height: 180).opensCard(t, from: deck) } } }
        let drawn = Drawn(row.modifier(FollowsCards(row: "far", way: way)), window.size)
        defer { drawn.leaves() }
        try await Task.sleep(for: .milliseconds(300))
        way.deals(deck, at: "far0")
        try await Task.sleep(for: .milliseconds(100))
        way.deck?.index = 12
        try await Task.sleep(for: .milliseconds(600))
        let frame = Way.shared.posters["far|far12"]?.frame
        #expect(!CardLift.unseen(frame, in: CGRect(origin: .zero, size: window.size)), "\(String(describing: frame))")
    }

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

    @Test func aChildGetsNoLargeFirstTitle() {
        let all = films("a", "b", "c", "d")
        #expect(WallHead.feature(all, child: true).head == nil)
        #expect(WallHead.feature(all, child: true).rest.count == 4)
        #expect(WallHead.feature(all).head?.id == "a")
    }

    @Test("A small card is all picture, a large one none of it", arguments: [(0, 1), (0.3, 1), (0.5, 0.5), (0.7, 0), (1, 0), (-0.02, 1)] as [(CGFloat, CGFloat)])
    func thePictureOverACard(grown: CGFloat, cover: CGFloat) {
        #expect(abs(CardLift.cover(grown: grown) - cover) < 0.001)
    }
}
