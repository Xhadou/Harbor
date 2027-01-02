package app.harbor.phone

import app.harbor.core.library.LibraryKind
import app.harbor.core.library.LibraryView
import app.harbor.phone.base.CardDeck
import app.harbor.phone.base.CardDrag
import app.harbor.phone.base.DeckSource
import app.harbor.phone.base.Page
import app.harbor.phone.base.PhoneTab
import app.harbor.phone.base.Way
import app.harbor.phone.base.forViewer
import app.harbor.tv.Meta
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class CardDeckTest {
    private fun film(id: String) = Meta(id = id, type = "movie", name = id)
    private fun films(vararg ids: String) = ids.map(::film)
    private fun source(titles: List<Meta>) = DeckSource("r", { titles })

    @Test fun deckStartsAtTheTappedTitle() {
        assertEquals(1, CardDeck.of(films("a", "b", "c"), "b", "r")?.index)
        assertNull(CardDeck.of(films("a"), "z", "r"))
    }

    @Test fun newTitlesKeepTheShownOne() {
        var deck = CardDeck.of(films("a", "b"), "b", "r")!!
        deck = deck.takes(films("x", "a", "b", "c"))
        assertEquals("b", deck.shown.id)
        assertEquals(4, deck.titles.size)
        deck = deck.takes(films("x"))
        assertEquals("x", deck.shown.id)
        assertEquals("x", deck.takes(emptyList()).shown.id)
    }

    @Test fun dragsMeanWhatTheySay() {
        assertEquals(CardDrag.End.Stay, CardDrag.end(300f, 200f, 400f, 800f))
        assertEquals(CardDrag.End.Open, CardDrag.end(10f, -200f, -210f, 800f))
        assertEquals(CardDrag.End.Close, CardDrag.end(5f, 60f, 400f, 800f))
        assertEquals(CardDrag.End.Stay, CardDrag.end(0f, 60f, 90f, 800f))
    }

    /** Drawn far and then flicked the other way: it is meant to stay. A finger that only shifts as it lifts takes nothing back. */
    @Test fun aFlickBackTakesItBack() {
        assertEquals(CardDrag.End.Stay, CardDrag.end(0f, 400f, 250f, 800f))
        assertEquals(CardDrag.End.Stay, CardDrag.end(0f, -300f, -150f, 800f))
        assertEquals(CardDrag.End.Close, CardDrag.end(0f, 300f, 285f, 800f))
    }

    @Test fun theWatchlistCardShowsTheWholeList() {
        assertFalse(LibraryView(kind = LibraryKind.movie, hideWatched = true).everything.isNarrowed)
    }

    @Test fun lockClosesTheDeck() {
        val way = Way()
        assertTrue(way.deals(source(films("a", "b")), "a"))
        way.leave { true }
        assertNull(way.deck)
    }

    @Test fun aChildHasNoDeck() {
        assertNull(source(films("a")).forViewer(kid = true))
        assertNotNull(source(films("a")).forViewer(kid = false))
    }

    @Test fun backClosesTheCard() {
        val way = Way()
        way.deals(source(films("a", "b")), "a")
        assertTrue(way.canGoBack)
        way.back()
        assertNull(way.deck)
        assertTrue(way.way(PhoneTab.Home).isEmpty())
    }

    @Test fun closingTheFullPageBringsTheCardBack() {
        val way = Way()
        way.deals(source(films("a", "b")), "b")
        val deck = way.deck
        way.open(Page.Title(film("b")))
        assertNull(way.deck)
        way.back()
        assertEquals(deck, way.deck)
        way.startOver()
        assertNull(way.deck)
    }

    @Test fun anotherTabHasNoCard() {
        val way = Way()
        way.deals(source(films("a")), "a")
        way.turn(PhoneTab.Library)
        assertNull(way.deck)
    }
}
