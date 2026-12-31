package app.harbor.tv

import java.util.concurrent.atomic.AtomicInteger
import kotlin.random.Random
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import okhttp3.mockwebserver.Dispatcher
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.RecordedRequest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test

/** A change starts from the document as this device last knew it: nothing another device wrote may be lost by that. */
class VaultConflictTest {
    /** The service as service/src/sync.ts has it: a new document starts from a mark no document ever reached. */
    private class Service : SyncDocs {
        private val docs = HashMap<String, Pair<Long, JsonElement>>()
        private var mark = 1_000L
        val asked = AtomicInteger()
        val sent = AtomicInteger()
        /** Runs once, before the next write is looked at. */
        @Volatile var first: (() -> Unit)? = null
        @Volatile var losesAnswers = 0

        @Synchronized fun doc(key: String) = docs[key]?.let { (rev, v) -> doc(key, rev, v) }
        private fun doc(key: String, rev: Long, v: JsonElement) = buildJsonObject { put("key", key); put("rev", rev); put("value", v) }
        @Synchronized fun all() = JsonArray(docs.map { (k, d) -> doc(k, d.first, d.second) })
        @Synchronized fun write(key: String, baseRev: Long, value: JsonElement?): JsonObject? {
            val there = docs[key]
            mark++
            if ((there?.first ?: 0L) != baseRev) return there?.let { doc(key, it.first, it.second) } ?: doc(key, 0, JsonNull)
            if (value == null) docs.remove(key) else docs[key] = (if (baseRev == 0L) mark else baseRev + 1) to value
            return null
        }

        override suspend fun state(): JsonArray { asked.incrementAndGet(); return all() }
        override suspend fun push(key: String, baseRev: Long, value: JsonElement?): JsonObject? {
            sent.incrementAndGet()
            first?.let { first = null; it() }
            val answer = write(key, baseRev, value)
            if (losesAnswers > 0) { losesAnswers--; throw networkFailure() }
            return answer
        }
        fun counts() = (asked.getAndSet(0) to sent.getAndSet(0))
    }

    private val service = Service()
    private fun device() = openVault(service)
    private fun Vault.pull() = runBlocking { ingest(service.all()) }
    private fun Vault.tick(name: String, on: Boolean = true) = runBlocking { writeServices("p", buildJsonObject { put(name, on) }) }
    private fun Vault.note(name: String) = runBlocking { editSealed("p", "sealed.library") { it[name] = JsonPrimitive(true) } }
    private fun ticked() = service.doc("p:services")?.get("value").let { (it as? JsonObject)?.keys.orEmpty() }
    private fun noted() = device().also { it.pull() }.open("p", "sealed.library").let { (it as? JsonObject)?.keys.orEmpty() }

    @Test fun aKnownDocumentIsSentAtOnce() {
        device().apply { tick("a"); note("a") }
        val tv = device().also { it.pull() }
        service.counts()
        for (n in listOf("b", "c", "d")) { assertTrue(tv.tick(n)); assertTrue(tv.note(n)) }
        assertEquals("no question, one write each", 0 to 6, service.counts())
        assertEquals(setOf("a", "b", "c", "d"), ticked())
        assertEquals(setOf("a", "b", "c", "d"), noted())
    }

    @Test fun oneThatIsntKnownIsAskedForFirst() {
        device().tick("theirs")
        service.counts()
        val tv = device()
        tv.tick("mine")
        assertEquals(1 to 1, service.counts())
        assertEquals(setOf("theirs", "mine"), ticked())
    }

    @Test fun whatAnotherDeviceWroteMeanwhileStays() {
        val tv = device(); val phone = device()
        tv.tick("a"); tv.note("a"); tv.pull(); phone.pull()
        phone.tick("phone"); phone.note("phone")
        tv.tick("tv"); tv.note("tv")
        phone.tick("again"); phone.note("again")
        assertEquals(setOf("a", "phone", "tv", "again"), ticked())
        assertEquals(setOf("a", "phone", "tv", "again"), noted())
    }

    @Test fun anotherDeviceAMomentQuickerIsMergedWith() {
        val tv = device(); val phone = device()
        tv.tick("a"); tv.pull(); phone.pull()
        service.first = { phone.tick("phone") }
        assertTrue(tv.tick("tv"))
        assertEquals(setOf("a", "phone", "tv"), ticked())
    }

