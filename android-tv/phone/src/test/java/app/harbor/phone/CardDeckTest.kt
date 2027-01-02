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

    /** A drag that began on the card: a fifth of the way up is meant, and however hard it is thrown it stops at the top of the full view. */
    @Test fun aCardDrawnUp() {
        for ((aim, rests) in listOf(60f to 0f, 100f to 400f, 1200f to 400f, -80f to 0f)) assertEquals(rests, CardLift.rest(aim, began = 0f, rise = 400f))
    }

    /** A drag that began on the full view at its top: back to the card, or on down the page. */
    @Test fun theFullViewDrawnDown() {
        for ((aim, rests) in listOf(350f to 400f, 300f to 0f, -200f to 0f, 700f to 700f)) assertEquals(rests, CardLift.rest(aim, began = 400f, rise = 400f))
    }

    /** Further down the page, going back up stops at its top: another pull takes it to the card. */
    @Test fun thePageScrolledBackUp() {
        for ((aim, rests) in listOf(100f to 400f, 1100f to 1100f)) assertEquals(rests, CardLift.rest(aim, began = 900f, rise = 400f))
    }

    /** Only a pull that began on the card closes it, so one long pull from the full view doesn't go through to the page below. */
    @Test fun onlyACardIsPulledAway() {
        assertTrue(CardLift.closes(pull = 90f, began = 0f))
        assertFalse(CardLift.closes(pull = 30f, began = 0f))
        assertFalse(CardLift.closes(pull = 90f, began = 400f))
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

    /** Back goes the way a pull does: from the full view to the card, and from there to the page. */
    @Test fun backFromTheFullViewIsTheCard() {
        val way = Way()
        way.deals(source(films("a", "b")), "b")
        way.deck = way.deck?.copy(full = true)
        way.back()
        assertEquals(false, way.deck?.full)
        assertEquals("b", way.deck?.shown?.id)
        way.back()
        assertNull(way.deck)
    }

    @Test fun aPageOpenedFromTheFullViewLeadsBackToIt() {
        val way = Way()
        way.deals(source(films("a", "b")), "a")
        way.deck = way.deck?.copy(full = true)
        way.open(Page.Title(film("z")))
        assertNull(way.deck)
        way.back()
        assertEquals(true, way.deck?.full)
        assertEquals("r", way.deckSource?.row)
    }

    @Test fun aRowThatGoesOnKeepsTheFullView() {
        assertTrue(CardDeck.of(films("a", "b"), "b", "r")!!.copy(full = true).takes(films("x", "b")).full)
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

    /** Over the big picture, which has words of its own, they are gone well before they are small. */
    @Test fun theCardsOverTheBigPicture() {
        for ((grown, solid) in listOf(0f to 0f, 0.35f to 0f, 0.575f to 0.5f, 0.8f to 1f, 1f to 1f)) assertEquals(solid, CardLift.faded(grown), 0.001f)
    }

    /** The big picture of a page turns to the title whose card is shown, the shorter way round. */
    @Test fun theBigPictureGoesWithItsCards() {
        assertEquals(1, turnsTo(at = 0, to = 1, count = 5))
        assertEquals(-1, turnsTo(at = 0, to = 4, count = 5))
        assertEquals(0, turnsTo(at = 2, to = 2, count = 5))
        assertEquals(1, turnsTo(at = 4, to = 0, count = 5))
    }
}
