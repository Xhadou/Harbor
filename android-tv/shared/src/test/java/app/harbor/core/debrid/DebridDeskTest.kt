package app.harbor.core.debrid

import app.harbor.core.streams.AddonStream
import app.harbor.core.streams.DebridHoldings
import app.harbor.core.streams.DebridSlug
import app.harbor.core.streams.DebridSlug.dl
import app.harbor.core.streams.DebridSlug.rd
import app.harbor.core.streams.DebridSlug.tb
import app.harbor.core.streams.EpisodeHint
import java.util.concurrent.atomic.AtomicInteger
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

internal class Fake(override val slug: DebridSlug, private val answer: suspend () -> DebridLink) : DebridService {
    val asked = AtomicInteger()
    override suspend fun account(): DebridAccount = throw DebridFailure("x")
    override suspend fun cached(hashes: List<String>) = hashes.take(1).toSet()
    override suspend fun library(): List<DebridEntry> = if (slug == rd) listOf(DebridEntry(rd, "1", "aa", "A")) else throw DebridFailure("unauthorized")
    override suspend fun link(hash: String, fileIdx: Int?, episode: EpisodeHint?): DebridLink { asked.incrementAndGet(); return answer() }
    override val queues get() = slug == tb
    override suspend fun queue(hash: String) { answer() }
}

class DebridDeskTest {
    @Test fun whoHoldsItIsAskedFirstThenTheOthers() = runBlocking {
        val one = Fake(rd) { DebridLink("rd") }
        val two = Fake(tb) { throw DebridFailure("still-downloading") }
        val desk = DebridDesk(listOf(one, two))
        assertEquals(rd, desk.link(held(), null).by)
        assertEquals(0, two.asked.get())
        assertEquals(rd, desk.link(held(tb), null).by)
        assertEquals(1, two.asked.get())
    }

    @Test fun aFilmFarTooSmallIsTheServicesNotice() = runBlocking {
        assertFalse(DebridDesk.isPlausible(DebridLink("x", filesize = 3e6), null))
        assertFalse(DebridDesk.isPlausible(DebridLink("x", filesize = 1e9), 9e9))
        assertTrue(DebridDesk.isPlausible(DebridLink("x", filesize = 3e6), 4e6))
        assertTrue(DebridDesk.isPlausible(DebridLink("x"), 9e9))
        val desk = DebridDesk(listOf(Fake(rd) { DebridLink("x", filesize = 3e6) }))
        assertEquals("stub-or-error-video", code { desk.link(held(size = 9e9), null) })
    }

    @Test fun outagesAreToldFromSourcesThatAreNotThere() {
        fun refused(vararg codes: Pair<DebridSlug, String>) = DebridDesk.Refused(codes.map { DebridDesk.Tried(it.first, it.second) })
        assertTrue(refused(rd to "timeout").isOutage)
        assertFalse(refused(rd to "timeout", tb to "not-cached").isOutage)
        assertFalse(refused(rd to "unauthorized").isOutage)
        assertTrue(refused().isOutage)
        assertEquals("no service gave a link: [rd timeout, tb other]", refused(rd to "timeout", tb to "their own words").message)
    }

    @Test fun aLinkAskedForAheadIsUsedAndRunsOut() = runBlocking {
        var now = 0L
        val one = Fake(rd) { DebridLink("rd") }
        val desk = DebridDesk(listOf(one)) { now }
        val s = held(rd)
        desk.prepare(listOf(held(), s), null)
        assertEquals(1, one.asked.get())
        desk.link(s, null)
        assertEquals(1, one.asked.get())
        now = 120_000
        desk.link(s, null)
        assertEquals(2, one.asked.get())
    }

    @Test fun aLinkThatDidNotPlayIsNotGivenOutAgain() = runBlocking {
        val one = Fake(rd) { DebridLink("rd") }
        val desk = DebridDesk(listOf(one)) { 0 }
        desk.prepare(listOf(held(rd)), null)
        desk.forget(held(rd), null)
        desk.link(held(rd), null)
        assertEquals(2, one.asked.get())
    }

    @Test fun notMoreThanSixAMinuteAreAskedForAhead() = runBlocking {
        var now = 0L
        val one = Fake(rd) { DebridLink("rd") }
        val desk = DebridDesk(listOf(one)) { now }
        for (i in 0 until 9) desk.prepare(listOf(held(rd, hash = "$i".repeat(40))), null)
        assertEquals(6, one.asked.get())
        now = 60_001
        desk.prepare(listOf(held(rd)), null)
        assertEquals(7, one.asked.get())
    }

    @Test fun playWaitsForTheLinkThatIsUnderWayAlsoWhenThePageIsGone() = runBlocking {
        val gate = CompletableDeferred<DebridLink>()
        val begun = CompletableDeferred<Unit>()
        val one = Fake(rd) { begun.complete(Unit); gate.await() }
        val desk = DebridDesk(listOf(one)) { 0 }
        val page = launch { desk.prepare(listOf(held(rd)), null) }
        begun.await()
        page.cancelAndJoin()
        val play = async { desk.link(held(rd), null) }
        kotlinx.coroutines.yield()
        gate.complete(DebridLink("ahead"))
        assertEquals("ahead", play.await().link.url)
        assertEquals(1, one.asked.get())
    }

    @Test fun beingStoppedIsNoFailureOfAService() = runBlocking {
        // The second also when it was failing at that very moment.
        for (end in listOf(null, DebridFailure("error"))) {
            val begun = CompletableDeferred<Unit>()
            val one = Fake(rd) { begun.complete(Unit); try { awaitCancellation() } catch (e: CancellationException) { throw end ?: e } }
            val two = Fake(tb) { DebridLink("tb") }
            var got: Throwable? = null
            val job = launch { got = runCatching { DebridDesk(listOf(one, two)).link(held(), null) }.exceptionOrNull() }
            begun.await()
            job.cancelAndJoin()
            assertTrue(got is CancellationException)
            assertEquals(0, two.asked.get())
        }
    }

    @Test fun servicesAreThoseWithAKey() {
        val desk = DebridDesk(mapOf(tb to "k", rd to " ", dl to "d"), unreachable())
        assertEquals(listOf(tb, dl), desk.slugs)
        assertEquals(tb, desk.fetcher?.slug)
        assertNull(DebridDesk().fetcher)
    }

    @Test fun whatTheyHoldAndWhoCouldNotSay() = runBlocking {
        val desk = DebridDesk(listOf(Fake(rd) { DebridLink("") }, Fake(tb) { DebridLink("") }))
        val libraries = desk.libraries()
        assertEquals(setOf(rd), libraries.entries.keys)
        assertEquals(listOf(DebridDesk.Trouble(tb, "unauthorized")), libraries.troubles)
        assertEquals(
            listOf(DebridHoldings(rd, setOf("bb"), setOf("aa")), DebridHoldings(tb, setOf("bb"))),
            desk.holdings(listOf("BB", null, "", "bb", "cc").map { AddonStream("a", "A", infoHash = it) }, libraries),
        )
    }
}
