package app.harbor.core.picker

import app.harbor.core.debrid.SourceServices
import app.harbor.core.streams.AddonStream
import app.harbor.core.streams.DebridSlug
import app.harbor.core.streams.ParsedStream
import app.harbor.core.streams.StreamParser
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class SourceHistoryTest {
    private fun parsed(title: String, addon: String = "a", url: String? = null, group: String? = null): ParsedStream =
        StreamParser.parse(AddonStream(addon, addon, title = title, url = url, behaviorHints = group?.let { AddonStream.BehaviorHints(bingeGroup = it) }))

    @Test fun keepsEpisodesTitlesAndSeasonsApart() {
        val clock = TestClock()
        val store = MemoryStore()
        val h = SourceHistory(store, clock.read)
        val one = parsed("Show.S01E01.1080p.WEB-DL-NTb", url = "https://key.test/secret/1", group = "g1")
        val two = parsed("Show.S02E01.720p.WEB-DL-FLUX", url = "https://key.test/secret/2", group = "g2")
        h.note(PlayedSource.of(one), "p", "tt1", 1, 1, locks = true)
        clock.advance(1000)
        h.note(PlayedSource.of(two), "p", "tt1", 2, 1, locks = true)
        assertEquals(true, h.played("p", "tt1", 1, 1)?.isFile(one))
        assertNull(h.played("p", "tt1", 1, 2))
        assertNull(h.played("q", "tt1", 1, 1))
        assertEquals("g2", h.last("p", "tt1")?.bingeGroup)
        assertNull(h.last("q", "tt1"))
        // A season keeps its own, for the whole device.
        assertEquals(listOf("g1", "g2", null), (1..3).map { h.season("tt1", it)?.bingeGroup })
        // No link is kept as it is.
        assertTrue(listOf("sources.played.p", "sources.series.p", "sources.seasons").none { "secret" in store.string(it)!! })
        clock.advance(31 * SourceHistory.day)
        assertNull(h.played("p", "tt1", 1, 1))
        assertNull(h.last("p", "tt1"))
        assertNotNull(h.season("tt1", 1))
        clock.advance(90 * SourceHistory.day)
        assertNull(h.season("tt1", 1))
    }

    @Test fun anAnimeEntryIsOneSeason() {
        val h = SourceHistory(MemoryStore())
        h.note(PlayedSource.of(parsed("Show - 05 [1080p]", group = "g")), "p", "kitsu:7", 1, 5, locks = true)
        assertEquals("g", h.season("kitsu:7", null)?.bingeGroup)
        assertEquals("g", h.season("kitsu:7", 4)?.bingeGroup)
        h.note(PlayedSource.of(parsed("Film", url = "https://x.test/1")), "p", "tt2", null, null, locks = true)
        assertNotNull(h.played("p", "tt2", null, null))
        assertNull(h.season("tt2", null))
    }

    @Test fun aPlaceholderIsNotGoneBackTo() {
        val store = MemoryStore()
        val h = SourceHistory(store)
        val one = parsed("Show.S01E01.1080p", url = "https://x.test/1")
        val two = parsed("Show.S01E01.720p", url = "https://x.test/2")
        h.note(PlayedSource.of(one), "p", "tt1", 1, 1, locks = false)
        h.drop(two, "p", "tt1", 1, 1)
        assertNotNull(h.played("p", "tt1", 1, 1))
        assertNull(h.season("tt1", 1))
        h.drop(one, "p", "tt1", 1, 1)
        assertNull(h.played("p", "tt1", 1, 1))
        h.note(PlayedSource.of(one), "p", "tt1", 1, 1, locks = false)
        h.forget("p")
        assertNull(store.string("sources.played.p"))
        assertNull(store.string("sources.series.p"))
    }

    @Test fun aStandInLeavesTheShowItsSource() {
        val h = SourceHistory(MemoryStore())
        val mine = PlayedSource.of(parsed("Show S01E01 [1080p]", group = "mine"))
        val other = PlayedSource.of(parsed("Show S01E02 [1080p]", group = "other"))
        h.note(mine, "p", "tt1", 1, 1, locks = true)
        h.note(other, "p", "tt1", 1, 2, locks = true, standsIn = true)
        assertEquals("other", h.played("p", "tt1", 1, 2)?.bingeGroup)
        assertEquals("mine", h.last("p", "tt1")?.bingeGroup)
        assertEquals("mine", h.season("tt1", 1)?.bingeGroup)
    }

    @Test fun keepsTheNewestTwoHundred() {
        val clock = TestClock()
        val h = SourceHistory(MemoryStore(), clock.read)
        for (i in 0 until 205) {
            clock.advance(1)
            h.note(PlayedSource.of(parsed("Film $i", url = "https://x.test/$i")), "p", "tt$i", null, null, locks = false)
        }
        assertNull(h.played("p", "tt4", null, null))
        assertNotNull(h.played("p", "tt5", null, null))
    }

    /** What the released app wrote, and what can't be read. */
    @Test fun readsOlderEntriesAndPassesOverBrokenOnes() {
        val store = MemoryStore()
        val h = SourceHistory(store, TestClock(2000).read)
        store.set("sources.played.p", """{"tt1":{"savedAt":1000,"url":"https://x.test/1","addonId":"https://key.test/secret","resolution":"1080p"},"tt2":7}""")
        assertEquals(true, h.played("p", "tt1", null, null)?.isFile(parsed("Film.1080p", url = "https://x.test/1")))
        assertFalse(h.played("p", "tt1", null, null).toString().contains("secret"))
        assertNull(h.played("p", "tt2", null, null))
        store.set("sources.played.p", "not json")
        assertNull(h.played("p", "tt1", null, null))
    }

    @Test fun aDeadSourceIsPassedOverUntilItsTimeIsUp() {
        val clock = TestClock()
        val store = MemoryStore()
        val dead = DeadSources(store, clock.read)
        val link = AddonStream("a", "A", url = "https://key.test/secret")
        val torrent = AddonStream("a", "A", infoHash = "AB".repeat(20))
        dead.mark(link, "timeout")
        dead.mark(torrent, "stub", ttl = 1000)
        assertFalse("secret" in store.string("sources.dead")!!)
        assertTrue(dead.list.has(link))
        // The torrent as a whole stands for every file in it.
        assertTrue(dead.list.has(torrent.copy(fileIdx = 2.0)))
        assertFalse(dead.list.has(AddonStream("a", "A", url = "https://x.test/2")))
        clock.advance(1001)
        assertFalse(dead.list.has(torrent))
        assertEquals(1, dead.count)
        dead.clear(link)
        assertEquals(0, dead.count)
        dead.mark(link, "timeout")
        dead.clearAll()
        assertFalse(dead.list.has(link))
    }

    @Test fun aShelfOfTheLastSearches() {
        val clock = TestClock()
        val q = SourceQuestion("movie", listOf("tt1"))
        val addon = Addon("https://a.test", "A", emptyList())
        val shelf = SourceShelf(clock.read)
        val choices = StreamChoices()
        val terms = SourceShelf.Terms(q, listOf(addon), emptyList(), choices)
        val stream = parsed("x", url = "https://x.test").stream
        fun kept(n: Int) = SourceShelf.Kept(mapOf(0 to List(n) { stream }), SourceServices(), emptyList(), listOf("a"))
        shelf.put(kept(0), "a", terms)
        assertNull(shelf.get("a", terms))
        shelf.put(kept(2), "a", terms)
        assertEquals(2, shelf.get("a", terms)?.streams?.get(0)?.size)
        // Another addon, service or order is another search.
        assertNull(shelf.get("a", SourceShelf.Terms(q, listOf(addon, addon), emptyList(), choices)))
        assertNull(shelf.get("a", SourceShelf.Terms(q, listOf(addon), listOf(DebridSlug.rd), choices)))
        assertNull(shelf.get("a", SourceShelf.Terms(q, listOf(addon), emptyList(), choices.copy(priority = listOf("a")))))
        clock.advance(30 * 60 * 1000 + 1)
        assertNull(shelf.get("a", terms))
        for (i in 0 until 81) {
            clock.advance(1)
            shelf.put(kept(1), "$i", terms)
        }
        assertNull(shelf.get("0", terms))
        assertNotNull(shelf.get("1", terms))
        assertEquals(80, shelf.count)
        shelf.drop("1")
        assertNull(shelf.get("1", terms))
        shelf.clear()
        assertEquals(0, shelf.count)
    }
}
