package app.harbor.core.subtitles

import app.harbor.tv.Addon
import app.harbor.tv.Meta
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Runnable
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.json.JsonObject
import okhttp3.mockwebserver.Dispatcher
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.RecordedRequest
import okio.Buffer
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.ByteArrayOutputStream
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream
import kotlin.coroutines.CoroutineContext
import kotlin.coroutines.EmptyCoroutineContext

/** The player's own pick, and the search by name, against a stand-in. */
class SubtitleDeskTest {
    @get:Rule val tmp = TemporaryFolder()
    private val server = MockWebServer()

    private class Deck : SubtitleDeck {
        override var tracks = listOf<SubtitleTrack>()
        override var duration: Double? = 60.0
        val added = mutableListOf<String>()
        val chosen = mutableListOf<Int?>()
        val remembered = mutableListOf<String>()
        override fun choose(number: Int?) { chosen += number }
        override fun add(file: String, title: String, lang: String) { added += lang }
        override fun remember(lang: String) { remembered += lang }
        override fun say(words: String) {}
    }

    private class Store : SubtitleStore {
        val all = HashMap<String, String>()
        override fun string(key: String) = all[key]
        override fun set(value: String, key: String) { all[key] = value }
    }

    /** The threads files are read on; while it is shut nothing is done there. */
    private class Readers : CoroutineDispatcher() {
        private var held: MutableList<Runnable>? = null
        @Synchronized fun shut() { held = mutableListOf() }
        fun open() = synchronized(this) { held.orEmpty().also { held = null } }.forEach { Dispatchers.Default.dispatch(EmptyCoroutineContext, it) }
        override fun dispatch(context: CoroutineContext, block: Runnable) {
            synchronized(this) { held?.let { it += block; return } }
            Dispatchers.Default.dispatch(context, block)
        }
    }

    private val readers = Readers()
    /** What the addon has, by language and file. */
    private var offered = listOf("eng" to "en.srt", "fre" to "fr.srt")

    /** The subtitles themselves are held back while it is shut. */
    private var gate = CountDownLatch(0)
    private val asked = AtomicInteger()
    private val deck = Deck()
    private val store = Store()
    private val film = SyncFilm("https://h.example/f.mkv", Meta(id = "tt1", type = "series", name = "Show"), "tt1:2:3", 2, 3)

    @After fun stop() = server.shutdown()

    private fun srt(word: String) = (1..6).joinToString("\n\n") { "$it\n00:00:0$it,000 --> 00:00:0$it,500\n$word $it" }

    /** A whole season: each file a subtitle that would do, were it not for its episode. */
    private fun season(): ByteArray = ByteArrayOutputStream().also { out ->
        ZipOutputStream(out).use { z ->
            for (e in 1..24) { z.putNextEntry(ZipEntry("Show.S02E%02d.srt".format(e))); z.write(srt("Episode $e line").toByteArray()); z.closeEntry() }
        }
    }.toByteArray()

