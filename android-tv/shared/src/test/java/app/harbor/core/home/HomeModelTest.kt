package app.harbor.core.home

import app.harbor.core.browse.Answer
import app.harbor.core.browse.Browsing
import app.harbor.core.browse.Fetch
import app.harbor.core.browse.MemoryStore
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.runTest
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** Without a TMDB key and without Stremio: Cinemeta's lists alone. */
@OptIn(ExperimentalCoroutinesApi::class)
class HomeModelTest {
    private var down = false

    private val fetch = Fetch { url, _, _ ->
        if (down) Answer(500, "") else {
            val kind = if ("/series/" in url) "series" else "movie"
            val tag = url.substringAfter("/catalog/").replace("/", "-")
            val metas = (1..8).joinToString(",") { """{"id":"tt$tag$it","type":"$kind","name":"T$it"}""" }
            Answer(200, """{"metas":[$metas]}""")
        }
    }

    private fun doc(text: String) = Json.parseToJsonElement(text) as JsonObject

    private fun TestScope.home(store: MemoryStore, arrangement: String = "{}", kidAge: Int? = null): HomeModel {
        val model = HomeModel(this, store)
        model.load(HomeInputs("p", Browsing.of(null, null, kidAge, fetch), home = doc(arrangement)))
        return model
    }

    @Test
    fun `rows follow the order, the hidden and the renamed of the home document`() = runTest(UnconfinedTestDispatcher()) {
        val model = home(
            MemoryStore(),
            """{"order":["cinemeta-top-series"],"hidden":["cinemeta-genre-movie-drama","top10"],"renamed":{"cinemeta-top-movies":"Films"}}""",
        )
        advanceUntilIdle()
        val rows = model.state.value.content.rows
        assertEquals("cinemeta-top-series", rows.first().id)
        assertEquals("Films", rows[1].title)
        assertTrue(rows.none { it.id == "cinemeta-genre-movie-drama" })
    }

    @Test
    fun `what was kept shows at once and stays where nothing answers`() = runTest(UnconfinedTestDispatcher()) {
        val store = MemoryStore()
        home(store)
        advanceUntilIdle()
        down = true
        val again = home(store)
        advanceUntilIdle()
        assertTrue(again.state.value.content.rows.isNotEmpty())
    }

    @Test
    fun `a child's home has no rows of its own`() = runTest(UnconfinedTestDispatcher()) {
        val model = home(MemoryStore(), kidAge = 7)
        advanceUntilIdle()
        assertTrue(model.state.value.content.isEmpty)
    }
}
