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
}
