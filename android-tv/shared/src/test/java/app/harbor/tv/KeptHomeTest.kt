package app.harbor.tv

import android.app.Application
import androidx.compose.runtime.snapshots.Snapshot
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.delay
import kotlinx.coroutines.job
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.setMain
import kotlinx.coroutines.withTimeout
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Protocol
import okhttp3.Response
import okhttp3.ResponseBody.Companion.toResponseBody
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.CountDownLatch

/** Home opens on what it was last time, and only for whom it was. */
@OptIn(ExperimentalCoroutinesApi::class)
class KeptHomeTest {
    @get:Rule val tmp = TemporaryFolder()
    private val main = UnconfinedTestDispatcher()
    private val prefs = FakePrefs()
    private val before = Net.client
    private val asked = CopyOnWriteArrayList<String>()
    @Volatile private var offline = false
    /** Held shut, the account's answers wait. */
    @Volatile private var gate = CountDownLatch(0)
    private lateinit var model: AppModel
    private val store by lazy { HomeStore(tmp.root) }
    private val roster = """{"profiles":[{"syncId":"m","name":"M","isPrimary":true},{"syncId":"k","name":"K","kid":{"age":7}}]}"""
    private val m = TvProfile("m", "M", null, "", true)
    private val kid = TvProfile("k", "K", null, "", false, kid = true, age = 7)

    private fun answer(url: String): Pair<Int, String> = when {
        url.endsWith("/sync/v1/state") -> { gate.await(); 200 to """{"docs":[{"key":"account:profiles","rev":1,"value":$roster}]}""" }
        "/catalog/movie/top.json" in url -> 200 to """{"metas":[{"id":"tt1","type":"movie","name":"New film","poster":"p"}]}"""
        "/catalog/series/top.json" in url -> 200 to """{"metas":[{"id":"tt2","type":"series","name":"New show","poster":"p"}]}"""
        else -> 404 to "{}"
    }

    @Before fun begin() {
        Dispatchers.setMain(main)
        Net.client = OkHttpClient.Builder().addInterceptor { chain ->
            val r = chain.request()
            asked += r.url.encodedPath
            if (offline) throw java.net.ConnectException("offline")
            val (code, said) = answer(r.url.toString())
            Response.Builder().request(r).protocol(Protocol.HTTP_1_1).code(code).message("").body(said.toResponseBody("application/json".toMediaType())).build()
        }.build()
    }

    @After fun end() {
        gate.countDown()
        Net.client = OkHttpClient.Builder().addInterceptor { throw java.io.IOException("the test is over") }.build()
        runBlocking { withTimeout(10_000) { model.viewModelScope.coroutineContext.job.cancelAndJoin() } }
        Net.client = before
        Dispatchers.resetMain()
    }

    private fun start(signedIn: Boolean = false) {
        if (signedIn) { prefs.map["harborToken"] = "t"; prefs.map["harborRefresh"] = "r"; prefs.map["harborUserId"] = "bob"; prefs.map["accountOwner"] = "bob" }
        model = AppModel(Application(), FakeHost(prefs = prefs, homes = tmp.root))
    }
    private fun until(what: String, ok: () -> Boolean) = runBlocking {
        val end = System.nanoTime() + 10_000_000_000
        while (!ok()) { assertTrue(what, System.nanoTime() < end); Snapshot.sendApplyNotifications(); main.scheduler.advanceUntilIdle(); delay(10) }
    }

    private val going = LibItem("tt9", "Left part-way", "movie", state = LibState(timeOffset = 60_000, duration = 600_000, video_id = "tt9"))
    private fun kept(p: TvProfile, key: String? = null) = KeptHome.of(
        p, key, listOf(going), listOf(Row(YOUR_LIBRARY, listOf(Meta("tt7", "movie", "Saved"))), Row(POPULAR_FILMS, listOf(Meta("tt8", "movie", "Old film", background = "b", genres = listOf("Drama"), tmdb = 5)))),
        emptyList(), emptyList(), emptyList(),
    )

    @Test fun whatIsKeptIsReadAsItWas() {
        start()
        store.write("m", kept(m))
        val back = store.read("m")!!
        assertEquals(kept(m).rows, back.rows)
        assertEquals(listOf(going), back.going)
        java.io.File(tmp.root, "m.json").writeText("{\"login\":")
        assertNull("half a file is none", store.read("m"))
        assertNull(store.read("../m"))
    }

    @Test fun itIsForThatLoginAndThatAgeOnly() {
        start()
        assertTrue(kept(m, "a").fits(m, "a"))
        assertFalse(kept(m, "a").fits(m, "b"))
        assertFalse(kept(m, "a").fits(m, null))
        assertFalse(kept(m).fits(m.copy(kid = true, age = 7), null))
        assertTrue(kept(kid).fits(kid.copy(curfewMinutes = 30), null))
        assertFalse(kept(kid).fits(kid.copy(age = 5), null))
    }