    private fun run(test: suspend CoroutineScope.(SubtitleDesk) -> Unit) = runBlocking {
        server.dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest): MockResponse {
                val path = request.path.orEmpty()
                return when {
                    path.endsWith(".srt") -> { asked.incrementAndGet(); gate.await(20, TimeUnit.SECONDS); MockResponse().setBody(srt("Line")) }
                    path.endsWith(".zip") -> { asked.incrementAndGet(); MockResponse().setBody(Buffer().write(season())) }
                    "/subtitles/" in path -> MockResponse().setBody(
                        offered.mapIndexed { i, (lang, file) -> """{"id":"${i + 1}","url":"${server.url("/$file")}","lang":"$lang"}""" }.joinToString(",", """{"subtitles":[""", "]}"),
                    )
                    else -> MockResponse().setResponseCode(404)
                }
            }
        }
        val base = server.url("/").toString().trimEnd('/')
        val addon = Addon(base, "Subs", listOf(Addon.Resource("subtitles", null, null)))
        val searching = SubtitleSearching({ JsonObject(emptyMap()) }, { null }, { listOf(addon) }, standIn = base, work = readers)
        val scope = CoroutineScope(coroutineContext + SupervisorJob())
        val finder = SubtitleFinder(searching, scope, tmp.newFolder(), catalog = { _, _ -> emptyList() }, numbersOf = { _, _ -> null })
        try { scope.test(SubtitleDesk(finder, deck, SubtitleMemory(store), scope, tmp.newFolder())) } finally { scope.cancel(); readers.open() }
    }

    private suspend fun until(done: () -> Boolean) = withTimeout(30_000) { while (!done()) delay(10) }

    @Test fun aFilmHeardInAWantedLanguageHasNoneLookedFor() = run { desk ->
        desk.begin(film, listOf("en"), SubtitlePrefs())
        desk.onlyForced(true)
        desk.ready()
        delay(300)
        assertTrue(deck.added.isEmpty())
    }

    @Test fun picksTheWantedLanguageAndTheSecondOne() = run { desk ->
        desk.begin(film, listOf("en"), SubtitlePrefs(secondLanguage = "fr"))
        desk.ready()
        until { deck.added.isNotEmpty() && desk.second.value != null }
        assertEquals(listOf("en"), deck.added)
        assertEquals("fr", desk.second.value?.lang)
        assertEquals(6, desk.second.value?.cues?.size)
        // By itself it is not remembered as a choice.
        assertTrue(deck.remembered.isEmpty() && store.all.isEmpty())
    }

    @Test fun offStaysOffAndIsKeptForTheFilm() = run { desk ->
        desk.begin(film, listOf("en"), SubtitlePrefs())
        desk.choose(null)
        desk.ready()
        until { desk.finder.state.value.searched }
        delay(200)
        assertTrue(deck.added.isEmpty())
        // The next time the film begins.
        desk.begin(film, listOf("en"), SubtitlePrefs())
        desk.ready()
        until { desk.finder.state.value.searched }
        delay(200)
        assertTrue(deck.added.isEmpty())
        assertEquals(listOf<Int?>(null, null), deck.chosen)
    }

    @Test fun nothingIsPickedWhereSubtitlesStartOff() = run { desk ->
        desk.begin(film, listOf("en"), SubtitlePrefs(textOff = true))
        desk.ready()
        until { desk.finder.state.value.searched }
        delay(200)
        assertTrue(deck.added.isEmpty())
    }

    private fun shows(lang: String) { deck.tracks = listOf(SubtitleTrack(1, lang, selected = true)) }

    @Test fun theFilmsOwnGivesWayToALanguageWantedMore() = run { desk ->
        shows("fr")
        desk.begin(film, listOf("en", "fr"), SubtitlePrefs())
        desk.ready()
        until { deck.added.isNotEmpty() }
        assertEquals(listOf("en"), deck.added)
        assertTrue("it is no choice of the viewer's", deck.remembered.isEmpty() && store.all.isEmpty())
    }

    @Test fun theFilmsOwnInTheLanguageWantedMostStays() = run { desk ->
        shows("en")
        desk.begin(film, listOf("en", "fr"), SubtitlePrefs())
        desk.ready()
        until { desk.finder.state.value.searched }
        delay(200)
        assertTrue(deck.added.isEmpty())
    }

    /** The setting is about what is found late, and only about that. */
    @Test fun whatIsFoundLateWaitsForTheSetting() = run { desk ->
        for ((on, comes) in listOf(false to emptyList(), true to listOf("en"))) {
            shows("en")
            desk.begin(film, listOf("en", "fr"), SubtitlePrefs(betterLater = on))
            desk.ready()
            until { desk.finder.state.value.searched }
            shows("fr")
            desk.pickOnline(late = true)
            if (on) until { deck.added.isNotEmpty() } else delay(200)
            assertEquals("$on", comes, deck.added)
        }
    }

    @Test fun whatTheViewerChoseIsNeverReplaced() = run { desk ->
        shows("fr")
        desk.begin(film, listOf("en", "fr"), SubtitlePrefs(betterLater = true))
        desk.choose(deck.tracks.single())
        desk.ready()
        until { desk.finder.state.value.searched }
        desk.pickOnline()
        desk.pickOnline(late = true)
        delay(200)
        assertTrue(deck.added.isEmpty())
        assertEquals(listOf<Int?>(1), deck.chosen)
    }

    /** Reading a season's files as the film starts must not take the thread its controls are drawn on. */
    @Test fun aSeasonsArchiveIsReadBesideTheCaller() = run { desk ->
        offered = listOf("eng" to "season.zip")
        desk.begin(film, listOf("en"), SubtitlePrefs())
        until { desk.finder.state.value.searched }
        readers.shut()
        desk.ready()
        until { asked.get() > 0 }
        var ticks = 0
        val clock = launch { repeat(100) { delay(10); ticks++ } }
        delay(500)
        assertTrue("$ticks", ticks > 5)
        assertTrue("nothing is read here", deck.added.isEmpty() && desk.finder.cues.isEmpty())
        readers.open()
        until { deck.added.isNotEmpty() }
        clock.cancel()
        assertEquals(listOf("en"), deck.added)
        assertEquals("its own episode's", "Episode 3 line 1", desk.finder.cues.values.single().first().text)
    }

    @Test fun theAnswersAreReadBesideTheCaller() = run { desk ->
        readers.shut()
        desk.begin(film, listOf("en"), SubtitlePrefs())
        delay(500)
        assertTrue(desk.finder.state.value.found.isEmpty() && desk.finder.state.value.searching)
        readers.open()
        until { desk.finder.state.value.searched }
        assertEquals(2, desk.finder.state.value.found.size)
    }

    @Test fun aFileOfTheViewersIsReadBesideTheCallerToo() = run { desk ->
        desk.begin(film, listOf("en"), SubtitlePrefs(textOff = true))
        until { desk.finder.state.value.searched }
        readers.shut()
        desk.load("Mine.srt", srt("Own").toByteArray())
        delay(200)
        assertTrue(deck.added.isEmpty())
        readers.open()
        until { deck.added.isNotEmpty() }
        assertTrue(store.all.values.single().contains("Mine"))
        // Something else chosen while it is read counts.
        readers.shut()
        desk.load("Other.srt", srt("Other").toByteArray())
        desk.choose(null)
        readers.open()
        delay(200)
        assertEquals(1, deck.added.size)
        assertTrue(store.all.values.none { "Other" in it })
    }

    @Test fun theWaitingMarkGoesWhenTheFetchIsCalledOff() = run { desk ->
        desk.begin(film, listOf("en"), SubtitlePrefs(textOff = true))
        until { desk.finder.state.value.searched }
        val shut = CountDownLatch(1)
        gate = shut
        val one = desk.finder.state.value.found.first().subtitle
        val fetch = launch { desk.finder.fetch(one) }
        until { asked.get() > 0 }
        assertEquals(one.url, desk.finder.state.value.fetching)
        fetch.cancel()
        fetch.join()
        assertEquals(null, desk.finder.state.value.fetching)
        assertTrue("and it can be asked for again", desk.finder.state.value.refused.isEmpty())
        shut.countDown()
    }

    @Test fun theSearchByNameStepsThroughEpisodes() = run { desk ->
        desk.begin(film, listOf("en"), SubtitlePrefs())
        until { desk.finder.state.value.searched }
        val search = desk.finder.search
        search.open()
        assertEquals("Show S02E03", search.state.value.query)
        assertEquals(2, search.state.value.found?.size)
        assertEquals(listOf("en", "fr"), search.state.value.groups(listOf("en")).map { it.id })
        search.filter(forcedOnly = true)
        assertTrue(search.state.value.shown.isEmpty())
        search.step(episode = 1)
        assertTrue(search.state.value.isOther)
        assertEquals("Show S02E04", search.state.value.query)
        until { !search.state.value.busy }
        search.back()
        assertEquals("Show S02E03", search.state.value.query)
        assertTrue(SubtitleSearch.tooNew("2020-01-10T00:00:00.000Z", now = 1_579_000_000_000L))
        assertTrue(!SubtitleSearch.tooNew("2020-01-01", now = 1_600_000_000_000L))
    }

    private val following = SyncFilm("https://h.example/g.mkv", film.title, "tt1:2:4", 2, 4)

    /** One picked by itself, one by hand and a second line, all still on their way when the next episode begins. */
    @Test fun whatComesLateIsNotTheNextFilms() = run { desk ->
        val shut = CountDownLatch(1)
        gate = shut
        desk.begin(film, listOf("en"), SubtitlePrefs())
        desk.ready()
        until { asked.get() > 0 }
        val french = desk.finder.state.value.found.first { it.subtitle.lang.startsWith("fr") }.subtitle
        desk.use(french)
        desk.chooseSecond(french)
        until { asked.get() > 1 }
        desk.begin(following, listOf("en"), SubtitlePrefs(textOff = true))
        desk.ready()
        shut.countDown()
        until { desk.finder.state.value.searched }
        delay(300)
        assertTrue(deck.added.isEmpty())
        assertEquals(null, desk.second.value)
        assertTrue(desk.finder.cues.isEmpty() && desk.finder.state.value.files.isEmpty())
        assertTrue(store.all.isEmpty())
    }

    @Test fun aNewFilmBeginsWithoutTheLastOnes() = run { desk ->
        desk.begin(film, listOf("en"), SubtitlePrefs(secondLanguage = "fr"))
        desk.ready()
        until { deck.added.isNotEmpty() && desk.second.value != null }
        desk.choose(null)
        desk.begin(following, listOf("en"), SubtitlePrefs())
        assertEquals(null, desk.second.value)
        assertTrue(desk.finder.state.value.found.isEmpty() && desk.finder.state.value.files.isEmpty())
        // Off was for the film before: this one gets its own.
        desk.ready()
        until { deck.added.size == 2 }
    }
}
