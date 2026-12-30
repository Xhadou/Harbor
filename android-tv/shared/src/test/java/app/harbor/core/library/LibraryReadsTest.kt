package app.harbor.core.library

import app.harbor.core.titles.TitleModel
import app.harbor.core.titles.TitleSource
import app.harbor.core.titles.getJson
import app.harbor.tv.LibItem
import app.harbor.tv.LibraryRead
import app.harbor.tv.Meta
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class LibraryReadsTest {
    private fun item(id: String) = LibItem(_id = id, name = id, type = "movie")

    @Test fun `all who ask at once share one reading, and an unchanged library isn't fetched again`() = runTest {
        var time = 0L
        var mark = "1"
        val seen = ArrayList<String?>()
        val reads = LibraryReads({ time }) { _, had ->
            seen += had
            if (had == mark) null else LibraryRead(listOf(item("tt$mark")), mark)
        }
        listOf(async { reads.items("key") }, async { reads.items("key") }).forEach { assertEquals("tt1", it.await().single()._id) }
        assertEquals(listOf<String?>(null), seen)
        time = 10_000
        assertEquals("tt1", reads.items("key", within = 60_000).single()._id)
        assertEquals(1, seen.size)
        assertEquals("tt1", reads.items("key").single()._id)
        assertEquals(listOf(null, "1"), seen)
        // Something changed here: nobody is given the old one, however long it may be kept.
        mark = "2"
        reads.changed()
        assertEquals("tt2", reads.items("key", within = 60_000).single()._id)
        // Another login has nothing of this one's.
        reads.items("other", within = 60_000)
        assertEquals(listOf(null, "1", "1", null), seen)
    }

    @Test fun `a change while it is read makes the next one ask again`() = runTest {
        val answer = CompletableDeferred<Unit>()
        var asked = 0
        val reads = LibraryReads({ 0 }) { _, _ -> asked++; answer.await(); LibraryRead(listOf(item("tt$asked")), "$asked") }
        val first = async { reads.items("key") }
        runCurrent()
        reads.changed()
        answer.complete(Unit)
        first.await()
        assertEquals("tt2", reads.items("key").single()._id)
    }

    @Test fun `a child's library is asked about several at a time, and keeps its order`() = runTest {
        val may = CompletableDeferred<Unit>()
        var asked = 0
        val account = object : LibraryAccount {
            override suspend fun stremioKey() = "key"
            override suspend fun share() = null
            override fun watchesApart() = false
            override suspend fun privatePlaces() = emptyList<LibItem>()
            override suspend fun watchedMarks() = LibraryMarks()
            override suspend fun titles() = emptyList<KeptTitle>()
            override suspend fun recordTitle(meta: Meta, forms: List<String>, on: Boolean) = true
            override suspend fun recordOwnership(profile: String, ids: List<String>, on: Boolean, t: Long) = true
            override suspend fun library(key: String) = (1..9).map { item("tt$it").copy(_mtime = "2026-01-0${10 - it}T00:00:00.000Z") }
            override suspend fun setInLibrary(key: String, id: String, type: String, name: String, poster: String?, on: Boolean) {}
        }
        val library = TitleLibrary(account, { null }, isKid = true, allowed = { id, _ -> asked++; may.await(); id != "tt3" })
        val read = async { library.load() }
        runCurrent()
        assertEquals(6, asked)
        may.complete(Unit)
        assertEquals(listOf("tt1", "tt2", "tt4", "tt5", "tt6", "tt7", "tt8", "tt9"), read.await().saved.map { it.id })
    }

    @Test fun `a child without a connection may try a title again, and sees nothing of it until then`() = runTest {
        var reached = false
        val film = Meta(id = "tt2", type = "movie", name = "Film")
        val source = object : TitleSource {
            override suspend fun meta(m: Meta) = m
            override suspend fun place(m: Meta): LibItem? = null
            override suspend fun watched(m: Meta, place: LibItem?) = emptySet<String>() to false
        }
        val gate = KidsGate("k", Viewer.Kid(7), fetch = { url ->
            if (!reached) throw java.io.IOException("no connection")
            if ("/find/" in url) """{"movie_results":[{"id":2}]}"""
            else """{"release_date":"2000-01-01","genres":[{"id":35}],"release_dates":{"results":[{"iso_3166_1":"US","release_dates":[{"type":3,"certification":"G"}]}]}}"""
        })
        val model = TitleModel(backgroundScope, film, source, gate)
        model.load()
        assertTrue(model.state.value.failed && model.state.value.refused)
        assertFalse(model.state.value.loaded)
        reached = true
        model.load()
        assertFalse(model.state.value.failed || model.state.value.refused)
        assertTrue(model.state.value.loaded)
    }

    @Test fun `what is called off doesn't go on as if nothing had been found`() = runTest {
        var went = false
        val asking = launch { assertNull(getJson({ awaitCancellation() }, "https://example.invalid")); went = true }
        runCurrent()
        asking.cancel()
        asking.join()
        assertFalse(went)
    }
}