    @Test fun homeOpensOnItWhileTheAccountIsAsked() {
        store.write("m", kept(m))
        gate = CountDownLatch(1)
        start(signedIn = true)
        model.enter(m)
        until("the kept Home") { model.rows.isNotEmpty() }
        assertEquals(listOf(YOUR_LIBRARY, POPULAR_FILMS), model.rows.map { it.title })
        assertEquals(listOf("tt9"), model.continueWatching.map { it._id })
        assertEquals("its place is there to go on from", 60_000L, model.placeIn(Screen.Play("u", "A", "movie", "tt9", "A", null, "tt9")))
        assertTrue("nothing new yet", asked.none { "/catalog/" in it && "series" in it })
        gate.countDown()
        until("the new Home") { model.rows.any { it.title == POPULAR_SHOWS } }
        assertEquals(listOf("tt1"), model.rows.first { it.title == POPULAR_FILMS }.items.map { it.id })
        // The library was read, and is empty.
        assertEquals(listOf(POPULAR_FILMS, POPULAR_SHOWS), model.rows.map { it.title })
        assertTrue(model.continueWatching.isEmpty())
        until("the new one is kept") { store.read("m")!!.rows.any { it.title == POPULAR_SHOWS } }
    }

    @Test fun withoutAConnectionItStays() {
        store.write("m", kept(m, "key"))
        prefs.map["authKey"] = "key"
        offline = true
        start()
        model.profiles = listOf(m)
        model.enter(m)
        until("it was tried") { model.homeShort }
        assertEquals(listOf(YOUR_LIBRARY, POPULAR_FILMS), model.rows.map { it.title })
        assertEquals(listOf("tt9"), model.continueWatching.map { it._id })
        assertEquals("what wasn't read isn't kept", listOf("tt9"), store.read("m")!!.going.map { it._id })
    }

    @Test fun anotherLoginsHomeIsNotShown() {
        store.write("m", kept(m, "another"))
        prefs.map["authKey"] = "key"
        offline = true
        start()
        model.enter(m)
        until("it was tried") { model.homeShort }
        assertTrue(model.rows.isEmpty() && model.continueWatching.isEmpty())
    }

    @Test fun signingOutAndRemovingLeaveNothing() {
        store.write("m", kept(m)); store.write("k", kept(kid))
        start(signedIn = true)
        until("signed in") { !model.rosterLoading }
        model.forgetProfiles(setOf("k"))
        until("the removed one's") { store.read("k") == null }
        assertNotNull(store.read("m"))
        model.signOutHarbor()
        until("all of them") { store.read("m") == null }
        assertTrue(model.rows.isEmpty() || model.screen == Screen.HarborLogin)
    }

    @Test fun theAccountIsReadOnceForLaunchAndProfile() {
        gate = CountDownLatch(1)
        start(signedIn = true)
        // Chosen before the first answer is there.
        model.enter(m)
        gate.countDown()
        until("Home") { model.rows.isNotEmpty() }
        val once = asked.count { it.endsWith("/sync/v1/state") }
        model.enter(kid)
        until("the child's") { !model.homeShort || asked.count { it.endsWith("/sync/v1/state") } > once }
        assertEquals(once, asked.count { it.endsWith("/sync/v1/state") })
        // On its own address the service is asked for all of it at once.
        assertEquals(1, once)
    }

    @Test fun tmdbIsNotAskedForTheNumberItWasTold() = runBlocking {
        start()
        val requests = CopyOnWriteArrayList<String>()
        fun answers(with: (String) -> String?) {
            requests.clear()
            Net.client = OkHttpClient.Builder().addInterceptor { c ->
                val path = c.request().url.encodedPath
                requests += path
                val said = with(path)
                Response.Builder().request(c.request()).protocol(Protocol.HTTP_1_1).code(if (said == null) 404 else 200).message("").body((said ?: "{}").toResponseBody("application/json".toMediaType())).build()
            }.build()
        }
        val details = """{"credits":{"cast":[{"name":"Someone","character":"Her"}]}}"""
        val told = metaOf(Parser.parseToJsonElement("""{"id":"tt100","type":"movie","name":"A","moviedb_id":278}"""))!!
        answers { if (it == "/3/movie/278") details else null }
        assertEquals(listOf("Someone"), Tmdb.extras("k", told)!!.cast.map { it.name })
        assertEquals(listOf("/3/movie/278"), requests.toList())
        // Nobody said, or TMDB has it under another number by now: it is looked up as before.
        for (m in listOf(told.copy(id = "tt101", tmdb = null), told.copy(id = "tt102", tmdb = 1))) {
            answers { if (it.startsWith("/3/find/")) """{"movie_results":[{"id":278}]}""" else if (it == "/3/movie/278") details else null }
            assertEquals(listOf("Someone"), Tmdb.extras("k", m)!!.cast.map { it.name })
            assertEquals(listOf("/3/find/${m.id}", "/3/movie/278"), requests.toList().takeLast(2))
        }
    }
}
