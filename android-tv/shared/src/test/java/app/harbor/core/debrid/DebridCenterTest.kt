package app.harbor.core.debrid

import app.harbor.core.streams.DebridSlug
import app.harbor.core.streams.DebridSlug.rd
import app.harbor.core.streams.DebridSlug.tb
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test

class DebridCenterTest {
    private var profile: String? = "one"
    private val keys = mutableMapOf<String, String>()
    private val made = mutableListOf<Map<DebridSlug, String>>()
    private var answer: suspend () -> DebridLink = { DebridLink("x") }
    private val app = CoroutineScope(SupervisorJob() + Dispatchers.Default)
    private val center = DebridCenter(app, { profile }, { keys["$profile $it"] }) { k -> made += k; DebridDesk(k.keys.map { Fake(it, answer) }) }

    @Test fun theDeskFollowsTheKeysOfTheProfile() = runBlocking {
        assertTrue(center.current().isEmpty)
        keys["one rdKey"] = "a"
        val first = center.current()
        assertEquals(listOf(rd), first.slugs)
        assertSame(first, center.current())
        center.note(listOf(DebridDesk.Trouble(rd, "timeout")), first)
        assertEquals(1, center.troubles.value.size)
        profile = "two"
        keys["two tbKey"] = "b"
        assertEquals(listOf(tb), center.current().slugs)
        assertTrue(center.troubles.value.isEmpty())
        center.note(listOf(DebridDesk.Trouble(rd, "timeout")), first)
        assertTrue("said by a desk that is gone", center.troubles.value.isEmpty())
        profile = null
        assertTrue(center.current().isEmpty)
        assertEquals(listOf(mapOf(rd to "a"), mapOf(tb to "b")), made)
    }

    @Test fun aTorrentIsQueuedOnce() = runBlocking {
        keys["one tbKey"] = "b"
        center.current()
        val s = held()
        assertTrue(center.canQueue(s) && !center.isQueued(s) && !center.canQueue(held(tb)) && !center.canQueue(s.copy(stream = s.stream.copy(url = "https://x.test"))))
        assertEquals(DebridCenter.Queued("Queued on TorBox", refused = false), center.queue(s))
        assertTrue(center.isQueued(s) && center.sending.value == null)
        assertNull(center.queue(s))
        answer = { throw DebridFailure("rate-limited") }
        profile = "two"
        keys["two tbKey"] = "c"
        center.current()
        assertEquals(DebridCenter.Queued("The debrid service is rate-limiting us. Try again in a moment.", refused = true), center.queue(s))
        assertFalse(center.isQueued(s))
    }

    @Test fun queueingLooksAtTheKeysFirst() = runBlocking {
        keys["one tbKey"] = "b"
        assertEquals("Queued on TorBox", center.queue(held())?.words)
        profile = "two"
        assertNull("the profile has no service", center.queue(held(hash = "cd".repeat(20))))
        assertTrue(center.queued.value.isEmpty())
    }

    @Test fun whatWasQueuedForOneProfileIsNotMarkedForTheNext() = runBlocking {
        keys["one tbKey"] = "b"
        keys["two tbKey"] = "c"
        val begun = CompletableDeferred<Unit>()
        val gate = CompletableDeferred<DebridLink>()
        answer = { begun.complete(Unit); gate.await() }
        val page = async { center.queue(held()) }
        begun.await()
        assertEquals(hash, center.sending.value)
        profile = "two"
        center.current()
        gate.complete(DebridLink("x"))
        assertEquals(false, page.await()?.refused)
        assertTrue(center.queued.value.isEmpty() && center.sending.value == null)
    }

    @Test fun queueingGoesOnWhenThePageIsClosed() = runBlocking {
        keys["one tbKey"] = "b"
        val begun = CompletableDeferred<Unit>()
        val gate = CompletableDeferred<DebridLink>()
        answer = { begun.complete(Unit); gate.await() }
        val page = launch { center.queue(held()) }
        begun.await()
        page.cancelAndJoin()
        gate.complete(DebridLink("x"))
        assertEquals(setOf(hash), withTimeout(5_000) { center.queued.first { it.isNotEmpty() } })
        assertNull(withTimeout(5_000) { center.sending.first { it == null } })
    }

    @Test fun withoutAServiceNothingPlays() = runBlocking {
        val none = runCatching { center.open(held(), null) }.exceptionOrNull()
        assertEquals("Add a debrid provider in Settings first.", (none as DebridCenter.NoService).words)
        assertNull(center.downloadLink(held(), false, null))
        keys["one rdKey"] = "a"
        assertEquals("x", center.open(held(), null).link.url)
        assertEquals("x", center.downloadLink(held(), false, null)?.url)
    }

    @Test fun aServicesOwnTroubleIsWaitedForThenSaid() {
        val trouble = ServiceTrouble(center)
        val down = DebridDesk.Refused(listOf(DebridDesk.Tried(rd, "timeout")))
        assertEquals(ServiceTrouble.Step.TryAnother, trouble.refused(down, auto = true))
        fun round() = List(5) { trouble.refused(down, auto = false) }
        val waits = listOf(1500L, 3000L, 4500L, 6000L).map { ServiceTrouble.Step.AskAgain(it) }
        val words = "Your debrid took too long to respond. Hit Play again, or try another stream."
        assertEquals(waits + ServiceTrouble.Step.Say(words, down = false), round())
        assertEquals(waits + ServiceTrouble.Step.Say(words, down = true), round())
        val wrong = DebridDesk.Refused(listOf(DebridDesk.Tried(rd, "unauthorized")))
        assertEquals(ServiceTrouble.Step.Say("Your debrid key was rejected. Check it in Settings.", down = false), trouble.refused(wrong, auto = false))
        assertEquals(0, center.failures)
    }
}
