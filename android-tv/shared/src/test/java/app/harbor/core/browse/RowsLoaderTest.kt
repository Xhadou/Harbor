package app.harbor.core.browse

import app.harbor.tv.metaOf
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class RowsLoaderTest {
    private fun titles(vararg ids: Int) = ids.map {
        metaOf(JsonObject(mapOf("id" to JsonPrimitive("tt$it"), "type" to JsonPrimitive("movie"), "name" to JsonPrimitive("T$it"))))!!
    }

    @Test
    fun `a title shows once and a row left short is not shown`() = runBlocking {
        val page = RowsLoader(listOf(RowSpec("a", "A") { titles(1, 2, 3, 4) }, RowSpec("b", "B") { titles(3, 4, 5, 6) })).load()
        assertEquals(listOf("a"), page.rows.map { it.key })
    }

    @Test
    fun `the fallback stands in where nothing answers`() = runBlocking {
        val page = RowsLoader(
            listOf(RowSpec("a", "A") { throw BrowseFailure.Unreachable }),
            fallback = listOf(RowSpec("c", "C") { titles(1, 2, 3, 4) }),
        ).load()
        assertEquals(listOf("c"), page.rows.map { it.key })
    }

    @Test
    fun `a row that fails on the way back keeps what it showed`() = runBlocking {
        var down = false
        val specs = listOf(
            RowSpec("a", "A") { titles(1, 2, 3, 4) },
            RowSpec("b", "B") { if (down) throw BrowseFailure.Unreachable else titles(5, 6, 7, 8) },
        )
        val first = RowsLoader(specs).also { it.load() }
        down = true
        val second = RowsLoader(specs).apply { follows(first) }
        assertEquals(listOf("a", "b"), second.load().rows.map { it.key })
    }

    @Test
    fun `a failed row keeps its place`() = runBlocking {
        val page = RowsLoader(listOf(RowSpec("a", "A") { throw BrowseFailure.Refused(401) }, RowSpec("b", "B") { titles(1, 2, 3, 4) })).load()
        assertEquals(listOf("a", "b"), page.whole.map { it.key })
        assertTrue(page.missing == listOf("a"))
    }

    @Test
    fun `an unseen row goes after the row it follows, and unknown fields stay`() {
        assertEquals(listOf("c", "d", "a", "b"), PageRows(order = listOf("c", "a")).ordered(listOf("a", "b", "c", "d")))
        val doc = JsonObject(mapOf("later" to JsonPrimitive(1)))
        assertTrue("later" in PageRows.changing(doc) { it.togglingHidden("a") })
    }
}
