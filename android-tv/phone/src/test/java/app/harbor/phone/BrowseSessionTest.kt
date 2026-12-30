package app.harbor.phone

import app.harbor.core.browse.Answer
import app.harbor.core.browse.Fetch
import app.harbor.core.browse.MemoryStore
import app.harbor.core.browse.TasteDesk
import app.harbor.core.browse.SeenTitles
import app.harbor.core.data.BundledLists
import app.harbor.core.home.HomeContent
import app.harbor.core.home.KnownIds
import app.harbor.core.library.CollectionRows
import app.harbor.core.library.LocalStore
import app.harbor.core.library.MyCollections
import app.harbor.core.library.OtherIds
import app.harbor.core.library.PeopleStore
import app.harbor.core.library.TitleCollection
import app.harbor.core.library.TrackerAccess
import app.harbor.core.tracking.LetterboxdRow
import app.harbor.phone.base.Feed
import app.harbor.phone.look.PlayShown
import app.harbor.phone.pages.home.BrowseHost
import app.harbor.phone.pages.home.BrowseInputs
import app.harbor.phone.pages.home.BrowseKeeper
import app.harbor.phone.pages.home.BrowseSession
import app.harbor.phone.pages.home.HomeDoc
import app.harbor.tv.Meta
import app.harbor.tv.Tracker
import app.harbor.tv.TrackerSession
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonArray
import kotlinx.serialization.json.putJsonObject
import kotlinx.serialization.json.add
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotSame
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test

/** Without a TMDB key: Cinemeta's lists alone, from a stand-in. */
@OptIn(ExperimentalCoroutinesApi::class)
class BrowseSessionTest {
    private val asked = ArrayList<String>()
    private var hold: CompletableDeferred<Unit>? = null
    private val store = MemoryStore()
    private val local = object : LocalStore {
        override fun string(key: String) = store.string(key)
        override fun set(value: String, key: String) = store.set(key, value)
        override fun remove(key: String) = store.set(key, null)
    }
    private val people = object : PeopleStore {
        override fun string(key: String): String? = null
        override fun set(value: String, key: String) = Unit
    }

    private val fetch = Fetch { url, _, _ ->
        asked += url
        hold?.await()
        if ("myanimelist.net/v2" in url) return@Fetch Answer(200, """{"data":[{"node":{"id":7,"title":"Seven","media_type":"tv","my_list_status":{"status":"watching"}}}]}""")
        val kind = if ("/series/" in url) "series" else "movie"
        val tag = url.substringAfter("/catalog/").replace("/", "-")
        Answer(200, """{"metas":[${(1..12).joinToString(",") { """{"id":"tt$tag$it","type":"$kind","name":"T$it"}""" }}]}""")
    }

    private inner class Host(profile: String, scope: CoroutineScope) : BrowseHost {
        var films = emptyList<LetterboxdRow>()
        var sessions = mapOf<Tracker, TrackerSession>()
        override suspend fun filmRows() = films
        override suspend fun animeSession(t: Tracker) = sessions[t]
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
        override fun newEpisodes() = listOf(PlayShown(Meta("tt9", "series", "Grown-up"), "S1 E1", null, source = "new-episodes|tt9:1:1"))
    }

    private fun TestScope.session(inputs: BrowseInputs, host: Host = Host(inputs.profile, backgroundScope)) =
        BrowseSession(inputs, backgroundScope, host, store, people, fetch)

    private fun inputs(profile: String = "p", vararg settings: Pair<String, Boolean>) =
        BrowseInputs(profile, settings = JsonObject(settings.associate { it.first to JsonPrimitive(it.second) }), addons = emptyList())

    private fun hidden(row: String) = buildJsonObject { putJsonArray("hidden") { add(row) } }
    private val BrowseSession.rows get() = home.state.value.content.rows.map { it.id }

