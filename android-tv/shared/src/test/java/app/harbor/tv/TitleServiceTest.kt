package app.harbor.tv

import app.harbor.core.browse.Answer
import app.harbor.core.browse.Fetch
import java.io.IOException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.async
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.mockwebserver.Dispatcher
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.RecordedRequest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Harbor's own titles first, Cinemeta where they have none. */
@OptIn(ExperimentalCoroutinesApi::class)
class TitleServiceTest {
    private var clock = 0L
    private val own = mutableListOf<String>()
    private val cinemeta = mutableListOf<String>()
    private var answer: suspend () -> Answer = { Answer(200, """{"metas":[{"id":"tt1"}]}""") }
    private val titles = TitleService(Fetch { url, _, _ -> own += url; answer() }, { clock }, "https://own.example/titles", near = null)
    private val fromCinemeta = JsonObject(mapOf("from" to JsonPrimitive("cinemeta")))

    /** Whether Harbor's own answered. */
    private suspend fun asks(path: String): Boolean = titles.ask(path) { cinemeta += it; fromCinemeta } != fromCinemeta

    @Test fun theServiceIsAskedFirst() = runTest {
        assertTrue(asks("catalog/movie/top/genre=Drama.json"))
        assertEquals(listOf("https://own.example/titles/catalog/movie/top/genre=Drama.json"), own)
        assertTrue(cinemeta.isEmpty())
    }

    @Test fun nothingFoundIsForCinemetaAndNoFailure() = runTest {
        answer = { Answer(200, """{"metas":[]}""") }
        assertFalse(asks("catalog/series/top/search=x.json"))
        answer = { Answer(200, """{"meta":null}""") }
        assertFalse(asks("meta/movie/tt1.json"))
        assertEquals(listOf("https://v3-cinemeta.strem.io/catalog/series/top/search=x.json", "https://v3-cinemeta.strem.io/meta/movie/tt1.json"), cinemeta)
        assertFalse(titles.resting)
        answer = { Answer(200, """{"meta":{"id":"tt1"}}""") }
        assertTrue(asks("meta/movie/tt1.json"))
    }

    @Test fun anEmptyLaterPageIsTheEnd() = runTest {
        answer = { Answer(200, """{"metas":[]}""") }
        assertTrue(asks("catalog/movie/top/genre=Drama&skip=50.json"))
        assertTrue(asks("catalog/movie/top/skip=50.json"))
        assertTrue(cinemeta.isEmpty())
    }

    @Test fun afterAFailureItIsLeftAloneForTenMinutes() = runTest {
        for (failure in listOf<suspend () -> Answer>({ Answer(404, "") }, { Answer(503, "{}") }, { throw IOException("away") })) {
            own.clear()
            answer = failure
            assertFalse(asks("catalog/movie/top.json"))
            answer = { Answer(200, """{"metas":[{"id":"tt1"}]}""") }
            clock += 10 * 60_000L - 1
            assertFalse(asks("catalog/movie/top.json"))
            assertEquals(1, own.size)
            clock += 1
            assertTrue(asks("catalog/movie/top.json"))
        }
    }

    @Test fun withCinemetaSilentTooItIsTheConnection() = runTest {
        answer = { throw IOException("offline") }
        val left = runCatching { titles.ask<JsonObject>("catalog/movie/top.json") { throw IOException("offline") } }
        assertTrue(left.exceptionOrNull() is IOException)
        assertNull(titles.ask<JsonObject?>("catalog/movie/top.json") { null })
        assertFalse(titles.resting)
        answer = { Answer(200, """{"metas":[{"id":"tt1"}]}""") }
        assertTrue("asked again at once", asks("catalog/movie/top.json"))
    }

    @Test fun aCardsScoreAsksCinemetaFirst() = runTest {
        val path = "meta/movie/tt1.json"
        answer = { Answer(200, """{"meta":{"id":"tt1"}}""") }
        assertEquals(fromCinemeta, titles.ask(path, TitleService.First.Cinemeta) { fromCinemeta })
        assertTrue("the service has one question less", own.isEmpty())
        assertTrue("meta" in titles.ask<JsonObject>(path, TitleService.First.Cinemeta) { throw IOException("away") })
        assertEquals(1, own.size)
        answer = { Answer(503, "") }
        assertEquals("away", runCatching { titles.ask<JsonObject>(path, TitleService.First.Cinemeta) { throw IOException("away") } }.exceptionOrNull()?.message)
        assertFalse(titles.resting)
    }

    @Test fun moreThanFiveSecondsIsTooLong() = runTest {
        answer = { CompletableDeferred<Answer>().await() }
        val asked = async { asks("catalog/movie/top.json") }
        advanceTimeBy(4_999)
        assertTrue(cinemeta.isEmpty())
        advanceTimeBy(2)
        assertFalse(asked.await())
        assertTrue(titles.resting)
    }

    @Test fun aPageThatWasLeftSaysNothingAboutTheService() = runTest {
        answer = { CompletableDeferred<Answer>().await() }
        val asked = launch { asks("catalog/movie/top.json") }
        runCurrent()
        asked.cancelAndJoin()
        assertFalse(titles.resting)
        assertTrue(cinemeta.isEmpty())
    }

