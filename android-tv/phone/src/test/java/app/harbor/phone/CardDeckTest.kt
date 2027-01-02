package app.harbor.phone

import app.harbor.core.library.LibraryKind
import app.harbor.core.library.LibraryView
import app.harbor.phone.base.CardDeck
import app.harbor.phone.base.CardLift
import app.harbor.phone.base.DeckSource
import app.harbor.phone.base.Page
import app.harbor.phone.base.PhoneTab
import app.harbor.phone.base.Way
import app.harbor.phone.base.forViewer
import app.harbor.phone.look.turnsTo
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

    /**
     * Only a pull that began on the card closes it, so one long pull from the full view doesn't go through to the page below.
     * Speeds are in dp a second, and above nothing on the way down.
     */
    @Test fun onlyACardIsPulledAway() {
        assertTrue(CardLift.closes(pull = 45f, speed = 0f, began = 0f))
        assertFalse(CardLift.closes(pull = 30f, speed = 0f, began = 0f))
        assertFalse(CardLift.closes(pull = 90f, speed = 1_500f, began = 400f))
    }

    /** Nothing snaps back into place, so a card is often left a hair drawn up: it is still a card to whoever pulls it. */
    @Test fun aCardBarelyDrawnUpStillCloses() {
        assertTrue(CardLift.closes(pull = 45f, speed = 0f, began = 20f))
        assertFalse(CardLift.closes(pull = 45f, speed = 0f, began = 60f))
    }

    /** A short quick flick: little way pulled at the moment of letting go. Thrown back up, it stays. */
    @Test fun aCardIsFlickedAway() {
        assertTrue(CardLift.closes(pull = 15f, speed = 1_560f, began = 0f))
        assertFalse(CardLift.closes(pull = 15f, speed = 200f, began = 0f))
        assertFalse(CardLift.closes(pull = 45f, speed = -800f, began = 0f))
    }

    /** A row follows the cards only to a poster that isn't wholly seen: one that is, stays where it is. */
    @Test fun theRowComesToAPosterOutOfSight() {
        assertTrue(CardLift.unseen(at = 350, size = 120, from = -20, to = 400))
        assertTrue(CardLift.unseen(at = -30, size = 120, from = -20, to = 400))
        assertFalse(CardLift.unseen(at = 100, size = 120, from = -20, to = 400))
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

    @Test fun leavingAPageOpenedFromACardBringsTheCardBack() {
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

    /** Back goes the way a pull does: from a card that is drawn up to the card, and from there to the page. */
    @Test fun backFromACardDrawnUpIsTheCard() {
        val way = Way()
        way.deals(source(films("a", "b")), "b")
        way.deck = way.deck?.copy(lift = 300f, full = true)
        way.back()
        assertEquals(0f, way.deck?.lift)
        assertEquals(false, way.deck?.full)
        assertEquals("b", way.deck?.shown?.id)
        way.deck = way.deck?.copy(lift = 20f)
        way.back()
        assertNull(way.deck)
    }

    /** However far it was drawn up. */
    @Test fun aPageOpenedFromACardDrawnUpLeadsBackToIt() {
        val way = Way()
        way.deals(source(films("a", "b")), "a")
        way.deck = way.deck?.copy(lift = 140f)
        way.open(Page.Title(film("z")))
        assertNull(way.deck)
        way.back()
        assertEquals(140f, way.deck?.lift)
        assertEquals("r", way.deckSource?.row)
    }

    @Test fun aRowThatGoesOnKeepsACardDrawnUp() {
        assertEquals(140f, CardDeck.of(films("a", "b"), "b", "r")!!.copy(lift = 140f).takes(films("x", "b")).lift)
    }

    @Test fun anotherTabHasNoCard() {
        val way = Way()
        way.deals(source(films("a")), "a")
        way.turn(PhoneTab.Library)
        assertNull(way.deck)
    }

    /** A small card is all picture, so that none of its words show in it; a large one none of it. */
    @Test fun thePictureOverACard() {
        for ((grown, cover) in listOf(-0.02f to 1f, 0f to 1f, 0.3f to 1f, 0.5f to 0.5f, 0.7f to 0f, 1f to 0f)) assertEquals(cover, CardLift.cover(grown), 0.001f)
    }

    /** The big picture of a page turns to the title whose card is shown, the shorter way round. */
    @Test fun theBigPictureGoesWithItsCards() {
        assertEquals(1, turnsTo(at = 0, to = 1, count = 5))
        assertEquals(-1, turnsTo(at = 0, to = 4, count = 5))
        assertEquals(0, turnsTo(at = 2, to = 2, count = 5))
        assertEquals(1, turnsTo(at = 4, to = 0, count = 5))
    }
}
