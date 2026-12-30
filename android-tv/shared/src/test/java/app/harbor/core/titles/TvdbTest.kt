package app.harbor.core.titles

import app.harbor.core.Fixtures
import app.harbor.core.base.OwnThread
import app.harbor.tv.Parser
import app.harbor.tv.Video
import app.harbor.tv.metaOf
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.delay
import kotlinx.coroutines.test.runTest
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.Collections

/** TheTVDB's orders, on the answers and the orders the Mac's EpisodesTests hold them against: the released app's own. */
class TvdbTest {
    private val golden = Fixtures.json("episodes")
    private val base = "https://api4.thetvdb.com/v4"
    private var now = 1_798_020_000_000L
    private val day = 86_400_000L

    private class Kept : TitleStore {
        val all = java.util.concurrent.ConcurrentHashMap<String, String>()
        override fun get(key: String): String? = all[key]
        override fun set(key: String, value: String) { all[key] = value }
    }

    private inner class There(private val base: String = this@TvdbTest.base, val other: suspend (HttpAsk) -> HttpReply? = { null }) {
        val sent: MutableList<HttpAsk> = Collections.synchronizedList(mutableListOf())
        val logins: Int get() = sent.count { it.url.endsWith("/login") }
        val send: Send = { a ->
            sent += a
            other(a) ?: golden["answers"][a.url.removePrefix(base)]?.let { HttpReply(200, JsonObject(mapOf("data" to it)).toString()) } ?: HttpReply(404, "{}")
        }
    }

    private fun tvdb(there: There, kept: TitleStore = Kept(), key: String? = "key", service: String = "") =
        Tvdb(key, service, kept, there.send, clock = { now }, pause = {})

    private fun plain(o: TvdbOrder?): List<String> = o?.seasons.orEmpty().flatMap { s ->
        listOf("${s.number} ${s.name}") + s.episodes.map { e -> "${e.id} ${e.season}:${e.episode} ${e.note.name ?: "-"}|${e.note.overview ?: "-"}|${e.note.still ?: "-"}|${e.note.aired ?: "-"}|${e.note.runtime ?: 0}" }
    }

    private fun plain(o: JsonElement?): List<String> = o["seasons"].list.flatMap { s ->
        listOf("${s["number"].int} ${s["name"].text}") + s["episodes"].list.map { e ->
            "${e["id"].int} ${e["season"].int}:${e["episode"].int} ${e["name"].content ?: "-"}|${e["overview"].content ?: "-"}|${e["still"].content ?: "-"}|${e["aired"].content ?: "-"}|${e["runtime"].int ?: 0}"
        }
    }

    @Test fun ordersAreBuiltAsTheCurrentAppBuildsThem() = runTest {
        val all = golden["orders"].list
        assertTrue(all.size > 5)
        for (g in all) {
            val kind = TvdbOrder.Kind.valueOf(g["kind"].text!!)
            val lang = g["lang"].text!!
            val t = tvdb(There())
            val got = t.order("tt0000001", kind, lang)
            assertEquals("$kind $lang", plain(g["order"]), plain(got))
            assertEquals("$kind $lang", g["order"].let { it == null || it is JsonNull }, got == null)
            if (got != null) assertEquals("$kind $lang", plain(g["named"]), plain(t.named(got, "tt0000001", lang)))
        }
        val t = tvdb(There())
        assertEquals(golden["kinds"].list.map { "${it["value"].text} ${it["label"].text}" }, t.kinds("tt0000002").map { "${it.first.name} ${it.second}" })
        assertTrue(t.kinds("tt0000003").isEmpty())
        for (l in golden["languages"].list) assertEquals(l.list[1].text, Tvdb.language(l.list[0].text!!))
        for (s in golden["series"].list) assertEquals(s["series"].int, t.series(s["id"].text!!))
    }

    @Test fun anOrderIsKeptOnDiskWithItsNames() = runTest {
        val kept = Kept()
        val a = tvdb(There(), kept)
        a.named(a.order("tt0000001", TvdbOrder.Kind.dvd, "eng")!!, "tt0000001", "eng")
        val there = There()
        val b = tvdb(there, kept)
        val again = b.order("tt0000001", TvdbOrder.Kind.dvd, "eng")!!
        assertEquals(listOf("Box One", "Second Box"), again.seasons.map { it.name })
        assertEquals(listOf("/login", "/search/remoteid/tt0000001"), there.sent.map { it.url.removePrefix(base) })
        assertEquals(again, b.named(again, "tt0000001", "eng"))
        assertEquals(2, there.sent.size)
        now += 4 * day
        b.order("tt0000001", TvdbOrder.Kind.dvd, "eng")
        assertTrue(there.sent.size > 3)
    }

