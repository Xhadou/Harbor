package app.harbor.core.browse

import app.harbor.core.base.FileSource
import app.harbor.core.data.BundledFiles
import app.harbor.core.data.BundledLists
import java.io.File
import java.io.FileNotFoundException
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** The Mac's TitleAwardsTests, as far as they are about the lists. */
class CanonPlaceTest {
    private val places = listOf("macos/Harbor/Lists", "src/data/curated", "src/data/film-registry", "src/data", "src/lib/providers/tmdb")
    private val bundled: FileSource = { name ->
        places.map { File("../..", "$it/$name") }.firstOrNull { it.isFile }?.inputStream() ?: throw FileNotFoundException(name)
    }
    private val lists = BundledLists(BundledFiles(bundled))

    @Test fun whereTheListsHaveIt() = runTest {
        val bad = lists.places("tt0903747", series = true)
        assertEquals(listOf("nyt-tv-100"), bad.map { it.id })
        assertEquals(1, bad[0].place)
        assertTrue(!bad[0].companion?.youtubeId.isNullOrEmpty())
        assertTrue(lists.places("tt0903747", series = false).isEmpty())
        // Vertigo: in the poll, the AFI's hundred, and the registry, which doesn't rank.
        val vertigo = lists.places("tt0052357", series = false)
        assertEquals("sight-and-sound-2022", vertigo.first().id)
        assertEquals(2, vertigo.first().place)
        assertEquals(null, vertigo.last().place)
        assertTrue(vertigo.size <= 4)
    }
}
