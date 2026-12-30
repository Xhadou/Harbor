package app.harbor.tv

import android.app.Application
import androidx.lifecycle.viewModelScope
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.async
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.delay
import kotlinx.coroutines.job
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.setMain
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Protocol
import okhttp3.Response
import okhttp3.ResponseBody.Companion.toResponseBody
import okio.Buffer
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

/** Marks for any title and any number of episodes, against an account in memory. */
@OptIn(ExperimentalCoroutinesApi::class)
class TitleMarksTest {
    private val raw = ByteArray(32) { (it * 7 + 3).toByte() }
    private val docs = ConcurrentHashMap<String, Pair<Long, JsonObject>>()
    private val writes = CopyOnWriteArrayList<String>()
    private val asked = CopyOnWriteArrayList<String>()
    @Volatile private var down = false
    @Volatile private var gate: CountDownLatch? = null

    private val prefs = FakePrefs().apply {
        map["harborUserId"] = "acct"
        map["harborToken"] = "t"
        map["vaultKey.acct"] = VaultCrypto.toBase64(raw)
    }
    private val a = TvProfile("a", "A", null, "#888888", isPrimary = true)
    private val b = TvProfile("b", "B", null, "#888888", isPrimary = false)
    private val show = Meta(id = "tt9", type = "series", name = "Show", videos = (1..2).flatMap { s -> (1..4).map { Video(id = "tt9:$s:$it", season = s, episode = it) } })
    private lateinit var model: AppModel

    private fun answer(url: String, body: String): String? = when {
        url.startsWith("$HARBOR_SERVICE/sync/v1/state") -> buildJsonObject {
            put("docs", JsonArray(docs.map { (k, v) -> buildJsonObject { put("key", k); put("rev", v.first); put("value", v.second) } }))
        }.toString()
        url.startsWith("$HARBOR_SERVICE/sync/v1/push") -> {
            val w = Parser.parseToJsonElement(body).jsonObject["writes"]!!.jsonArray.first().jsonObject
            val key = w["key"]!!.jsonPrimitive.content
            docs[key] = (docs[key]?.first ?: 0L) + 1 to w["value"]!!.jsonObject
            writes += key
            """{"results":[{"ok":true}]}"""
        }
        else -> null
    }

    private val usual = Net.client

    @Before fun begin() {
        Dispatchers.setMain(UnconfinedTestDispatcher())
        val roster = """{"profiles":[{"syncId":"a","name":"A","isPrimary":true},{"syncId":"b","name":"B"}]}"""
        docs["account:profiles"] = 1L to Parser.parseToJsonElement(roster).jsonObject
        Net.client = OkHttpClient.Builder().addInterceptor { chain ->
            val url = chain.request().url.toString()
            asked += url
            if ("/sync/v1/push" in url) gate?.await(10, TimeUnit.SECONDS)
            if (down) throw java.io.IOException("offline")
            val said = answer(url, Buffer().also { chain.request().body?.writeTo(it) }.readUtf8())
            Response.Builder().request(chain.request()).protocol(Protocol.HTTP_1_1).code(if (said == null) 404 else 200).message("")
                .body((said ?: "{}").toResponseBody("application/json".toMediaType())).build()
        }.build()
        model = AppModel(Application(), FakeHost(prefs = prefs))
        until { model.profiles.size == 2 && !model.rosterLoading }
        model.active = a
    }

    /** What the model still has under way ends first, and whatever is left of it finds no network: never the real service. */
    @After fun end() {
        Net.client = OkHttpClient.Builder().addInterceptor { throw java.io.IOException("the test is over") }.build()
        runBlocking { withTimeout(10_000) { model.viewModelScope.coroutineContext.job.cancelAndJoin() } }
        Net.client = usual
        Dispatchers.resetMain()
    }

    private fun until(what: () -> Boolean) = runBlocking { withTimeout(10_000) { while (!what()) delay(10) } }
    private val marked get() = writes.filter { it.endsWith(":sealed.watched") }
    private fun marks(who: TvProfile) = model.vault.watchedMarks(who.syncId)

    @Test fun aSeasonAndAShowAreWrittenAtOnce() = runBlocking {
        val season = (1..4).map { 1 to it }
        assertTrue(model.keepWatched(a, show, season, true))
        assertEquals(season.map { "1:${it.second}" }.toSet(), model.watchedOf(show).first)
        delay(100)
        assertEquals("all of them in one write", listOf("a:sealed.watched"), marked)

        assertTrue(model.keepWatched(a, show, show.videos.map { it.season to it.episode }, true))
        assertEquals(8, model.watchedOf(show).first.size)
        assertTrue(model.keepWatched(a, show, listOf(1 to 2), false))
        assertFalse("1:2" in model.watchedOf(show).first)
        assertEquals(7, model.watchedOf(show).first.size)
    }

    @Test fun aFilmIsMarkedAndTakenBack() = runBlocking {
        val film = Meta(id = "tt5", type = "movie", name = "Film")
        assertTrue(model.keepWatched(a, film, emptyList(), true))
        assertTrue(model.watchedOf(film).second)
        assertTrue(model.keepWatched(a, film, emptyList(), false))
        until { !model.watchedOf(film).second }
    }