    @Test fun nothingIsAskedForBeforeTheAddonsAreKnownAndThenOnce() = runTest(UnconfinedTestDispatcher()) {
        store.set(HomeContent.key("p"), HomeContent(rows = listOf(app.harbor.core.home.ShelfRow("kept", "Kept", items = listOf(Meta("tt1", "movie", "One"))))).text())
        val keeper = BrowseKeeper { session(it) }
        keeper.take(inputs().copy(addons = null))
        runCurrent()
        assertEquals(listOf("kept"), keeper.session!!.rows)
        assertTrue(asked.isEmpty())
        keeper.take(inputs())
        runCurrent()
        assertTrue(keeper.session!!.home.state.value.settled)
        // One load. Four of the lists are asked for a second time within it, for the big picture (HeroLists without a key).
        assertEquals(1, asked.count { "genre=Action" in it })
        assertEquals(1, asked.count { "genre=Animation" in it })
        assertEquals(4, asked.size - asked.distinct().size)
    }

    @Test fun aChangeAsksForNoMoreThanItNeeds() = runTest(UnconfinedTestDispatcher()) {
        val keeper = BrowseKeeper { session(it) }
        keeper.take(inputs())
        advanceUntilIdle()
        val first = keeper.session!!
        val before = asked.size

        keeper.take(inputs())
        keeper.take(inputs().copy(home = hidden("cinemeta-top-movies"), seen = SeenTitles(setOf("tt1"))))
        advanceUntilIdle()
        assertEquals(before, asked.size)
        assertSame(first, keeper.session)
        assertFalse("cinemeta-top-movies" in first.rows)

        // Other lists on Home: asked for anew, by the same session.
        val loads = ArrayList<Boolean>()
        backgroundScope.launch { first.home.state.map { it.loading }.distinctUntilChanged().collect { loads += it } }
        keeper.take(inputs(settings = arrayOf("homeShowAllAddonRows" to true)))
        advanceUntilIdle()
        assertSame(first, keeper.session)
        assertEquals(1, loads.count { it })

        // Other titles everywhere: the pages begin anew.
        keeper.take(inputs(settings = arrayOf("hideAdult" to true, "homeShowAllAddonRows" to true)).let { i -> i.copy(tmdbKey = "stand-in") })
        assertNotSame(first, keeper.session)
    }

    @Test fun whatAnswersAfterASwitchIsLeftAlone() = runTest(UnconfinedTestDispatcher()) {
        val gate = CompletableDeferred<Unit>()
        hold = gate
        val one = session(inputs("one"))
        one.start()
        runCurrent()
        assertTrue(asked.isNotEmpty())
        one.close()
        hold = null
        val two = session(inputs("two").copy(home = hidden("cinemeta-top-movies")))
        two.start()
        runCurrent()
        val shown = two.rows
        gate.complete(Unit)
        advanceUntilIdle()
        assertTrue(one.rows.isEmpty())
        assertNull(store.string(HomeContent.key("one")))
        assertEquals(shown, two.rows)
        assertFalse("cinemeta-top-movies" in two.rows)
        assertFalse(one.discover() === two.discover())
    }

    @Test fun aChildSeesNothingOfTheHomeItHadBefore() = runTest(UnconfinedTestDispatcher()) {
        store.set(HomeContent.key("p"), HomeContent(rows = listOf(app.harbor.core.home.ShelfRow("kept", "Kept", items = listOf(Meta("tt1", "movie", "One"))))).text())
        val host = Host("p", backgroundScope)
        val id = host.collections.create("Mine", listOf(TitleCollection.Item("tt5", "movie", "Five")))
        host.collectionRows.set(id, CollectionRows.Page.home, true, listOf(id))
        val child = session(inputs().copy(kidAge = 7), host)
        child.start()
        assertTrue(child.rows.isEmpty())
        advanceUntilIdle()
        child.ownChanged()
        assertTrue(child.rows.isEmpty())
        assertTrue(child.kid && child.gate.viewer.isKid)
        assertTrue(child.newEpisodes().isEmpty())
        assertTrue(child.topPeople().isEmpty())
        assertNull(child.extras)
        assertNull(child.picks)
    }

