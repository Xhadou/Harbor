package app.harbor.tv

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** Home's rows when something of them can't be read, and when a card would go from under the focus. */
class HomeShelvesTest {
    private fun titles(vararg id: String) = id.map { Meta(it, "movie", it) }
    private val had = homeRows(Row("Because you watched A", titles("b")), titles("s"), titles("f"), titles("g"), emptyList())

    @Test fun allOfThemInOrder() = assertEquals(listOf("Because you watched A", "Your library", POPULAR_FILMS, POPULAR_SHOWS), had.map { it.title })

    @Test fun aListThatCouldNotBeReadStaysAsItWas() {
        val now = homeRows(had.first(), titles("s", "t"), null, titles("h"), had)
        assertEquals(titles("f"), now.first { it.title == POPULAR_FILMS }.items)
        assertEquals(titles("h"), now.first { it.title == POPULAR_SHOWS }.items)
        assertEquals(titles("s", "t"), now.first { it.title == "Your library" }.items)
    }

    @Test fun withNothingBeforeThereIsNoRow() {
        assertEquals(listOf(POPULAR_SHOWS), homeRows(null, emptyList(), null, titles("h"), emptyList()).map { it.title })
        // Read, and empty.
        assertEquals(listOf(POPULAR_SHOWS), homeRows(null, emptyList(), emptyList(), null, had).map { it.title })
    }

    /** The same rows are equal, so nothing is drawn again. */
    @Test fun nothingNewIsNoChange() = assertEquals(had, homeRows(had.first(), titles("s"), null, titles("g"), had))

    @Test fun theCardInFocusIsNotTakenAway() {
        assertTrue(wouldLose("a", listOf("a", "b"), listOf("b")))
        assertFalse(wouldLose("a", listOf("a", "b"), listOf("b", "a")))
        assertFalse(wouldLose("x", listOf("a", "b"), listOf("b")))
        assertFalse(wouldLose(null, listOf("a"), emptyList()))
    }
}