    @Test fun whatItDoesntServeIsCinemetasAlone() = runTest {
        for (path in listOf("catalog/movie/imdbRating.json", "catalog/tv/top.json", "meta/series/kitsu:1.json", "meta/series/tt1:1:2.json")) assertFalse(asks(path))
        assertTrue(own.isEmpty())
        assertEquals(4, cinemeta.size)
        assertFalse(titles.resting)
    }

    // ------------------------------------------------------------ the door nearby

    private val near = "https://near.example/titles"
    private val base = "https://own.example/titles"
    private val doors = mutableListOf<String>()
    private var nearSays: suspend () -> Answer = { Answer(200, """{"meta":{"id":"near"}}""") }
    private val doored = TitleService(
        { url, _, _ -> if (url.startsWith(near)) { doors += "near"; nearSays() } else { doors += "own"; answer() } }, { clock }, base, near,
    )

    private suspend fun knocks(): List<String> {
        doors.clear()
        doored.ask("meta/movie/tt1.json") { doors += "cinemeta"; fromCinemeta }
        return doors.toList()
    }

    @Test fun theNearDoorIsEnough() = runTest {
        assertEquals(listOf("near"), knocks())
        assertEquals(near, doored.door)
    }

    @Test fun aShutNearDoorIsPassedByForTenMinutes() = runTest {
        answer = { Answer(200, """{"meta":{"id":"own"}}""") }
        for (shut in listOf<suspend () -> Answer>({ throw IOException("away") }, { Answer(503, "The service can't be reached") }, { Answer(200, "<html>") }, { CompletableDeferred<Answer>().await() })) {
            nearSays = shut
            assertEquals(listOf("near", "own"), knocks())
            assertEquals(base, doored.door)
            assertEquals(listOf("own"), knocks())
            clock += 10 * 60_000L
            assertEquals(near, doored.door)
        }
    }

    @Test fun theServicesOwnWordIsntAskedForTwice() = runTest {
        nearSays = { Answer(200, """{"meta":null}""") }
        assertEquals(listOf("near", "cinemeta"), knocks())
        nearSays = { Answer(502, """{"error":"titles_unavailable"}""") }
        assertEquals(listOf("near", "cinemeta"), knocks())
        assertTrue(doored.resting)
    }

    @Test fun withBothDoorsShutTheNearOneIsntBlamed() = runTest {
        nearSays = { throw IOException("offline") }
        answer = nearSays
        assertEquals(listOf("near", "own", "cinemeta"), knocks())
        assertEquals(near, doored.door)
    }

    @Test fun pictures(): Unit = runBlocking {
        val asked = mutableListOf<String>()
        val server = MockWebServer()
        server.dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest): MockResponse {
                val path = request.path.orEmpty()
                synchronized(asked) { asked += path }
                return when {
                    path == "/titles/art/poster/tt2" -> MockResponse().setResponseCode(302).setHeader("Location", "/tmdb.jpg")
                    path == "/tmdb.jpg" || path == "/poster/small/tt1/img" -> MockResponse().setBody(path)
                    else -> MockResponse().setResponseCode(404)
                }
            }
        }
        server.start()
        val titles = TitleService(Fetch { _, _, _ -> answer() }, { clock }, server.url("/titles").toString(), near = null)
        try {
            val client = OkHttpClient.Builder()
                .addInterceptor(ArtFallback(titles))
                .addInterceptor { c ->
                    val at = c.request().url
                    if ("tt4" in at.encodedPath && at.host.endsWith("metahub.space")) throw IOException("away")
                    c.proceed(c.request().newBuilder().url(at.newBuilder().scheme("http").host(server.hostName).port(server.port).build()).build())
                }.build()
            fun load(url: String) = client.newCall(Request.Builder().url(url).build()).execute().use { it.code to it.body!!.string() }
            assertEquals(200 to "/poster/small/tt1/img", load("https://images.metahub.space/poster/small/tt1/img"))
            assertEquals(200 to "/tmdb.jpg", load("https://images.metahub.space/poster/small/tt2/img"))
            repeat(2) { assertEquals(404, load("https://images.metahub.space/logo/medium/tt3/img").first) }
            assertEquals("asked once for what it doesn't have", 1, asked.count { it == "/titles/art/logo/tt3" })
            assertEquals(404, load("https://images.metahub.space/background/large/tt4/img").first)
            assertEquals(404, load("https://elsewhere.example/poster/small/tt5/img").first)
            assertTrue("/titles/art/background/tt4" in asked && asked.none { it == "/titles/art/poster/tt5" })

            answer = { Answer(503, "") }
            titles.ask("catalog/movie/top.json") { fromCinemeta }
            assertEquals("it is left alone", 404, load("https://images.metahub.space/poster/small/tt6/img").first)
            assertTrue(asked.none { it == "/titles/art/poster/tt6" })
        } finally {
            server.shutdown()
        }
    }
}
