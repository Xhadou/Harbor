package app.harbor.tv

import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.put
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class SyncTrimTest {
    private fun store(vararg times: Long, gone: Map<String, Long> = emptyMap()) = buildJsonObject {
        put("items", buildJsonObject { times.forEach { t -> put("k$t", buildJsonObject { put("t", t); put("v", "x".repeat(100)) }) } })
        put("gone", buildJsonObject { gone.forEach { (k, t) -> put(k, t) } })
    }
    private fun items(p: JsonObject, name: String) = p[name]!!.jsonObject["items"]!!.jsonObject.keys
    private val size = { p: JsonObject -> p.toString().toByteArray().size }

    @Test fun limitsAreTheMacs() {
        assertEquals(96 * 1024, SyncLimits.limit("p:sealed.watching"))
        assertEquals(96 * 1024, SyncLimits.limit("account:vaultlink"))
        assertEquals(32 * 1024, SyncLimits.limit("p:settings"))
        assertEquals(16 * 1024, SyncLimits.limit("p:playerlayout"))
        assertEquals((96 * 1024 * 0.95).toInt(), SyncLimits.budget("p:sealed.watched"))
    }

    @Test fun aDocumentThatFitsIsUntouched() {
        val p = buildJsonObject { put("cw", store(1, 2, 3)) }
        val fit = trimToBudget(p, 1_000_000, size)!!
        assertEquals(0, fit.dropped)
        assertEquals(p, fit.payload)
    }

    @Test fun theOldestEntriesGoFirstAcrossStores() {
        val p = buildJsonObject { put("cw", store(10, 50, 90)); put("resume", store(20, 60, 100)) }
        val whole = size(p)
        // room for about two thirds
        val fit = trimToBudget(p, whole * 2 / 3, size)!!
        assertTrue(size(fit.payload) <= whole * 2 / 3)
        assertTrue(fit.dropped >= 2)
        val kept = items(fit.payload, "cw") + items(fit.payload, "resume")
        assertTrue("k100" in kept && "k90" in kept)
        assertFalse("k10" in kept)
        assertFalse("k20" in kept)
        assertEquals(6 - fit.dropped, kept.size)
    }

    @Test fun removalRecordsAreKeptWhileEntriesCanStillBeDropped() {
        val p = buildJsonObject { put("cw", store(10, 20, 30, gone = mapOf("old" to 5L))) }
        val fit = trimToBudget(p, size(p) - 50, size)!!
        assertTrue(fit.payload["cw"]!!.jsonObject["gone"]!!.jsonObject.containsKey("old"))
    }

    @Test fun removalRecordsGoOnlyWhenEntriesAreAllGone() {
        val gone = (1..40).associate { "g$it" to it.toLong() }
        val p = buildJsonObject { put("cw", store(10, 20, gone = gone)) }
        val entriesGone = JsonObject(mapOf("cw" to store(gone = gone)))
        val budget = size(entriesGone) - 60
        val fit = trimToBudget(p, budget, size)!!
        assertTrue(items(fit.payload, "cw").isEmpty())
        val left = fit.payload["cw"]!!.jsonObject["gone"]!!.jsonObject
        assertTrue(left.size < 40)
        // the newest removals survive
        assertTrue("g40" in left.keys)
        assertFalse("g1" in left.keys)
        assertTrue(size(fit.payload) <= budget)
    }

    @Test fun somethingThatCannotBeTrimmedIsRefused() {
        val p = buildJsonObject { put("stremio", buildJsonObject { put("authKey", "y".repeat(5000)) }) }
        assertNull(trimToBudget(p, 1000, size))
    }

    @Test fun fieldsThatAreNotStoresAreLeftAlone() {
        val p = buildJsonObject { put("cw", store(1, 2, 3, 4, 5, 6)); put("note", JsonPrimitive("keep me")) }
        val fit = trimToBudget(p, size(p) - 200, size)
        assertNotNull(fit)
        assertEquals(JsonPrimitive("keep me"), fit!!.payload["note"])
    }

    @Test fun aRealSizeThatIsNotProportionalStillConverges() {
        val p = buildJsonObject { put("cw", store(*(1L..200L).toList().toLongArray())) }
        // a measure that counts only half of the bytes of the first hundred entries
        val lumpy = { x: JsonObject -> size(x) + if ("k1\"" in x.toString()) 5000 else 0 }
        val fit = trimToBudget(p, 4000, lumpy)!!
        assertTrue(lumpy(fit.payload) <= 4000)
        assertTrue("k200" in items(fit.payload, "cw"))
    }
}
