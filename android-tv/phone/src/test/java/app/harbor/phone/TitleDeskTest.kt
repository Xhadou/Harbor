package app.harbor.phone

import android.app.Application
import android.content.SharedPreferences
import androidx.lifecycle.viewModelScope
import app.harbor.core.library.ReminderDesk
import app.harbor.core.library.ReminderStore
import app.harbor.core.titles.HttpReply
import app.harbor.phone.base.CardDesk
import app.harbor.phone.base.PhoneStore
import app.harbor.phone.base.ReminderMenu
import app.harbor.phone.base.SourcesRequest
import app.harbor.phone.base.Way
import app.harbor.phone.look.MenuItem
import app.harbor.phone.look.Says
import app.harbor.phone.pages.title.AppTitleDesk
import app.harbor.phone.pages.title.PlayedSources
import app.harbor.phone.pages.title.TitleWeb
import app.harbor.phone.pages.title.moreItems
import app.harbor.tv.AppHost
import app.harbor.tv.AppModel
import app.harbor.tv.LibItem
import app.harbor.tv.Meta
import app.harbor.tv.Net
import app.harbor.tv.ReleaseChannel
import app.harbor.tv.SecretStore
import app.harbor.tv.TvProfile
import java.nio.file.Files
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.delay
import kotlinx.coroutines.job
import kotlinx.coroutines.launch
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
import org.junit.Test

/** The title pages' desk on a real model; nothing leaves the computer. */
@OptIn(ExperimentalCoroutinesApi::class)
class TitleDeskTest {
    internal class Prefs : SharedPreferences {
        val map = HashMap<String, Any?>()
        override fun getAll(): Map<String, *> = map
        override fun getString(k: String, d: String?) = map[k] as? String ?: d
        override fun getStringSet(k: String, d: MutableSet<String>?) = d
        override fun getInt(k: String, d: Int) = d
        override fun getLong(k: String, d: Long) = d
        override fun getFloat(k: String, d: Float) = d
        override fun getBoolean(k: String, d: Boolean) = map[k] as? Boolean ?: d
        override fun contains(k: String) = k in map
        override fun registerOnSharedPreferenceChangeListener(l: SharedPreferences.OnSharedPreferenceChangeListener?) {}
        override fun unregisterOnSharedPreferenceChangeListener(l: SharedPreferences.OnSharedPreferenceChangeListener?) {}
        override fun edit(): SharedPreferences.Editor = object : SharedPreferences.Editor {
            private fun put(k: String, v: Any?) = apply { if (v == null) map.remove(k) else map[k] = v }
            override fun putString(k: String, v: String?) = put(k, v)
            override fun putStringSet(k: String, v: MutableSet<String>?) = this
            override fun putInt(k: String, v: Int) = put(k, v)
            override fun putLong(k: String, v: Long) = put(k, v)
            override fun putFloat(k: String, v: Float) = put(k, v)
            override fun putBoolean(k: String, v: Boolean) = put(k, v)
            override fun remove(k: String) = put(k, null)
            override fun clear() = this
            override fun commit() = true
            override fun apply() {}
        }
    }

    private class Host : AppHost {
        override val appName = "Harbor Test"
        override val deviceName = "Test"
        override val thisDevice = "this device"
        override val releases: ReleaseChannel? = null
        override val hasIntro = false
        override val storage = SecretStore { Prefs() }
        override fun publishContinue(items: List<LibItem>) {}
    }

    private val asked = CopyOnWriteArrayList<String>()
    @Volatile private var down = false
    @Volatile private var gate: CountDownLatch? = null

    private val a = TvProfile("a", "A", null, "#888888", isPrimary = true)
    private val b = TvProfile("b", "B", null, "#888888", isPrimary = false)
    private val child = TvProfile("k", "K", null, "#888888", isPrimary = false, kid = true, age = 6)
    private val card = Meta(id = "tt1", type = "series", name = "Card")
    private val page = """{"meta":{"id":"tt1","type":"series","name":"Show","cast":["Ann"],"videos":[
        {"id":"tt1:1:1","season":1,"episode":1,"released":"2020-01-01T00:00:00.000Z"},{"id":"tt1:1:2","season":1,"episode":2,"released":"2020-01-02T00:00:00.000Z"}]}}"""