    @Test fun aCollectionPutOnHomeIsThereAtOnce() = runTest(UnconfinedTestDispatcher()) {
        val host = Host("p", backgroundScope)
        val s = session(inputs(), host)
        s.start()
        advanceUntilIdle()
        val before = asked.size
        val movies = s.feed(app.harbor.phone.base.Feed.Movies)
        val id = host.collections.create("Mine", listOf(TitleCollection.Item("tt5", "movie", "Five")))
        host.collectionRows.set(id, CollectionRows.Page.home, true, listOf(id))
        s.ownChanged()
        runCurrent()
        assertEquals("collection-$id", s.rows.first())
        assertEquals(before, asked.size)
        assertNotSame(movies, s.feed(app.harbor.phone.base.Feed.Movies))
    }

    @Test fun letterboxdsRowsComeAndGoWithIt() = runTest(UnconfinedTestDispatcher()) {
        val host = Host("p", backgroundScope)
        host.films = listOf(LetterboxdRow("letterboxd-watchlist", "Watchlist", (1..5).map { Meta("tt$it", "movie", "F$it") }))
        val s = session(inputs().copy(films = 1), host)
        s.start()
        advanceUntilIdle()
        assertTrue("letterboxd-watchlist" in s.rows)
        val movies = s.feed(Feed.Movies)!!.also { it.start() }
        advanceUntilIdle()
        assertEquals("letterboxd-watchlist", movies.state.value.rows.first().key)
        assertEquals("letterboxd-watchlist", s.discover().also { it.start(); advanceUntilIdle() }.state.value.rows.first().key)

        host.films = emptyList()
        s.take(inputs())
        testScheduler.advanceTimeBy(1_000)
        assertFalse("letterboxd-watchlist" in s.rows)
        assertFalse(movies.state.value.rows.any { it.key == "letterboxd-watchlist" })
    }

    @Test fun animeHasTheProfilesOwnListsWhileItIsSignedIn() = runTest(UnconfinedTestDispatcher()) {
        val host = Host("p", backgroundScope)
        host.sessions = mapOf(Tracker.Mal to TrackerSession("made-up"))
        val s = session(inputs().copy(anime = listOf("me", null)), host)
        s.start()
        val anime = s.feed(Feed.Anime)!!.also { it.start() }
        advanceUntilIdle()
        assertEquals("mal:watching", anime.state.value.rows.first().key)

        host.sessions = emptyMap()
        s.take(inputs().copy(anime = listOf(null, null)))
        advanceUntilIdle()
        assertFalse(anime.state.value.rows.any { it.key.startsWith("mal:") })
    }

    @Test fun aChangeToHomeKeepsWhatThisAppDoesntKnow() = runTest(UnconfinedTestDispatcher()) {
        var account = buildJsonObject { put("fromAnotherApp", 1); putJsonObject("renamed") { put("a", "A") } }
        var works = true
        var said = 0
        val doc = HomeDoc(backgroundScope, { account }, { edit -> if (works) account = edit(account); works }) { said++ }
        // Another device wrote meanwhile: the change goes into what is there by then.
        doc.change { JsonObject(it + ("hidden" to JsonPrimitive("x"))) }
        assertEquals(setOf("fromAnotherApp", "renamed", "hidden"), account.keys)
        assertEquals("A", (account.getValue("renamed").jsonObject["a"] as JsonPrimitive).content)

        works = false
        val turn = CompletableDeferred<Unit>()
        val slow = HomeDoc(backgroundScope, { account }, { turn.await(); false }) { said++ }
        slow.change { JsonObject(it - "hidden") }
        assertFalse("hidden" in slow.now!!)
        turn.complete(Unit)
        advanceUntilIdle()
        assertTrue("hidden" in slow.now!!)
        assertEquals(1, said)
    }
}
