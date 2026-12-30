package app.harbor.phone

import app.harbor.core.browse.Answer
import app.harbor.core.browse.BrowseClock
import app.harbor.core.browse.BrowsePage
import app.harbor.core.browse.DailyRows
import app.harbor.core.browse.Fetch
import app.harbor.core.browse.MemoryStore
import app.harbor.core.browse.SeenTitles
import app.harbor.core.browse.TasteDesk
import app.harbor.core.data.BundledLists
import app.harbor.core.home.KnownIds
import app.harbor.core.library.CollectionRows
import app.harbor.core.library.LocalStore
import app.harbor.core.library.MyCollections
import app.harbor.core.library.OtherIds
import app.harbor.core.library.PeopleStore
import app.harbor.core.library.TitleCollection
import app.harbor.core.library.TrackerAccess
import app.harbor.phone.base.Feed
import app.harbor.phone.pages.home.BrowseHost
import app.harbor.phone.pages.home.BrowseInputs
import app.harbor.phone.pages.home.BrowseSession
import app.harbor.phone.pages.home.finishedOf
import app.harbor.tv.LibItem
import app.harbor.tv.LibState
import app.harbor.tv.Meta
import app.harbor.tv.Tracker
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** With a TMDB key, as most people have it: TMDB and the anime lists from a stand-in. */
@OptIn(ExperimentalCoroutinesApi::class)
class BrowseSessionKeyTest {
    private val asked = ArrayList<String>()
    private val store = MemoryStore()
    private val clock = BrowseClock(now = { 1_798_000_000_000L })
    private val local = object : LocalStore {
        override fun string(key: String) = store.string(key)
        override fun set(value: String, key: String) = store.set(key, value)
        override fun remove(key: String) = store.set(key, null)
    }
    private val people = object : PeopleStore {
        override fun string(key: String): String? = null
        override fun set(value: String, key: String) = Unit
    }

    /** What TMDB rates a film in the US, by its number; 4 it can't be asked for. */
    private val rated = mapOf(1 to "G", 2 to "R", 3 to null)
    private fun word(n: Int) = n.toString().map { 'a' + (it - '0') }.joinToString("")

    private val fetch = Fetch { url, _, _ ->
        asked += url
        Regex("/3/movie/(\\d)\\?").find(url)?.let { m ->
            val n = m.groupValues[1].toInt()
            if (n !in rated) return@Fetch Answer(500, "")
            val us = rated[n]?.let { """{"iso_3166_1":"US","release_dates":[{"type":3,"certification":"$it"}]}""" }.orEmpty()
            return@Fetch Answer(200, """{"id":$n,"release_date":"2001-01-01","genres":[{"id":10751}],"release_dates":{"results":[$us]}}""")
        }
        val at = (url.hashCode() and 0xFFFFF) * 100
        when {
            "themoviedb.org/3/discover/" in url || "themoviedb.org/3/trending/" in url || "themoviedb.org/3/movie/" in url || "themoviedb.org/3/tv/" in url ->
                Answer(200, """{"page":1,"total_pages":9,"results":[${(1..20).joinToString(",") { """{"id":${at + it},"title":"Film ${word(at + it)}","name":"Show ${word(at + it)}","poster_path":"/p.jpg","backdrop_path":"/b.jpg","release_date":"2001-01-01","first_air_date":"2001-01-01","vote_average":8,"vote_count":900,"genre_ids":[18]}""" }}]}""")
            "kitsu.io" in url -> Answer(200, """{"data":[{"attributes":{"role":"sequel"},"relationships":{"destination":{"data":{"id":"99"}}}}],
                "included":[{"id":"99","type":"anime","attributes":{"canonicalTitle":"What Follows","posterImage":{"large":"p"},"titles":{"en":"What Follows"}}}]}""")
            "jikan" in url || "tenrai" in url ->
                Answer(200, """{"data":[${(1..25).joinToString(",") { """{"mal_id":${at + it},"title":"Show ${word(at + it)}","title_english":"Show ${word(at + it)}","images":{"jpg":{"large_image_url":"p"}}}""" }}]}""")
            else -> Answer(200, "{}")
        }
    }

    private inner class Host(profile: String, scope: CoroutineScope) : BrowseHost {
        var done = emptyList<Meta>()
        override fun finished() = done
        override var settings: JsonObject? = null
        override val lists: BundledLists? = null
        override val access = object : TrackerAccess {
            override suspend fun ask(t: Tracker, method: String, path: String, json: JsonObject?, form: List<Pair<String, String>>?): JsonElement? = null
            override fun username(t: Tracker): String? = null
            override fun aniListUser(): Int? = null
        }
        override val taste = TasteDesk(store, scope).also { it.enter(profile) }
        override val ids = KnownIds(store, OtherIds(null))
        override val collections = MyCollections(local, profile)
        override val collectionRows = CollectionRows(local)
        override val held = emptySet<String>()
        override fun watched(m: Meta) = false
        override fun change(key: String, value: JsonElement) = Unit
        override fun arrangeHome(edit: (JsonObject) -> JsonObject) = Unit
        override suspend fun again(): BrowseInputs? = null
    }

