package app.harbor.tv

import kotlinx.coroutines.test.runTest
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import org.junit.Assert.assertEquals
import org.junit.Test

class StateFetchTest {
    private fun doc(key: String) = buildJsonObject { put("key", key); put("rev", 1) }
    private fun keys(a: JsonArray) = a.map { (it as JsonObject)["key"]!!.let { k -> (k as JsonPrimitive).content } }.sorted()
    private val isOwn = { key: String -> key.substringAfterLast(':') == "vault" }
    private val all = JsonArray(listOf(doc("account:profiles"), doc("p:vault")))

    @Test fun oneServerIsAskedOnce() = runTest {
        val asked = mutableListOf<String>()
        val docs = fetchState("https://h.example", "https://h.example/", isOwn) { asked += it; all }
        assertEquals(listOf("https://h.example"), asked)
        assertEquals(listOf("account:profiles", "p:vault"), keys(docs))
    }

    @Test fun twoServersEachKeepTheirOwnSections() = runTest {
        val asked = mutableListOf<String>()
        val docs = fetchState("https://a.example", "https://b.example", isOwn) {
            asked += it
            // each server also holds a stale copy of the other's sections
            JsonArray(listOf(doc("account:profiles"), doc("p:vault")))
        }
        assertEquals(listOf("https://a.example", "https://b.example"), asked.sorted())
        assertEquals(listOf("account:profiles", "p:vault"), keys(docs))
    }
}
