package app.harbor.phone

import app.harbor.core.browse.Answer
import app.harbor.core.browse.BrowseFailure
import app.harbor.core.browse.Fetch
import app.harbor.core.browse.Sagas
import app.harbor.core.browse.TmdbBrowse
import app.harbor.phone.pages.library.SagaList
import app.harbor.tv.COLLECTIONS_CATALOG
import app.harbor.tv.COLLECTION_CATEGORIES
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.net.URLDecoder

/** The page of film series, on TMDB's answers from a stand-in. */
class SagaListTest {
    private val asked = java.util.Collections.synchronizedList(ArrayList<String>())
    /** What a path answers; null is a 404. */
    private var there: (path: String, page: Int) -> String? = { _, _ -> null }
    private val tmdb = TmdbBrowse("k", sleep = {}, fetch = Fetch { url, _, _ ->
        val path = url.substringAfter("/3/").substringBefore('?')
        val query = url.substringAfter('?').split('&').associate { it.substringBefore('=') to URLDecoder.decode(it.substringAfter('='), "UTF-8") }
        asked += path + (query["query"]?.let { " $it ${query["page"] ?: 1}" } ?: "")
        there(path, query["page"]?.toInt() ?: 1)?.let { Answer(200, it) } ?: Answer(404, "{}")
    })

    private fun list(query: String = "", category: String? = null, kid: Boolean = false) = SagaList(SagaList.feed(tmdb, kid, query, category))
    private fun hits(pages: Int, vararg all: Pair<Int, String>) =
        """{"total_pages":$pages,"results":[${all.joinToString(",") { """{"id":${it.first},"name":"${it.second}","backdrop_path":"/${it.first}.jpg"}""" }}]}"""
    private fun films(n: Int, genre: Int) = """{"name":"x","parts":[${(1..n).joinToString(",") { """{"id":$it,"title":"F$it","poster_path":"/p.jpg","genre_ids":[$genre]}""" }}]}"""

    @Test fun `Harbor's own choice stands first, each of it`() = runTest {
        val l = list()
        assertEquals(COLLECTIONS_CATALOG.map { it.name }, l.items.map { it.name })
        // Many of them have no number of their own.
        assertTrue(l.items.count { it.id == 0L } > 50)
        assertEquals(l.items.size, l.items.map { it.key }.toSet().size)
        there = { _, _ -> hits(1, 1 to "Star Wars Collection", 2 to "Own Set Collection") }
        l.more()
        assertEquals("Own Set", l.items.last().name)
        assertEquals(COLLECTIONS_CATALOG.size + 1, l.items.size)
        assertTrue(l.done)
        for (c in COLLECTION_CATEGORIES) assertEquals(COLLECTIONS_CATALOG.filter { c in it.cats }.map { it.name }, list(category = c).items.map { it.name })
    }

    @Test fun `a page with nothing new is not the end`() = runTest {
        there = { _, page -> if (page < 3) hits(9, 10 to "Star Wars Collection") else hits(9, 30 to "Third") }
        val l = list()
        l.more()
        assertEquals("Third", l.items.last().name)
        assertFalse(l.done)
        assertFalse(l.going)
    }

    @Test fun `a category goes past pages none of which fit`() = runTest {
        // Four pages a pull: the first pull brings nothing.
        there = { path, page ->
            if (path == "search/collection") hits(20, page to "Set $page") else films(5, if (path == "collection/6") 27 else 99)
        }
        val l = list(category = "Horror")
        val own = l.items.size
        l.more()
        assertEquals("Set 6", l.items[own].name)
        assertFalse(l.done)
    }

    @Test fun `it does not look without end`() = runTest {
        there = { path, page -> if (path == "search/collection") hits(500, page to "Set $page") else films(5, 99) }
        val l = list(category = "Horror")
        l.more()
        assertEquals(12, asked.count { it.startsWith("search/collection") })
        assertFalse(l.going)
        l.more()
        assertEquals("seen again, it goes on where it stopped", 24, asked.count { it.startsWith("search/collection") })
    }

    @Test fun `a later page that didn't come is asked for again`() = runTest {
        var up = true
        there = { _, page -> if (up) hits(3, page * 10 to "Set $page") else null }
        val l = list("set")
        l.more()
        up = false
        l.more()
        assertTrue(l.stuck)
        assertFalse(l.done)
        assertEquals(listOf("Set 1"), l.items.map { it.name })
        up = true
        l.more()
        assertFalse(l.stuck)
        assertEquals(listOf("Set 1", "Set 2"), l.items.map { it.name })
        l.more()
        assertEquals(listOf("Set 1", "Set 2", "Set 3"), l.items.map { it.name })
        assertTrue(l.done)
        val before = asked.size
        l.more()
        assertEquals(before, asked.size)
    }

    @Test fun `a search has only what it finds, and a first page that fails says so`() = runTest {
        val l = list(" star ")
        assertTrue(l.items.isEmpty() && !l.done)
        l.more()
        assertTrue(l.items.isEmpty() && l.stuck && !l.done)
        there = { _, _ -> hits(1, 10 to "Star Wars Collection") }
        l.more()
        assertEquals(listOf("Star Wars"), l.items.map { it.name })
        assertEquals("search/collection star 1", asked.last())
        there = { _, _ -> hits(0) }
        assertTrue(list("zzz").also { it.more() }.run { items.isEmpty() && done && !stuck })
    }

    @Test fun `a child has none and asks for nothing`() = runTest {
        val l = list(kid = true)
        l.more()
        assertTrue(l.items.isEmpty() && l.done && asked.isEmpty())
    }

    @Test fun `one without a number is found by its name`() = runTest {
        there = { path, _ ->
            when (path) {
                "search/collection" -> hits(1, 4 to "Star Trek: Phase II", 5 to "Star Trek Collection")
                "collection/5" -> films(3, 878)
                else -> null
            }
        }
        val sagas = Sagas(tmdb, isKid = false) { it }
        assertEquals(3, sagas.saga(0, "Star Trek")!!.parts.size)
        assertFalse("collection/0" in asked)
        // One whose number is no longer TMDB's.
        assertEquals(3, sagas.saga(77, "Star Trek")!!.parts.size)
        there = { path, _ -> if (path == "search/collection") hits(0) else null }
        assertNull(sagas.saga(0, "Star Trek"))
        assertTrue(runCatching { Sagas(TmdbBrowse(null), isKid = false) { it }.saga(5) }.exceptionOrNull() is BrowseFailure.NoKey)
    }
}
