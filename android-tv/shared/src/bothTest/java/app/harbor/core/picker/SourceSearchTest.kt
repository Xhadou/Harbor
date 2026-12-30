package app.harbor.core.picker

import app.harbor.core.debrid.SourceServices
import app.harbor.core.streams.AddonStream
import app.harbor.core.streams.DebridHoldings
import app.harbor.core.streams.DebridSlug
import app.harbor.core.streams.StreamClock
import java.util.TimeZone
import java.util.concurrent.ConcurrentHashMap
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.toList
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class SourceSearchTest {
    private val hash = "ab".repeat(20)
    private fun addon(n: Int) = Addon("https://a$n.test/secret-$n", "Addon $n", listOf(Addon.Resource("stream", listOf("movie"), null)), "a$n")
    private val question = SourceQuestion("movie", listOf("tt1"))
    private val clock = StreamClock(1_760_000_000_000, 2025, TimeZone.getTimeZone("UTC"))
    private val asked = StreamChoices.Asked(type = "movie", id = "tt1", name = "Some Film", year = 2020)

    @Test fun saysWhichAddonsFailedAndHow() = runBlocking {
        val http = StubHTTP { r ->
            when {
                "a1." in r.url -> HTTPResponse(200, """{"streams":[{"name":"x","url":"https://x.test/f.mkv"}]}""")
                "a2." in r.url -> HTTPResponse(500, "")
                "a3." in r.url -> throw Unreachable()
                "a5." in r.url -> HTTPResponse(200, "<html>")
                else -> { delay(30_000); HTTPResponse(200, "{}") }
            }
        }
        val search = AddonClient(http).answers((1..5).map(::addon), question, StreamChoices(addonTimeout = 0.3))
        val got = search.answers.toList().associateBy { it.place }
        assertEquals(5, search.asked.size)
        assertEquals(1, got[0]?.streams?.size)
        assertNull(got[0]?.failure)
        assertEquals(
            listOf(AddonAnswer.Failure.refused, AddonAnswer.Failure.unreachable, AddonAnswer.Failure.timedOut, AddonAnswer.Failure.refused),
            (1..4).map { got[it]?.failure },
        )
        assertTrue(got.values.none { "secret" in it.name })
    }

    /** What the first few said is there while the others are still asked, and nobody is asked once it is no longer wanted. */
    @Test fun answersComeAsTheyAreGivenAndStopWhenLeft() = runBlocking {
        val http = StubHTTP { r -> if ("a1." !in r.url) delay(60_000); HTTPResponse(200, """{"streams":[{"url":"https://x.test/1"}]}""") }
        assertEquals("a1", AddonClient(http).answers((1..3).map(::addon), question, StreamChoices()).answers.first().id)
    }

    @Test fun anotherTypeOrNumberIsTriedOnlyWhenTheFirstGivesNothing() = runBlocking {
        val http = StubHTTP { r -> HTTPResponse(200, if ("/clips/" in r.url || "tmdb" in r.url) """{"streams":[{"url":"https://x.test/1"}]}""" else """{"streams":[]}""") }
        val own = Addon("https://own.test", "Own", listOf(Addon.Resource("stream", listOf("movie", "clips"), listOf("own:"))), "own")
        val both = Addon("https://both.test", "Both", listOf(Addon.Resource("stream", listOf("movie"), listOf("tt", "tmdb:"))), "both")
        val client = AddonClient(http)
        assertEquals(1, client.addonStreams(listOf(own), "movie", "own:1", StreamChoices()).size)
        assertEquals(1, client.answers(listOf(both), SourceQuestion("movie", listOf("tmdb:movie:1", "tt1")), StreamChoices()).answers.toList().single().streams.size)
        assertEquals(listOf("movie/own:1", "clips/own:1", "movie/tt1", "movie/tmdb:movie:1"), http.sent.map { it.url.substringAfter("/stream/").removeSuffix(".json") })
    }

    @Test fun anAddonAskedAheadIsNotAskedAgain() = runBlocking {
        val calls = ConcurrentHashMap<String, Int>()
        val http = StubHTTP { r ->
            val who = if ("a1." in r.url) "found" else if ("a2." in r.url) "nothing" else "fails"
            calls.merge(who, 1, Int::plus)
            delay(40)
            when (who) {
                "found" -> HTTPResponse(200, """{"streams":[{"name":"x","url":"https://x.test/f.mkv"}]}""")
                "nothing" -> HTTPResponse(200, """{"streams":[]}""")
                else -> HTTPResponse(500, "")
            }
        }
        val time = TestClock()
        val client = AddonClient(http)
        val ahead = AnswersAhead(now = time.read)
        val three = (1..3).map(::addon)
        suspend fun search() = client.answers(three, question, StreamChoices(), ahead).answers.toList().associateBy { it.place }
        client.askAhead(three, question, StreamChoices(), ahead)
        client.askAhead(three, question, StreamChoices(), ahead)
        // Still on their way: the search waits for those, and asks the one that failed itself.
        val got = search()
        assertEquals(1, got[0]?.streams?.size)
        assertNull(got[1]?.failure)
        assertEquals(AddonAnswer.Failure.refused, got[2]?.failure)
        assertEquals(mapOf("found" to 1, "nothing" to 1, "fails" to 2), calls.toMap())
        // An answer is given out once.
        search()
        assertEquals(2, calls["found"])
        // What found nothing isn't kept.
        client.askAhead(three, question, StreamChoices(), ahead)
        delay(400)
        search()
        assertEquals(mapOf("found" to 3, "nothing" to 4, "fails" to 5), calls.toMap())
        // Nor is an answer of two minutes ago.
        client.askAhead(three.take(1), question, StreamChoices(), ahead)
        delay(400)
        time.advance(120_000)
        search()
        assertEquals(5, calls["found"])
    }

    private fun stream(name: String, url: String? = null, page: String? = null, torrent: Boolean = false) =
        AddonStream("a", "A", name = "A 1080p", title = name, url = url, externalUrl = page, infoHash = if (torrent) hash else null)

    @Test fun aTorrentTheServiceHoldsNeedsNoPeers() {
        val all = listOf(stream("Some.Film.2020.1080p.WEB-DL.mkv 👤 0", torrent = true), stream("Some Film 2020 1080p WEB-DL", page = "https://p.test"))
        val without = RankedSources.found(all, asked, StreamChoices(), clock = clock)
        assertEquals(listOf(true), without.all.map { it.stream.opensPage })
        assertEquals(0, without.playable.size)
        assertEquals(2, without.raw)
        val services = SourceServices(slugs = listOf(DebridSlug.tb), holdings = listOf(DebridHoldings(DebridSlug.tb, cachedHashes = setOf(hash))))
        val held = RankedSources.found(all, asked, StreamChoices(), services = services, clock = clock)
        assertTrue(held.playable.first().parsed.heldByDebrid)
        assertFalse(held.playable.first().parsed.playsFromPeers)
        assertEquals(true, held.primary?.parsed?.heldByDebrid)
    }

    @Test fun aSourceIsKnownByItsLinkOrItsTorrentsFile() {
        fun key(j: String) = AddonStream.of(json(j)).sourceKey
        assertEquals("torrent:$hash/3", key("""{"infoHash":"${hash.uppercase()}","fileIdx":3}"""))
        assertEquals("torrent:$hash/", key("""{"infoHash":"$hash","fileIdx":-1}"""))
        assertNull(key("""{"externalUrl":"https://a"}"""))
        assertNull(key("""{"url":"magnet:?x"}"""))
        assertEquals("youtube:abc", key("""{"ytId":"abc"}"""))
        assertEquals("https://a/1", key("""{"url":"https://a/1","infoHash":"$hash"}"""))
    }
}
