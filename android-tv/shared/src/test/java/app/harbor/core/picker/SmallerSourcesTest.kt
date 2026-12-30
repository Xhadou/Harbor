package app.harbor.core.picker

import app.harbor.core.streams.AddonStream
import app.harbor.core.streams.ScoredStream
import app.harbor.core.streams.StreamParser
import app.harbor.core.streams.StreamScoring
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** At the month's limit for mobile data a smaller source is picked: 720p at most, or the smallest there is. */
class SmallerSourcesTest {
    private fun source(name: String, gigabytes: Double) = StreamParser.parse(
        AddonStream("a", "Addon", title = "Film 2020 $name", url = "https://h.example/$name.mkv", behaviorHints = AddonStream.BehaviorHints(filename = "Film.2020.$name.mkv", videoSize = gigabytes * 1e9)),
    ).let { ScoredStream(it, 0.0, emptyList(), StreamScoring.tier(it)) }

    private val big = source("2160p.WEB", 20.0)
    private val large = source("1080p.WEB", 8.0)
    private val lean = source("1080p.x265", 2.0)
    private val small = source("720p.WEB", 1.5)
    private val choice = AutoChoice("Film", smaller = true, addons = listOf("a"))

    private fun order(c: AutoChoice, vararg all: ScoredStream) = c.candidates(all.toList()).map { it.stream.url }

    @Test fun aSmallOneComesFirstAndThenTheSmallest() {
        assertEquals(listOf(small, lean, large, big).map { it.stream.url }, order(choice, big, large, small, lean))
        assertEquals(listOf(lean, large, big).map { it.stream.url }, order(choice, big, large, lean))
    }

    @Test fun withoutTheLimitNothingChanges() {
        assertEquals(big.stream.url, order(choice.copy(smaller = false), big, large, small, lean).first())
    }

    @Test fun aSmallOneIsWaitedForButNotWithoutEnd() {
        val settle = AutoSettle()
        fun ready(c: AutoChoice, s: ScoredStream, at: Double) = settle.ready(AutoSettle.Now(at, at - 0.5, listOf("a", "b", "c", "d"), listOf("a")), c, listOf(s))
        assertTrue(ready(choice.copy(smaller = false), big, 5.0).go)
        val waits = ready(choice, big, 5.0)
        assertFalse(waits.go)
        assertTrue(waits.again!! > 0)
        assertTrue(ready(choice, small, 5.0).go)
        assertTrue(ready(choice, big, 60.0).go)
    }
}