    @Test fun aLostAnswerLosesNothing() {
        val tv = device()
        tv.tick("a"); tv.pull()
        service.losesAnswers = 1
        assertTrue(runCatching { tv.tick("b") }.isFailure)
        device().tick("phone")
        assertTrue(tv.tick("c"))
        assertEquals("the one whose answer was lost had arrived", setOf("a", "b", "phone", "c"), ticked())
    }

    @Test fun oneThatWasClearedAndMadeAnewIsNotTakenForTheOld() {
        val tv = device()
        tv.tick("old"); tv.pull()
        val rev = service.doc("p:services")!!["rev"]!!.jsonPrimitive.content.toLong()
        assertNull(service.write("p:services", rev, null))
        assertTrue(tv.tick("tv"))
        assertEquals("cleared elsewhere, so what it held is gone", setOf("tv"), ticked())
        tv.pull()
        val again = service.doc("p:services")!!["rev"]!!.jsonPrimitive.content.toLong()
        service.write("p:services", again, null)
        device().tick("new")
        assertTrue(tv.tick("late"))
        assertEquals(setOf("new", "late"), ticked())
    }

    @Test fun nothingToSendIsNeverDecidedByACopyThatIsBehind() {
        val tv = device(); val phone = device()
        tv.apply { runBlocking { writeSealedSetting("p", "tmdbKey", "one") }; pull() }
        phone.pull()
        runBlocking { phone.writeSealedSetting("p", "tmdbKey", "two") }
        // By its own copy the TV has "one" already.
        assertTrue(runBlocking { tv.writeSealedSetting("p", "tmdbKey", "one") })
        assertEquals("one", device().also { it.pull() }.sealedSetting("p", "tmdbKey"))
        service.counts()
        runBlocking { tv.writeSealedSetting("p", "tmdbKey", "one") }
        assertEquals("looked, and nothing to send", 1 to 0, service.counts())
    }

    @Test fun aDocumentUnderAnotherKeyIsLeftAlone() {
        val tv = device()
        tv.note("a"); tv.pull()
        val foreign = JsonObject(VaultCrypto.sealVault(ByteArray(32) { 9 }, "acct|p|sealed.library", "{}").mapValues { (_, v) -> if (v is Int) JsonPrimitive(v) else JsonPrimitive(v.toString()) })
        service.write("p:sealed.library", service.doc("p:sealed.library")!!["rev"]!!.jsonPrimitive.content.toLong(), foreign)
        assertFalse(tv.note("b"))
        assertEquals(foreign, service.doc("p:sealed.library")!!["value"])
        // And one that could not be opened when it was pulled is looked at again.
        val late = device().also { it.pull() }
        service.write("p:sealed.library", service.doc("p:sealed.library")!!["rev"]!!.jsonPrimitive.content.toLong(), null)
        assertTrue(late.note("c"))
        assertEquals(setOf("c"), noted())
    }

    @Test fun afterASignOutNothingIsKnown() {
        val prefs = FakePrefs()
        val tv = openVault(service, prefs)
        tv.tick("a"); tv.pull(); tv.forget()
        openVault(service, prefs)
        service.counts()
        tv.tick("b")
        assertEquals(1 to 1, service.counts())
        assertEquals(setOf("a", "b"), ticked())
    }

    /** Someone else signs in while a change is on its way: it is not kept for them. */
    @Test fun aChangeIsNotKeptForAnotherAccount() {
        val prefs = FakePrefs()
        val tv = openVault(service, prefs)
        tv.tick("a"); tv.pull()
        val before = prefs.map["vaultDocs"]
        service.first = { prefs.map["harborUserId"] = "next" }
        assertTrue(tv.tick("b"))
        assertEquals(before, prefs.map["vaultDocs"])
        // Back again, the TV still goes by what it knew, and nothing is lost by that.
        prefs.map["harborUserId"] = "acct"
        assertTrue(tv.tick("c"))
        assertEquals(setOf("a", "b", "c"), ticked())
    }

    /** Someone else signs in after a first try was refused: the second would be made with their session. */
    @Test fun aChangeIsNotSentToAnotherAccount() {
        val prefs = FakePrefs()
        val tv = openVault(service, prefs); val phone = device()
        tv.tick("a"); tv.pull(); phone.pull()
        service.first = { phone.tick("phone"); prefs.map["harborUserId"] = "next" }
        service.counts()
        assertFalse(tv.tick("b"))
        assertEquals("theirs and the refused one", 2, service.counts().second)
        assertEquals(setOf("a", "phone"), ticked())
    }

