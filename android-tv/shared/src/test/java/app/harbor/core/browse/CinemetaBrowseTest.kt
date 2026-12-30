package app.harbor.core.browse

import java.util.concurrent.atomic.AtomicInteger
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.async
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import app.harbor.tv.TitleService

@OptIn(kotlinx.coroutines.ExperimentalCoroutinesApi::class)
class CinemetaBrowseTest {
    private val asked = AtomicInteger()
    private var status = 200
    private var clock = 0L
    private var hold = CompletableDeferred(Unit)
    private val away = TitleService(Fetch { _, _, _ -> Answer(404, "") })
    private val cinemeta = CinemetaBrowse(Fetch { _, _, _ -> asked.incrementAndGet(); hold.await(); Answer(status, """{"metas":[{"id":"tt1","type":"movie","name":"A"}]}""") }, away) { clock }

    @Test fun rowsAndTheBigPictureShareOneAnswer() = runTest {
        hold = CompletableDeferred()
        val both = List(2) { async { cinemeta.top("movie") } }
        runCurrent()
        hold.complete(Unit)
        assertEquals(listOf("tt1", "tt1"), both.map { it.await().single().id })
        cinemeta.top("movie")
        assertEquals(1, asked.get())
        cinemeta.top("movie", "Drama"); cinemeta.top("series")
        assertEquals(3, asked.get())
        clock = 60_000
        cinemeta.top("movie")
        assertEquals("later it is asked again", 4, asked.get())
    }

    @Test fun aFailureIsSharedButNotKept() = runTest {
        status = 503
        hold = CompletableDeferred()
        val both = List(2) { async { runCatching { cinemeta.top("movie") } } }
        runCurrent()
        hold.complete(Unit)
        assertTrue(both.all { it.await().isFailure })
        assertEquals(1, asked.get())
        clock = 1; status = 200
        assertEquals(1, cinemeta.top("movie").size)
    }
}
