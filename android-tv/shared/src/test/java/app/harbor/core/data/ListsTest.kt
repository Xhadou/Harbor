package app.harbor.core.data

import app.harbor.core.base.FileSource
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.test.runTest
import kotlin.coroutines.cancellation.CancellationException
import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.io.FileNotFoundException

/** The Mac's BundledListsTests, as far as they are about reading. */
class ListsTest {
    private val repo = File("../..")
    private val places = listOf("macos/Harbor/Lists", "src/data/curated", "src/data/film-registry", "src/data", "src/lib/providers/tmdb")
    private val bundled: FileSource = { name ->
        places.map { File(repo, "$it/$name") }.firstOrNull { it.isFile }?.inputStream() ?: throw FileNotFoundException(name)
    }
    private val lists = BundledLists(BundledFiles(bundled))

    @Test fun everyListIsThereWithItsTitles() = runTest {
        val all = lists.lists()
        assertEquals(15, all.size)
        assertEquals(listOf("nyt-tv-100", "national-film-registry-latest"), all.filter { it.isRow }.map { it.id })
        for (l in all) {
            val items = lists.items(l)
            assertEquals(l.id, l.count, items.size)
            assertEquals("${l.id} lists a title twice", items.size, items.map { it.imdb }.toSet().size)
        }
    }

    @Test fun badgesSayWhatTheOrderIs() = runTest {
        val all = lists.lists()
        fun badge(id: String) = all.first { it.id == id }.let { it.badge(it.head[0]) }
        assertEquals("1", badge("nyt-tv-100"))
        assertTrue(badge("criterion-collection") != null)
        assertEquals(null, badge("national-film-registry"))
        assertTrue(badge("tiff-peoples-choice")!!.toInt() > 1970)
        val nyt = all.first()
        assertEquals("series", nyt.type(nyt.head[0]))
        assertEquals("Breaking Bad", nyt.head[0].title)
        assertEquals("https://images.metahub.space/poster/small/tt0903747/img", nyt.poster(nyt.head[0]))
        assertEquals("https://images.metahub.space/background/medium/tt0903747/img", nyt.backdrops[0])
    }

    @Test fun aListIsSorted() = runTest {
        val l = lists.lists().first { it.id == "sight-and-sound-2022" }
        val years = CuratedList.sorted(l.head, CuratedList.Sort.Oldest).mapNotNull { it.year }
        assertTrue(years.isNotEmpty() && years == years.sorted())
        assertEquals(l.head, CuratedList.sorted(l.head, CuratedList.Sort.Order))
    }

    @Test fun theRegistryHasItsNotes() = runTest {
        val (notes, years) = lists.registry()
        assertEquals(2012, years["tt0050086"])
        assertTrue(notes["tt0050086"]!!.note!!.startsWith("Considered to be one of the best westerns"))
        assertTrue(notes.values.any { !it.crew.isNullOrEmpty() && it.crew!![0].names.isNotEmpty() })
    }

    @Test fun studiosAndNetworks() = runTest {
        val top = lists.brands(Brand.Kind.Studio)
        val all = lists.brands(Brand.Kind.Studio, all = true)
        assertEquals("Universal Pictures", top.first().name)
        assertTrue(top.first().logo!!.startsWith("https://image.tmdb.org/t/p/w300/"))
        assertTrue(all.size > top.size)
        assertEquals("Pixar", Brand.sorted(all, Brand.Sort.Alpha, text = "pixar").first().name)
        val us = Brand.sorted(all, Brand.Sort.Titles, country = "US")
        assertTrue(us.all { it.country == "US" } && us[0].count >= us[1].count)
        assertEquals("US", Brand.countries(all).first())
        assertTrue(lists.brands(Brand.Kind.Network).all { it.kind == "tv" })
    }

    @Test fun awardsAndTheirWinners() = runTest {
        val awards = lists.awards()
        val oscar = awards.first { it.type == "oscar" }
        assertEquals("Oscar", oscar.label)
        assertTrue(oscar.categories.isNotEmpty() && !oscar.isAnime)
        val history = lists.awardHistory()
        assertTrue(awards.all { it.type in history })
        assertTrue(history.getValue("oscar").getValue("best_picture").entries.any { it.won == true && it.imdb != null })

        val anime = lists.animeAwards()
        assertEquals(5, anime.size)
        for (a in anime) assertTrue(a.type, lists.animeWinners(a.file!!).values.all { it.winners.isNotEmpty() })
        assertEquals("kitsu:13273", lists.animeAwardIds()["made in abyss"])
    }

    @Test fun withoutTheFilesNothingIsListed() = runTest {
        val none = BundledLists(BundledFiles { throw FileNotFoundException(it) })
        assertTrue(none.lists().isEmpty())
        assertTrue(none.brands(Brand.Kind.Studio).isEmpty())
        assertTrue(none.awards().isEmpty() && none.awardHistory().isEmpty() && none.animeAwardIds().isEmpty())
        assertTrue(none.registry().notes.isEmpty())
    }

    @Test fun onlyWhatAFileCanDoWrongIsSwallowed() {
        assertThrows(OutOfMemoryError::class.java) { runBlocking { BundledLists(BundledFiles { throw OutOfMemoryError() }).brands(Brand.Kind.Studio) } }
        assertThrows(CancellationException::class.java) { runBlocking { BundledLists(BundledFiles { throw CancellationException() }).brands(Brand.Kind.Studio) } }
    }
}