    @Test fun tooLargeIsNeverDecidedByACopyThatIsBehind() {
        val tv = device(); val phone = device()
        val big = "x".repeat(SyncLimits.limit("p:services") - 60)
        fun fill(v: Vault, size: Int) = runBlocking { v.writeServices("p", buildJsonObject { put("much", big.take(size)) }) }
        fill(tv, big.length); tv.pull(); phone.pull()
        fill(phone, 1)
        assertTrue("there is room by now", tv.tick("a".repeat(80)))
        assertEquals(emptyMap<String, Int>(), tv.leftBehind)
        fill(phone, big.length - 80)
        val late = device().also { it.pull() }
        service.counts()
        assertEquals("too_large", (runCatching { late.tick("b".repeat(80)) }.exceptionOrNull() as HarborException).code)
        assertEquals("looked again, and sent nothing", 1 to 0, service.counts())
        assertEquals(mapOf("p:services" to 1), late.leftBehind)
    }

    @Test fun manyAtOnceOnOneDeviceAllArrive() = runBlocking {
        val tv = device()
        tv.tick("a"); tv.pull()
        val done = (0 until 4).map { i -> async(Dispatchers.Default) { "n$i" to runCatching { tv.writeServices("p", buildJsonObject { put("n$i", true) }) }.isSuccess } }.awaitAll()
        for ((name, ok) in done) if (ok) assertTrue(name, name in ticked())
        assertTrue(done.count { it.second } >= 3)
    }

    /** Pulls come in on other threads than the changes: no value is ever taken for one of another revision. */
    @Test fun pullsBesideChangesLoseNothing() = runBlocking {
        val devices = List(3) { device() }
        devices[0].tick("a"); devices.forEach { it.pull() }
        val must = java.util.concurrent.ConcurrentHashMap.newKeySet<String>()
        val pullers = devices.map { v -> async(Dispatchers.Default) { repeat(400) { v.ingest(service.all()) } } }
        devices.flatMapIndexed { d, v ->
            List(2) { t -> async(Dispatchers.Default) { repeat(60) { i -> "d${d}t${t}i$i".let { if (runCatching { v.writeServices("p", buildJsonObject { put(it, true) }) }.getOrDefault(false)) must += it } } } }
        }.awaitAll()
        pullers.awaitAll()
        assertTrue("${must.size} of 360", must.size > 100)
        assertEquals(emptySet<String>(), must - ticked())
    }

    /** Whatever the order of changes, pulls, clears and lost answers: what was reported as sent is there. */
    @Test fun nothingReportedAsSentIsEverLost() {
        for (seed in 1..150) {
            val r = Random(seed)
            val service = Service()
            val devices = List(3) { openVault(service) }
            val stale = arrayOfNulls<JsonArray>(3)
            val must = mutableSetOf<String>()
            repeat(40) { step ->
                val i = r.nextInt(3)
                val v = devices[i]
                fun change(name: String, by: Vault) {
                    if (runCatching { runBlocking { by.writeServices("p", buildJsonObject { put(name, true) }) } }.getOrDefault(false)) must += name
                }
                when (r.nextInt(12)) {
                    0, 1 -> v.ingest(service.all())
                    2 -> stale[i] = service.all()
                    // An answer that took its time arrives after later ones.
                    3 -> stale[i]?.let(v::ingest)
                    4 -> { service.losesAnswers = 1; change("s$step", v); service.losesAnswers = 0 }
                    5 -> { service.first = { change("q$step", devices[(i + 1) % 3]) }; change("s$step", v); service.first = null }
                    6 -> if (r.nextInt(4) == 0) service.doc("p:services")?.let { service.write("p:services", it["rev"]!!.jsonPrimitive.content.toLong(), null); must.clear() }
                    else -> change("s$step", v)
                }
                val there = (service.doc("p:services")?.get("value") as? JsonObject)?.keys.orEmpty()
                assertEquals("seed $seed, step $step", emptySet<String>(), must - there)
            }
        }
    }
}

