package app.harbor.phone.player

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshots.Snapshot
import app.harbor.phone.base.AfterFilm
import app.harbor.phone.base.Way
import app.harbor.tv.GuessedPlace
import app.harbor.tv.Meta
import java.io.File
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.cancel
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** A film and its page come and go together, and what a wait for the link must not lose. */
class FilmEndsTest {
    private val scope = CoroutineScope(Dispatchers.Unconfined)
    private val request = PlaybackRequest(Meta(id = "tt1", type = "movie", name = "Film"), "tt1", "tt1", FilmSource("a"), auto = true)

    @After fun stop() = scope.cancel()

    @Test fun whicheverWayThePageGoesTheFilmEnds() {
        val roads = mapOf<String, (Way) -> Unit>(
            "back" to { it.back() },
            "another profile, or signed out" to { it.startOver() },
            "the model's history went on without it" to { it.film = null },
        )
        for ((road, go) in roads) {
            val ended = mutableListOf<String>()
            val way = Way().apply { filmGone = { ended += it.id } }
            way.film = request
            // Another in its place ends the first by itself.
            way.film = request.copy(id = "second")
            assertEquals(road, emptyList<String>(), ended)
            go(way)
            assertEquals(road, listOf("second"), ended)
            go(way)
            assertEquals(road, listOf("second"), ended)
        }
    }

    @Test fun aLinkWaitsForTheFilmsEnd() {
        var film by mutableStateOf(false)
        val opened = mutableListOf<String>()
        val after = AfterFilm(scope) { film }
        after.go { opened += "at once" }
        film = true; Snapshot.sendApplyNotifications()
        after.go { opened += "first" }
        after.go { opened += "second" }
        assertEquals(listOf("at once"), opened)
        film = false; Snapshot.sendApplyNotifications()
        assertEquals(listOf("at once", "second"), opened)
        film = true; Snapshot.sendApplyNotifications(); film = false; Snapshot.sendApplyNotifications()
        assertEquals(2, opened.size)
    }

    @Test fun startingOverHoldsWhileTheLinkIsFetched() {
        val link = CompletableDeferred<OpenedFilm>()
        val begun = mutableListOf<Long>()
        val opening = Opening(scope, { _, from -> begun += from }, { throw it })
        opening.begin(1_800_000) { link.await() }
        opening.from = 0
        link.complete(OpenedFilm("https://film.test/a.mkv"))
        assertEquals(listOf(0L), begun)
    }

    @Test fun aGuessedTimeIsNotTold() {
        val host = object : FilmHost {
            override var fills = false
            override suspend fun open(s: FilmSource, r: PlaybackRequest, again: Boolean) = OpenedFilm("")
            override fun guessedPlace(r: PlaybackRequest) = GuessedPlace(1_320_000, 0.5).takeIf { r.auto }
        }
        assertNull(host.toldPlace(request, 1_320_000))
        assertEquals("known here", 900_000L, host.toldPlace(request, 900_000))
        assertEquals(1_320_000L, host.toldPlace(request.copy(auto = false), 1_320_000))
    }

    @Test fun whatIsOpenedAnewCallsOffTheOneBefore() {
        val first = CompletableDeferred<OpenedFilm>()
        val begun = mutableListOf<String>(); val failed = mutableListOf<Exception>()
        val opening = Opening(scope, { film, _ -> begun += film.url }, { failed += it })
        opening.begin(5) { first.await() }
        opening.begin(7) { OpenedFilm("b") }
        first.complete(OpenedFilm("a"))
        assertEquals(listOf("b"), begun)
        opening.begin(9) { throw OpenFailure() }
        assertEquals(1, failed.size)
        assertEquals(9L, opening.from)
    }

    @Test fun oneMinuteWatchedIsOneMinuteOfAChildsDay() {
        val s = SecondsSeen()
        assertEquals(60, (0..60_000L step 250).count { s.due(true, it) })
        // Ticks that come late lose nothing.
        val late = SecondsSeen()
        assertEquals(60, (0..60_300L step 270).count { late.due(true, it) })
        assertFalse(s.due(false, 70_000)); assertFalse(s.due(true, 90_000)); assertTrue(s.due(true, 91_000))
        // The film counts by itself: a second place that does would take the day away twice as fast.
        val root = generateSequence(File("").absoluteFile) { it.parentFile }.first { File(it, "phone/src/main").isDirectory }
        val counts = File(root, "phone/src/main").walk().filter { it.extension == "kt" }.sumOf { f -> Regex("""model\.watchedASecond\(\)""").findAll(f.readText()).count() }
        assertEquals(1, counts)
    }

    @Test fun aFilmThatRanForAMinuteIsMendedAgain() {
        val s = SteadyRun()
        assertFalse(s.look(true, 0)); assertFalse(s.look(true, 59_000))
        assertFalse(s.look(false, 59_500)); assertFalse(s.look(true, 60_000))
        assertTrue(s.look(true, 120_000))
    }
}
