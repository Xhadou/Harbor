package app.harbor.phone

import app.harbor.phone.base.Page
import app.harbor.phone.base.Step
import app.harbor.phone.pages.Layer
import app.harbor.phone.pages.Turn
import app.harbor.phone.pages.turn
import org.junit.Assert.assertEquals
import org.junit.Test

class StepsTest {
    private val a = Step(Page.Calendar, "card a")
    private val b = Step(Page.Downloads, "card b")

    @Test fun `a page on the way of the one that is there comes over it`() {
        assertEquals(Turn.On, turn(listOf(a), Layer(null, 0)))
        assertEquals(Turn.On, turn(listOf(a, b), Layer(a, 1)))
        assertEquals(Turn.Stay, turn(listOf(a, b), Layer(b, 2)))
    }

    @Test fun `one that is gone from the way goes back`() {
        assertEquals(Turn.Back, turn(listOf(a), Layer(b, 2)))
        assertEquals(Turn.Back, turn(emptyList(), Layer(b, 2)))
        assertEquals(Turn.Back, turn(emptyList(), Layer(a, 1)))
    }

    @Test fun `one that turned out to be another is changed where it stands`() {
        assertEquals(Turn.Swap, turn(listOf(a, Step(Page.Collections, "card b")), Layer(b, 2)))
    }
}