/** Asking whether anything changed (service/src/sync.ts `state`), against a server that answers as the service does. */
class UnchangedStateTest {
    private val server = MockWebServer()
    private val paths = java.util.concurrent.CopyOnWriteArrayList<String>()
    @Volatile private var changes: Long? = 100
    @Volatile private var value = "a"
    /** "Unchanged" comes with another count than was asked about. */
    @Volatile private var misnames = false
    @Volatile private var hold: CompletableDeferred<Unit>? = null
    private val prefs = FakePrefs()

    private fun account(): HarborAccount {
        server.dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest): MockResponse {
                paths += request.path!!
                val since = request.requestUrl!!.queryParameter("since")?.toLongOrNull()
                val n = changes
                val body = if (n != null && since == n) """{"serverTime":"x","changes":${if (misnames) n!! + 1 else n},"unchanged":true}"""
                else """{"rev":1,${if (n != null) "\"changes\":$n," else ""}"docs":[{"key":"p:services","rev":1,"value":{"$value":true}}]}"""
                hold?.let { h -> runBlocking { h.await() } }
                return MockResponse().setBody(body)
            }
        }
        server.start()
        return HarborAccount(prefs, server.url("/").toString().trimEnd('/')).also { it.adopt("t", "r", "one", "One") }
    }

    private fun held(docs: JsonArray) = docs.single().jsonObject["value"]!!.jsonObject.keys.single()

    @Test fun whatDidntChangeIsntSentAgain() = runBlocking {
        val harbor = account()
        val first = harbor.state()
        assertSame(first, harbor.state())
        assertEquals(listOf("/sync/v1/state", "/sync/v1/state?since=100"), paths.toList())
        changes = 101; value = "b"
        assertEquals("b", held(harbor.state()))
        assertEquals("b", held(harbor.state()))
        assertEquals("/sync/v1/state?since=101", paths.last())
        // The database put back to an earlier day counts lower, which is a change like any other.
        changes = 90; value = "old"
        assertEquals("old", held(harbor.state()))
        server.shutdown()
    }

    @Test fun aServiceThatDoesntCountIsAskedForEverything() = runBlocking {
        changes = null
        val harbor = account()
        repeat(3) { assertEquals("a", held(harbor.state())) }
        assertEquals(List(3) { "/sync/v1/state" }, paths.toList())
        // Nor after one that did.
        changes = 5; harbor.state(); changes = null; harbor.state(); harbor.state()
        assertEquals("/sync/v1/state", paths.last())
        server.shutdown()
    }

    @Test fun anotherAccountStartsAnew() = runBlocking {
        val harbor = account()
        harbor.state()
        harbor.adopt("t2", "r2", "two", "Two")
        value = "theirs"
        assertEquals("theirs", held(harbor.state()))
        assertEquals("/sync/v1/state", paths.last())
        harbor.signOut()
        harbor.adopt("t", "r", "two", "Two")
        harbor.state()
        assertEquals("/sync/v1/state", paths.last())
        server.shutdown()
    }

    /** "Unchanged" is said of one account and comes in when another is on, or names another count: everything is asked for. */
    @Test fun unchangedCountsOnlyForWhatWasAsked() = runBlocking {
        val harbor = account()
        harbor.state()
        val gate = CompletableDeferred<Unit>()
        hold = gate
        val late = async(Dispatchers.Default) { harbor.state() }
        while (paths.size < 2) kotlinx.coroutines.delay(5)
        harbor.adopt("t2", "r2", "two", "Two")
        hold = null
        value = "theirs"
        gate.complete(Unit)
        assertEquals("theirs", held(late.await()))
        assertEquals("/sync/v1/state", paths.last())
        harbor.state()
        misnames = true
        assertEquals("theirs", held(harbor.state()))
        assertEquals(listOf("/sync/v1/state?since=100", "/sync/v1/state"), paths.takeLast(2))
        server.shutdown()
    }

    /** The answer for one account comes in when another is on: it is not kept for that one. */
    @Test fun anAnswerThatComesLateIsKeptForNobody() = runBlocking {
        val harbor = account()
        val gate = CompletableDeferred<Unit>()
        hold = gate
        val late = async(Dispatchers.Default) { harbor.state() }
        while (paths.isEmpty()) kotlinx.coroutines.delay(5)
        harbor.adopt("t2", "r2", "two", "Two")
        hold = null
        gate.complete(Unit)
        late.await()
        value = "theirs"
        assertEquals("theirs", held(harbor.state()))
        assertEquals("/sync/v1/state", paths.last())
        server.shutdown()
    }
}
