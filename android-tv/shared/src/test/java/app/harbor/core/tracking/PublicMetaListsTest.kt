package app.harbor.core.tracking

import app.harbor.core.streams.content
import app.harbor.core.streams.looseInt
import app.harbor.core.streams.obj
import app.harbor.tv.FakePrefs
import app.harbor.tv.Meta
import app.harbor.tv.Parser
import app.harbor.tv.PublicMetaDb
import app.harbor.tv.Trackers
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test

/** The site's lists in memory, and a way to fail. */
private class PmdbListSite {
    class Item(val id: String, val tmdb: Int, val media: String)

    var key = "pm-1"
    var lists = mutableListOf<Triple<String, String, String>>()
    val items = mutableMapOf<String, MutableList<Item>>()
    val fail = mutableListOf<Int>()

    private fun ok(j: String) = PmdbListReply(200, j)

    fun answer(method: String, url: String, headers: Map<String, String>, sent: String?): PmdbListReply {
        val u = java.net.URI(url)
        if (headers["Authorization"] != "Bearer $key") return PmdbListReply(401)
        if (fail.isNotEmpty()) return PmdbListReply(fail.removeAt(0))
        val body = sent?.let { Parser.parseToJsonElement(it).obj }.orEmpty()
        val parts = u.path.trim('/').split('/')
        val page = u.query.orEmpty().split('&').firstOrNull { it.startsWith("page=") }?.substringAfter('=')?.toInt() ?: 1
        return when {
            parts[2] != "lists" -> PmdbListReply(404)
            method == "GET" && parts.size == 3 -> {
                val all = lists.drop((page - 1) * 100).take(100)
                ok("""{"items":[${all.joinToString(",") { """{"id":"${it.first}","name":"${it.second}","type":"${it.third}","item_count":1}""" }}],"total":${lists.size}}""")
            }
            method == "POST" && parts.size == 3 -> {
                lists.add(Triple("made", "Watchlist", "watchlist"))
                ok("""{"item":{"id":"made","name":"Watchlist","type":"watchlist"}}""")
            }
            method == "GET" && parts.size == 5 -> {
                val i = items[parts[3]].orEmpty()
                ok("""{"items":[${i.joinToString(",") { """{"id":"${it.id}","tmdb_id":${it.tmdb},"media_type":"${it.media}","list_id":"${parts[3]}","title":"A film","year":1999,"poster":"/p.jpg","created":"2026-01-02 03:04:05.000Z"}""" }}],"total":${i.size}}""")
            }
            method == "POST" && parts.size == 5 -> {
                items.getOrPut(parts[3]) { mutableListOf() }.add(Item("i${items.size}", body["tmdb_id"].looseInt!!, body["media_type"].content!!))
                ok("""{"success":true}""")
            }
            method == "DELETE" && parts.size == 6 -> { items[parts[3]]?.removeAll { it.id == parts[5] }; PmdbListReply(204) }
            else -> PmdbListReply(404)
        }
    }
}

class PublicMetaListsTest {
    private var clock = 1_800_000_000_000L
    private val waits = mutableListOf<Long>()
    private val site = PmdbListSite()
    private val prefs = FakePrefs()
    private val trackers = Trackers(prefs, "t", { "me" })
    private val db = PublicMetaDb(trackers, prefs)
    private val p = PublicMetaLists(db, trackers, prefs, { m, u, h, b -> site.answer(m, u, h, b) }, { clock }, { ms -> waits.add(ms); clock += ms })

    private fun connect() = trackers.connectOwn("me", PublicMetaDb.KEY, """{"apiKey":"pm-1","validatedAt":1}""")

    private suspend fun failsWith(expected: PmdbFailure, block: suspend () -> Unit) {
        try {
            block()
            fail("expected a failure")
        } catch (e: PmdbFailure) {
            assertEquals(expected, e)
        }
    }

    @Test fun titlesGoOnTheListAndOff() = runTest {
        val film = Meta(id = "tmdb:movie:550", type = "movie", name = "Fight Club")
        assertNull(p.standing("me", film))
        connect()
        // The first press makes the watchlist.
        val none = p.standing("me", film)!!
        assertNull(none.list)
        assertFalse(none.on)
        assertTrue(p.toggle("me", none).on)
        assertEquals(1, site.lists.size)
        val on = p.standing("me", film)!!
        assertTrue(on.on)
        assertEquals("Watchlist", on.list)
        val items = p.items("me", "made")
        assertEquals("tmdb:movie:550", items[0].meta.id)
        assertEquals("https://image.tmdb.org/t/p/w500/p.jpg", items[0].poster)
        assertEquals(1_767_323_045_000L, items[0].added)
        assertFalse(p.toggle("me", on).on)
        assertTrue(p.items("me", "made").isEmpty())
        // A list that is gone isn't another one.
        p.setUsual("me", "gone")
        failsWith(PmdbFailure.missing) { p.standing("me", film) }
    }

    @Test fun aLongListIsReadWhole() = runTest {
        connect()
        site.lists = MutableList(230) { Triple("l$it", "List $it", "custom") }
        assertEquals(230, p.lists("me").size)
    }

    @Test fun aBusySiteIsAskedAgain() = runTest {
        connect()
        site.fail.addAll(listOf(429, 503))
        assertTrue(p.lists("me").isEmpty())
        assertEquals(listOf(1000L, 2000L), waits.filter { it >= 1000 })
    }

    @Test fun aRefusedKeyIsGoneHere() = runTest {
        connect()
        site.key = "pm-2"
        failsWith(PmdbFailure.read) { p.lists("me") }
        assertNull(db.session("me"))
    }
}