    @Test fun onlyATickIsToldToTheHistories() = runBlocking {
        val told = CopyOnWriteArrayList<Pair<String, List<ScrobbleTarget>>>()
        model.tellMarks = { who, all -> told += who to all }
        assertTrue(model.keepWatched(a, show, listOf(1 to 1, 1 to 2), true))
        until { told.isNotEmpty() }
        assertTrue(model.keepWatched(a, show, listOf(1 to 1), false))
        delay(100)
        assertEquals(listOf("a" to listOf(1, 2).map { ScrobbleTarget("tt9", null, movie = false, season = 1, episode = it) }), told.toList())
    }

    @Test fun aDroppedShowLeavesContinueWatchingAndSaysWhetherThatWasKept() = runBlocking {
        val item = LibItem(_id = "kitsu:42", type = "series", name = "Anime")
        model.continueWatching = listOf(item, LibItem(_id = "tt9", type = "series", name = "Show"))
        assertTrue(model.leaveContinue(a, setOf("kitsu:42", "mal:7")))
        assertTrue(model.continueWatching.none { it._id == "kitsu:42" })
        assertTrue("nothing there to take off", model.leaveContinue(a, setOf("tt404")))
        down = true
        model.continueWatching = listOf(item)
        assertFalse(model.leaveContinue(a, setOf("kitsu:42")))
        assertFalse("somebody else is on", model.leaveContinue(b, setOf("kitsu:42")))
    }

    @Test fun titlesBroughtFromATrackerAreAddedOnce() = runBlocking {
        val films = (1..3).map { Meta(id = "tt10$it", type = "movie", name = "Film $it") }
        val steps = mutableListOf<Int>()
        assertEquals(3, model.addToWatchlist(a, films) { steps += it })
        assertEquals(listOf(1, 2, 3), steps)
        assertEquals(films.map { it.id }.toSet(), model.saved.map { it.id }.toSet())
        assertEquals(0, model.addToWatchlist(a, films) {})
    }

    @Test fun aMarkGoesToWhoeverMadeIt() = runBlocking {
        model.active = b
        assertTrue(model.keepWatched(a, show, listOf(1 to 1, 1 to 2), true))
        delay(100)
        assertEquals(setOf("tt9|1|1", "tt9|1|2"), marks(a).episodes)
        assertTrue(marks(b).episodes.isEmpty())
        assertTrue("nothing of it is seen by the next one", model.watchedOf(show).first.isEmpty())
    }

    /** Another profile comes in while the write is on its way. */
    @Test fun aSwitchMeanwhileTakesNoMarkAlong() = runBlocking {
        val held = CountDownLatch(1).also { gate = it }
        val done = async(Dispatchers.Main) { AppWatchedWriter(model, a, this).film(Meta(id = "tt5", type = "movie", name = "Film"), true) }
        until { asked.any { "/sync/v1/push" in it } }
        model.active = b
        held.countDown()
        assertTrue(done.await())
        assertEquals(setOf("tt5"), marks(a).movies)
        assertTrue(marks(b).movies.isEmpty())
    }

    @Test fun anAnimesMarkIsKeptUnderItsPagesIdAndReadUnderAny() = runBlocking {
        val page = show.copy(id = "kitsu:7", imdb_id = "tt9")
        assertTrue(model.keepWatched(a, page, listOf(1 to 1), true))
        assertEquals(setOf("kitsu:7|1|1"), marks(a).episodes)
        assertTrue(model.keepWatched(a, show, listOf(1 to 2), true))
        assertEquals(setOf("1:1", "1:2"), model.watchedOf(page).first)
        // Taken back on its page, a tick under the other id goes too, in the same write.
        val before = marked.size
        assertTrue(model.keepWatched(a, page, listOf(1 to 2), false))
        assertEquals(before + 1, marked.size)
        assertEquals(setOf("1:1"), model.watchedOf(page).first)
        assertFalse("1:2" in model.watchedOf(show).first)
    }

    @Test fun withoutTheAccountNothingCounts() = runBlocking {
        down = true
        assertFalse(model.keepWatched(a, show, listOf(1 to 1, 1 to 2), true))
        assertTrue(model.watchedOf(show).first.isEmpty())
    }

    /** A person's page asks about a hundred at once. */
    @Test fun aHundredFilmsAreAskedAboutWithOneOpeningOfTheMarks() = runBlocking {
        for (n in listOf(1, 50)) assertTrue(model.keepWatched(a, Meta(id = "tt$n", type = "movie", name = "Film"), emptyList(), true))
        delay(100)
        prefs.reads.clear()
        val seen = model.filmsWatched()
        assertEquals(listOf("tt1", "tt50"), (1..100).map { "tt$it" }.filter(seen))
        // Marks and places are opened with the key, which is read twice for each.
        assertTrue("${prefs.reads["vaultKey.acct"]}", prefs.reads.getOrDefault("vaultKey.acct", 0) <= 4)
        assertTrue(model.filmWatched("tt50"))
    }
}