    private lateinit var app: AppModel
    private val way = Way()
    private val scopes = mutableListOf<CoroutineScope>()
    private fun scope() = CoroutineScope(SupervisorJob() + Dispatchers.Main).also { scopes += it }

    @Before fun begin() {
        Dispatchers.setMain(UnconfinedTestDispatcher())
        Net.client = OkHttpClient.Builder().addInterceptor { chain ->
            val url = chain.request().url.toString()
            asked += url
            if ("/meta/series/tt1" in url) gate?.await(10, TimeUnit.SECONDS)
            if (down) throw java.io.IOException("offline")
            val said = page.takeIf { "/meta/series/tt1" in url }
            Response.Builder().request(chain.request()).protocol(Protocol.HTTP_1_1).code(if (said == null) 404 else 200).message("")
                .body((said ?: "{}").toResponseBody("application/json".toMediaType())).build()
        }.build()
        app = AppModel(Application(), Host())
        app.active = a
    }

    /** What is still under way ends first, and whatever is left of it finds no network: never a real service. */
    @After fun end() {
        Net.client = OkHttpClient.Builder().addInterceptor { throw java.io.IOException("the test is over") }.build()
        gate?.countDown()
        runBlocking { withTimeout(10_000) { (scopes + app.viewModelScope).forEach { it.coroutineContext.job.cancelAndJoin() } } }
        Dispatchers.resetMain()
    }

    private fun desk(who: TvProfile = a, profile: CoroutineScope = scope()) = AppTitleDesk(
        app, who, profile, scope(), way, PhoneStore(Files.createTempDirectory("titles").toFile()), null, { emptyList() },
        TitleWeb(Net::get) { ask -> asked += ask.url; HttpReply(404, "") },
    )

    private fun until(what: () -> Boolean) = runBlocking { withTimeout(10_000) { while (!what()) delay(10) } }

    @Test fun `an answer that comes after a switch of profiles is dropped`() {
        val held = CountDownLatch(1).also { gate = it }
        val here = scope()
        val model = desk().title(here, card, null)
        val load = here.launch { model.load() }
        until { asked.any { "/meta/series/tt1" in it } }
        app.active = b
        held.countDown()
        until { load.isCompleted }
        assertEquals("Card", model.state.value.meta.name)
        assertFalse(model.state.value.arrived)
        assertFalse("nobody is told of a fault", model.state.value.failed)
    }

    @Test fun `a page ends with its profile's turn`() {
        val held = CountDownLatch(1).also { gate = it }
        val turn = scope()
        val model = desk(profile = turn).title(scope(), card, null)
        val load = model.start()
        until { asked.any { "/meta/series/tt1" in it } }
        turn.cancel()
        held.countDown()
        until { load.isCompleted }
        assertFalse(model.state.value.arrived)
    }

    @Test fun `a show's menu reminds of what isn't out yet, a film's doesn't`() {
        var refused = false
        var asks = 0
        val reminders = ReminderDesk(scope(), ReminderStore(Memory()), { null }, { _, _ -> }).apply { turn("a") }
        val remind = ReminderMenu(reminders, { refused }) { then -> asks++; then() }
        fun words(m: Meta): List<String> {
            val model = desk().title(scope(), m, null)
            return moreItems(model.state.value, model, null, desk(), CardDesk(), way, scope(), remind).filterIsInstance<MenuItem.Deed>().map { it.words }
        }
        assertTrue("Remind me" in words(card))
        assertFalse(words(Meta(id = "tt2", type = "movie", name = "Film")).any { "emind" in it })
        assertEquals("Android is asked with the first one, not before", 0, asks)
        remind.press(card)
        assertEquals(1, asks)
        assertEquals("Reminder set", Says.now?.words)
        assertTrue("Reminder on" in words(card))
        remind.press(card)
        assertEquals("taking it off asks nothing", 1, asks)
        assertFalse(remind.isOn(card))
        // Refused, it is kept all the same, and said so.
        refused = true
        remind.press(card)
        assertTrue(remind.isOn(card))
        assertEquals("Notifications are off for Harbor", Says.now?.words)
        Says.close()
    }

