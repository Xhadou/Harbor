package app.harbor.core.subtitles

import app.harbor.tv.Addon
import app.harbor.tv.Meta
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.json.JsonObject
import okhttp3.mockwebserver.Dispatcher
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.RecordedRequest
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger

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

    /** The subtitles themselves are held back while it is shut. */
    private var gate = CountDownLatch(0)
    private val asked = AtomicInteger()
    private val deck = Deck()
    private val store = Store()
    private val film = SyncFilm("https://h.example/f.mkv", Meta(id = "tt1", type = "series", name = "Show"), "tt1:2:3", 2, 3)

    @After fun stop() = server.shutdown()

    private fun run(test: suspend CoroutineScope.(SubtitleDesk) -> Unit) = runBlocking {
        val srt = (1..6).joinToString("\n\n") { "$it\n00:00:0$it,000 --> 00:00:0$it,500\nLine $it" }
        server.dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest): MockResponse {
                val path = request.path.orEmpty()
                return when {
                    path.endsWith(".srt") -> { asked.incrementAndGet(); gate.await(20, TimeUnit.SECONDS); MockResponse().setBody(srt) }
                    "/subtitles/" in path -> MockResponse().setBody(
                        """{"subtitles":[{"id":"1","url":"${server.url("/en.srt")}","lang":"eng"},{"id":"2","url":"${server.url("/fr.srt")}","lang":"fre"}]}""",
                    )
                    else -> MockResponse().setResponseCode(404)
                }
            }
        }
        val base = server.url("/").toString().trimEnd('/')
        val addon = Addon(base, "Subs", listOf(Addon.Resource("subtitles", null, null)))
        val searching = SubtitleSearching({ JsonObject(emptyMap()) }, { null }, { listOf(addon) }, standIn = base)
        val scope = CoroutineScope(coroutineContext + SupervisorJob())
        val finder = SubtitleFinder(searching, scope, tmp.newFolder(), catalog = { _, _ -> emptyList() }, numbersOf = { _, _ -> null })
        scope.test(SubtitleDesk(finder, deck, SubtitleMemory(store), scope, tmp.newFolder()))
        scope.cancel()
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

    @Test fun nothingIsPickedWhereSubtitlesStartOffOrOneShows() = run { desk ->
        desk.begin(film, listOf("en"), SubtitlePrefs(textOff = true))
        desk.ready()
        until { desk.finder.state.value.searched }
        deck.tracks = listOf(SubtitleTrack(1, "de", selected = true))
        desk.begin(film, listOf("en"), SubtitlePrefs())
        desk.ready()
        until { desk.finder.state.value.searched }
        delay(200)
        assertTrue(deck.added.isEmpty())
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
