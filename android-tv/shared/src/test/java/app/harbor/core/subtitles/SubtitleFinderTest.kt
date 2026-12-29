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
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File

class SubtitleFinderTest {
    @get:Rule val tmp = TemporaryFolder()

    @Test fun findsFetchesAndSearchesByName() = runBlocking {
        val server = MockWebServer()
        val srt = (1..6).joinToString("\n\n") { "$it\n00:00:0$it,000 --> 00:00:0$it,500\nLine $it" }
        server.dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest): MockResponse {
                val path = request.path.orEmpty()
                return when {
                    path.endsWith("/s.srt") -> MockResponse().setBody(srt)
                    "/subtitles/" in path -> MockResponse().setBody("""{"subtitles":[{"id":"1","url":"${server.url("/s.srt")}","lang":"eng"}]}""")
                    else -> MockResponse().setResponseCode(404)
                }
            }
        }
        val base = server.url("/").toString().trimEnd('/')
        val addon = Addon(base, "Subs", listOf(Addon.Resource("subtitles", null, null)))
        val searching = SubtitleSearching({ JsonObject(emptyMap()) }, { null }, { listOf(addon) }, standIn = base)
        val scope = CoroutineScope(coroutineContext + SupervisorJob())
        val film = Meta(id = "tt1", type = "movie", name = "Film", releaseInfo = "2020")
        val finder = SubtitleFinder(searching, scope, tmp.newFolder(), catalog = { _, _ -> listOf(film) }, numbersOf = { _, _ -> null })
        var ready = false
        finder.begin(SyncFilm("https://h.example/f.mkv", film, "tt1"), listOf("en")) { ready = true }
        withTimeout(30_000) { while (!ready) delay(10) }
        val found = finder.state.value.found.single().subtitle
        val got = finder.fetch(found)
        assertTrue("$got", got is SubtitleFinder.Fetched.Ready)
        assertTrue(File((got as SubtitleFinder.Fetched.Ready).file).readText().contains("Line 3"))
        assertEquals(6, finder.cues.getValue(found.url).size)
        finder.search.typed("Film")
        withTimeout(5_000) { while (finder.search.state.value.suggestions.isEmpty()) delay(10) }
        assertEquals(listOf("tt1"), finder.search.state.value.suggestions.map { it.id })
        scope.cancel()
        server.shutdown()
    }
}