    @Test fun `without a TMDB key a show has its episodes, names and marks`() = runBlocking {
        val desk = desk()
        val model = desk.title(scope(), card, null)
        model.load()
        assertTrue(model.state.value.arrived)
        assertEquals(listOf("Ann"), model.state.value.extras?.cast?.map { it.name })
        assertNull(desk.facts(model.state.value.meta))
        val list = desk.episodes(scope(), model).also { it.open(); it.need(1) }
        assertEquals(2, list.items().size)
        assertFalse(list.hasBook)
        assertNotNull(desk.people(scope()))
        delay(100)
        assertTrue(asked.none { "themoviedb" in it })
    }

    @Test fun `offline a card's page says so, and is whole once the network is back`() = runBlocking {
        down = true
        val desk = desk()
        val model = desk.title(scope(), card, null)
        model.load()
        assertTrue(model.state.value.failed)
        assertEquals("Card", model.state.value.meta.name)
        assertFalse("a mark that can't be kept isn't", desk.markFilm(Meta(id = "tt5", type = "movie", name = "F"), true))
        down = false
        model.load()
        assertFalse(model.state.value.failed)
        assertEquals("Show", model.state.value.meta.name)
        // What was read once is there without a network.
        down = true
        val again = desk.title(scope(), card, null).also { it.load() }
        assertEquals(2, again.state.value.meta.videos.size)
    }

    @Test fun `a child's page keeps to what a child may see`() = runBlocking {
        app.active = child
        val desk = desk(child)
        assertTrue(desk.kid)
        val model = desk.title(scope(), card, null).also { it.load() }
        assertTrue("its age isn't known", model.state.value.refused)
        assertNull(desk.person(scope(), 1))
        assertNull(desk.people(scope()))
        assertTrue(desk.downloads(card, null).isEmpty())
        assertTrue(desk.scores(model.state.value).isEmpty())
    }

    @Test fun `what AniList and Kitsu say is asked for an anime, and never for a child`() = runBlocking {
        val anime = Meta(id = "kitsu:7", type = "series", name = "Anime")
        fun outside() = asked.filter { "anilist" in it || "kitsu" in it }
        val desk = desk()
        assertNull(desk.anime(Meta(id = "tt5", type = "movie", name = "F"), null))
        assertTrue(outside().isEmpty())
        desk.anime(anime, null)
        assertTrue(outside().isNotEmpty())
        asked.clear()
        app.active = child
        assertNull(desk(child).anime(anime, null))
        assertTrue(outside().isEmpty())
    }

    @Test fun `with Movies locked a film series is held, and nothing of it is asked for`() = runBlocking {
        val desk = desk()
        assertFalse(desk.holdsFilms)
        app.pins.set("a", "1234")
        app.active = a.copy(lockedTabs = setOf("movies"))
        assertTrue(desk.holdsFilms)
        asked.clear()
        assertNull(desk.saga(10))
        assertTrue(asked.isEmpty())
    }

    @Test fun `the season's source counts for an episode only`() {
        val desk = desk()
        desk.history = object : PlayedSources {
            override fun played(request: SourcesRequest) = false
            override fun season(request: SourcesRequest) = true
        }
        assertEquals(desk.flag("seasonSourceLock"), desk.plays(SourcesRequest(card, "tt1:1:1"))?.season == true)
        assertFalse(desk.plays(SourcesRequest(Meta(id = "tt5", type = "movie", name = "F"), "tt5"))?.season == true)
    }

    @Test fun `sources are looked for ahead only where Settings say so`() {
        val desk = desk()
        val ahead = mutableListOf<SourcesRequest>()
        desk.looksAhead = { ahead += it }
        val request = SourcesRequest(card, "tt1:1:1")
        desk.lookAhead(request)
        assertEquals(if (desk.flag("instantPlaybackPreparation")) 1 else 0, ahead.size)
        app.active = b
        ahead.clear()
        desk.lookAhead(request)
        assertTrue(ahead.isEmpty())
    }
}