    private val inputs = BrowseInputs("p", settings = JsonObject(emptyMap()), addons = emptyList(), tmdbKey = "stand-in")
    private fun TestScope.session(inputs: BrowseInputs = this@BrowseSessionKeyTest.inputs, host: Host = Host("p", backgroundScope)) =
        BrowseSession(inputs, backgroundScope, host, store, people, fetch, clock)

    private fun TestScope.wait() { advanceTimeBy(60_000); runCurrent() }

    @Test fun discoverHasTheDaysRowsTheSameAllDay() = runTest(UnconfinedTestDispatcher()) {
        val s = session()
        val page = s.discover().also { it.start(); wait() }.state.value
        assertEquals(BrowsePage.State.Ready, page.state)
        val keys = page.rows.map { it.key }
        assertTrue(keys.size > 5)
        assertTrue("TMDB's rows, not what stands in for them: $keys", keys.none { it.startsWith("cinemeta") })
        val day = DailyRows.today(clock, s.browsing.options, app.harbor.core.browse.Taste(), store, "p").map { it.key }
        assertEquals(day.filter { it in keys }, keys)
        s.close()

        // Watched titles go to the end of their row.
        val first = page.rows.first().row.items.first()
        val later = session(inputs.copy(seen = SeenTitles(setOf(first.id)))).discover().also { it.start(); wait() }.state.value
        assertEquals(keys, later.rows.map { it.key })
        val row = later.rows.first().row.items
        assertTrue(first.id !in row.take(5).map { it.id })
    }

    @Test fun aChildSeesWhatIsRatedForItsAge() = runTest(UnconfinedTestDispatcher()) {
        val host = Host("p", backgroundScope)
        val child = session(inputs.copy(kidAge = 6), host)
        val all = (1..4).map { Meta("tmdb:movie:$it", "movie", "Film $it") }
        // Rated too old, not rated at all, and not to be found out: none of them passes.
        assertEquals(listOf("tmdb:movie:1"), child.browsing.allowed(all).map { it.id })
        assertEquals(all, session().browsing.allowed(all))

        // Every page a child asks for is its own, asked with a limit.
        asked.clear()
        val rows = child.discover().also { it.start(); wait() }.state.value.rows
        assertTrue(rows.isNotEmpty() && rows.all { it.key.startsWith("kids-") })
        val films = asked.filter { "/discover/movie" in it }
        assertTrue(films.isNotEmpty() && films.all { "certification" in it })
        assertNull(child.picks)
        child.loadPicks("a", emptyList())
        wait()
        assertTrue(asked.none { "jikan" in it || "tenrai" in it || "kitsu" in it })
    }

    @Test fun aCollectionStandsUnderTheTopTenAndBeforeTheRest() = runTest(UnconfinedTestDispatcher()) {
        val host = Host("p", backgroundScope)
        val id = host.collections.create("Mine", listOf(TitleCollection.Item("tt5", "movie", "Five")))
        host.collectionRows.set(id, CollectionRows.Page.movies, true, listOf(id))
        val page = session(host = host).feed(Feed.Movies)!!.also { it.start(); wait() }.state.value
        assertEquals(listOf("top10", "collection-$id"), page.rows.take(2).map { it.key })
        assertTrue(page.rows.size > 2)
    }

    @Test fun animesPicksLearnFromWhatWasFinishedAndFollowTheirSettings() = runTest(UnconfinedTestDispatcher()) {
        val host = Host("p", backgroundScope)
        host.done = listOf(Meta("kitsu:5", "series", "What Came"))
        val s = session(host = host)
        val picks = s.picks!!
        s.loadPicks("a", emptyList())
        wait()
        assertEquals("What Follows", picks.value.first().name)
        val first = picks.value
        asked.clear()
        // Another change to the settings leaves them; another genre makes others, on the page that is open.
        s.take(inputs.copy(settings = JsonObject(mapOf("hideAdult" to JsonPrimitive(false)))))
        wait()
        assertEquals(first, picks.value)
        s.take(inputs.copy(settings = JsonObject(mapOf("animeFavoriteGenres" to JsonArray(listOf(JsonPrimitive(18)))))))
        wait()
        assertTrue(asked.any { "genres=18" in it })
        assertFalse(first == picks.value)
    }

    @Test fun whatCountsAsFinished() {
        fun at(id: String, s: LibState?) = LibItem(_id = id, name = id, type = "series", state = s)
        val all = listOf(
            at("begun", LibState(timeOffset = 10, duration = 100, lastWatched = "2026-01-05T00:00:00Z")),
            at("marked", LibState(flaggedWatched = 1, lastWatched = "2026-01-01T00:00:00Z")),
            at("to the credits", LibState(timeOffset = 86, duration = 100, lastWatched = "2026-01-04T00:00:00Z")),
            at("nearly", LibState(timeOffset = 86, duration = 100, lastWatched = "2026-01-03T00:00:00Z")),
            at("never", null),
        )
        assertEquals(listOf("to the credits", "marked"), finishedOf(all + all) { if (it == "to the credits") 0.85 else null }.map { it.id })
    }

    @Test fun aTitleIsKnownByItsOtherNumberToo() {
        val ids = KnownIds(store, OtherIds(null))
        ids.learn("tmdb:movie:7", "tt7")
        ids.learn("tmdb:movie:8", "tt8")
        assertEquals(setOf("tmdb:movie:7"), ids.others(setOf("tt7", "tt9")))
    }
}