    @Test fun anOldTokenIsRenewedOnceAndAPartOfAListIsNoList() = runTest {
        var turned = 0
        val there = There { if (it.url.endsWith("/login") || ++turned > 1) null else HttpReply(401, "") }
        assertEquals(6, tvdb(there).kinds("tt0000001").size)
        assertEquals(2, there.logins)
        assertEquals(there.sent.size - 2, there.sent.count { it.headers["Authorization"] == "Bearer t" })

        val closed = There { if (it.url.endsWith("/login")) HttpReply(401, "") else null }
        assertNull(tvdb(closed).order("tt0000001", TvdbOrder.Kind.aired, "eng"))
        assertEquals(1, closed.sent.size)

        val half = There {
            if ("/episodes/default?" !in it.url) null
            else if (!it.url.endsWith("page=0")) HttpReply(500, "")
            else HttpReply(200, """{"data":{"episodes":[${(1..500).joinToString(",") { n -> """{"id":$n,"number":$n,"seasonNumber":1}""" }}]}}""")
        }
        assertNull(tvdb(half).order("tt0000001", TvdbOrder.Kind.aired, "eng"))
    }

    @Test fun severalAtOnceSignInOnce() = runTest {
        for (closed in listOf(false, true)) {
            val there = There { a ->
                if (!a.url.endsWith("/login")) null
                else { delay(50); if (closed) HttpReply(401, "") else null }
            }
            val t = tvdb(there)
            val got = List(5) { async { t.series("tt000000${it % 2 + 1}") } }.awaitAll()
            assertEquals(List(5) { if (closed) null else 55 }, got)
            assertEquals(1, there.logins)
        }
    }

    @Test fun withoutAKeyHarborsServiceIsAsked() = runTest {
        val service = "https://harbor.test"
        val there = There("$service/api/tvdb/v4")
        val t = tvdb(there, key = " ", service = service)
        assertEquals(golden["kinds"].list.size, t.kinds("tt0000002").size)
        assertFalse(t.hasKey)
        assertTrue(there.sent.all { it.url.startsWith("$service/api/tvdb/v4/") && "Authorization" !in it.headers })
    }

    @Test fun anEntryHasItsPartOfTheShowAndTheRestOnItsOwn() = runTest {
        val whole = tvdb(There()).order("tt0000001", TvdbOrder.Kind.aired, "eng")!!
        val second = whole.seasons.first { it.number == 2 }
        val videos = (second.episodes.map { it.season to it.episode } + (99 to 1)).mapIndexed { i, (s, e) ->
            Video(id = "kitsu:7:${i + 1}", season = 1, episode = i + 1, imdbSeason = s, imdbEpisode = e)
        }
        val part = whole.of(videos, "Extras")!!
        assertEquals(listOf(2, TvdbOrder.REST), part.seasons.map { it.number })
        assertEquals(second.episodes, part.seasons[0].episodes)
        assertEquals("Extras", part.seasons[1].name)
        assertEquals(listOf(videos.size), part.seasons[1].episodes.map { it.episode })
        assertNull(whole.of(listOf(Video(id = "kitsu:7:1", season = 1, episode = 1)), "Extras"))
    }

    @Test fun anAnimesEpisodeGoesByWhereItAired() {
        fun video(json: String) = metaOf(Parser.parseToJsonElement("""{"id":"x","videos":[$json]}"""))!!.videos.single()
        val v = video("""{"id":"kitsu:8671:1","season":1,"episode":1,"imdbSeason":2,"imdbEpisode":1}""")
        assertEquals("1:1", v.key)
        assertEquals(SeasonEpisode(2, 1), v.place)
        assertNull(video("""{"id":"kitsu:1:4","season":1,"episode":4}""").place)
        assertEquals(SeasonEpisode(3, 4), video("""{"id":"tt1:3:4","season":3,"episode":4}""").place)
    }

    @Test fun aLongShowIsNotGoneThroughWhereThePageIsDrawn() {
        val pages = (0..2).map { p ->
            """{"data":{"episodes":[${(p * 500 until minOf(p * 500 + 500, 1_100)).joinToString(",") {
                """{"id":$it,"seasonNumber":${it / 100 + 1},"number":${it % 100 + 1},"name":"Name of $it","aired":"2010-01-01","overview":"What happens in this one, told in a sentence or two."}"""
            }}]}}"""
        }
        val send: Send = { a ->
            HttpReply(200, if ("remoteid" in a.url) """{"data":[{"series":{"id":7}}]}""" else if ("/episodes/" in a.url) pages[a.url.substringAfter("page=").toInt()] else """{"data":{"seasons":[]}}""")
        }
        val kept = Kept()
        fun ask() = suspend { Tvdb(null, "https://service.test", kept, send, pause = {}).order("tt1", TvdbOrder.Kind.aired, "eng") }
        OwnThread().use { main ->
            main.run(ask())
            // From disk, then anew.
            for (turn in 0..1) {
                if (turn == 1) kept.all.clear()
                val (got, cost) = main.run(ask())
                assertNotNull(got)
                assertEquals(1_100, got!!.seasons.sumOf { it.episodes.size })
                assertTrue("${cost.bytes / 1024} KB on the thread that draws", cost.bytes < 100_000)
            }
        }
    }
}
