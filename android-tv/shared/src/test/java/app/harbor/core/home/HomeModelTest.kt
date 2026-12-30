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
    private var empty = false
    private val asked = ArrayList<String>()

    private val fetch = Fetch { url, _, _ ->
        asked += url
        if (empty) return@Fetch Answer(200, """{"metas":[]}""")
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

    @Test
    fun `another order asks for nothing, and a row that has nothing isn't asked for again`() = runTest(UnconfinedTestDispatcher()) {
        val model = home(MemoryStore())
        advanceUntilIdle()
        val before = asked.size
        model.arrange(doc("""{"hidden":["cinemeta-top-movies"]}"""))
        advanceUntilIdle()
        assertTrue(model.state.value.content.rows.none { it.id == "cinemeta-top-movies" })
        assertEquals(before, asked.size)

        asked.clear()
        empty = true
        val none = home(MemoryStore())
        advanceUntilIdle()
        val once = asked.size
        none.arrange(doc("""{"renamed":{"cinemeta-top-movies":"Films"}}"""))
        advanceUntilIdle()
        assertEquals(once, asked.size)
    }

    @Test
    fun `a row shown again is asked for`() = runTest(UnconfinedTestDispatcher()) {
        val model = home(MemoryStore(), """{"hidden":["cinemeta-top-movies"]}""")
        advanceUntilIdle()
        model.arrange(doc("{}"))
        advanceUntilIdle()
        assertTrue(model.state.value.content.rows.any { it.id == "cinemeta-top-movies" })
    }

    @Test
    fun `the profile's collections come and go without a request`() = runTest(UnconfinedTestDispatcher()) {
        var mine = emptyList<ShelfRow>()
        val model = HomeModel(this, MemoryStore(), collections = { mine })
        model.load(HomeInputs("p", Browsing.of(null, null, null, fetch)))
        advanceUntilIdle()
        val before = asked.size
        mine = listOf(ShelfRow("collection-1", "Mine", items = listOf(app.harbor.tv.Meta("tt1", "movie", "One"))))
        model.ownChanged()
        advanceUntilIdle()
        assertEquals("collection-1", model.state.value.content.rows.first().id)
        assertTrue(model.state.value.choices.any { it.key == "collection-1" })
        mine = emptyList()
        model.ownChanged()
        advanceUntilIdle()
        assertTrue(model.state.value.content.rows.none { it.id == "collection-1" })
        assertEquals(before, asked.size)
    }

    @Test
    fun `titles seen are left out where the profile asks for that, also the ones only the model knows of`() = runTest(UnconfinedTestDispatcher()) {
        val model = HomeModel(this, MemoryStore())
        model.load(HomeInputs("p", Browsing.of(null, null, null, fetch), settings = doc("""{"hideWatchedInCatalogs":true}""")))
        advanceUntilIdle()
        val (one, two) = model.state.value.content.rows.first().items
        model.arrange(null, HomeFilters(setOf(one.id), watched = { it.id == two.id }))
        assertTrue(model.state.value.content.rows.flatMap { it.items }.none { it.id == one.id || it.id == two.id })
    }

    /** Simkl has an entry for each part of an anime, all with the show's number. */
    @Test
    fun `a title a tracker lists twice stands once, also in what was kept before`() = runTest(UnconfinedTestDispatcher()) {
        val jojo = listOf("tt1", "tt1", "tt2").map { app.harbor.tv.Meta(it, "series", it) }
        val row = ShelfRow("simkl-watching", "Watching", type = "series", items = jojo, whole = true)
        val store = MemoryStore(mapOf(HomeContent.key("p") to HomeContent(hero = jojo, rows = listOf(row)).text()))
        val model = HomeModel(this, store, trackerRows = { listOf(row) })
        down = true
        model.load(HomeInputs("p", Browsing.of(null, null, null, fetch)))
        assertEquals(listOf("tt1", "tt2"), model.state.value.content.rows.first { it.id == row.id }.items.map { it.id })
        advanceUntilIdle()
        assertEquals(listOf("tt1", "tt2"), model.state.value.content.rows.first { it.id == row.id }.items.map { it.id })
        val kept = HomeContent.read(HomeContent(hero = jojo, rows = listOf(row)).text())!!
        assertEquals(listOf("tt1", "tt2"), kept.rows.single().items.map { it.id })
        assertEquals(listOf("tt1", "tt2"), kept.hero.map { it.id })
    }
}
