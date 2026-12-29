package app.harbor.tv

import org.junit.Assert.assertEquals
import org.junit.Test

/** The line a result is on, so Search opens again where it was left. */
class SearchLineTest {
    private fun row(title: String, n: Int) = Row(title, List(n) { Meta(id = "$it") })
    private val rows = listOf(row("Films", 9), row("Series", 6))

    @Test fun aSectionsFirstLineOpensWithItsName() {
        assertEquals(0, lineOf(rows, "Films/3", 4))
        // Films: its name and three lines before it.
        assertEquals(4, lineOf(rows, "Series/0", 4))
    }

    @Test fun furtherLinesCountTheNameToo() {
        assertEquals(2, lineOf(rows, "Films/4", 4))
        assertEquals(3, lineOf(rows, "Films/8", 4))
        assertEquals(6, lineOf(rows, "Series/5", 4))
    }

    @Test fun aKeyOrAResultThatIsGoneOpensAtTheTop() {
        assertEquals(0, lineOf(rows, "key/a", 4))
        assertEquals(0, lineOf(rows, "Films/77", 4))
        assertEquals(0, lineOf(rows, null, 4))
    }
}
