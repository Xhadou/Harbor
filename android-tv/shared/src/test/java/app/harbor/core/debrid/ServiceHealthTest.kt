package app.harbor.core.debrid

import app.harbor.core.debrid.ServiceHealth.Status
import app.harbor.core.streams.DebridSlug
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class ServiceHealthTest {
    private fun parsed(name: String, words: String = "") = ServiceHealth.parse(buildJsonObject { put("name", name); put("description", words) }, "x")

    @Test fun readsTheStateAndTheDays() {
        val rd = parsed("🟢 Real-Debrid", "Days left: 120\nUsed 12%")
        assertEquals(ServiceHealth.Service("x", "x", null, Status.active, 120, 12, "🟢 Real-Debrid"), rd)
        val tb = parsed("TorBox", "5 days remaining")
        assertEquals(Status.expiring to 5, tb.status to tb.daysLeft)
        assertEquals(Status.expired, parsed("AllDebrid", "NOT PREMIUM, 40 days left").status)
        assertNull(parsed("Premiumize", "4234 days left").daysLeft)
        assertEquals(Status.unknown, parsed("Something").status)
        assertEquals(Status.active, parsed("Premium until spring").status)
    }

    @Test fun asksTheAddonForEachService() {
        val talk = talk(
            "GET /x/catalog/other/debridstatus_catalog.json" to """{"metas":[{"id":"ds:torbox","name":"TorBox"},{"id":"ds:easynews"},{"id":"ds:torbox"}]}""",
            "GET /x/stream/other/ds%3Atorbox.json" to """{"streams":[{"name":"✅ TorBox","title":"30 days left"}]}""",
            "GET /x/stream/other/ds%3Aeasynews.json" to """{"streams":[{"name":"⛔ Easynews"}]}""",
        )
        val h = talk.asks { ServiceHealth.read(StatusAddon("AIOStatus", "https://aiostatus.test/x"), it) }!!
        assertEquals(listOf("easynews", "TorBox"), h.services.map { it.name })
        assertEquals(30, h[DebridSlug.tb]?.daysLeft)
        assertEquals(1, h.troubled)
        assertNull(runBlocking { ServiceHealth.read(null, unreachable()) })
    }

    @Test fun fallsBackToTheSourcesOfATitle() {
        val talk = talk("GET /stream/movie/tt0111161.json" to """{"streams":[{"name":"Real-Debrid","title":"3 days left"},{"name":"hello"}]}""")
        val h = talk.asks { ServiceHealth.read(StatusAddon("AIOStatus", "https://aiostatus.test"), it) }
        assertEquals(listOf(ServiceHealth.Service("ds:rd", "Real-Debrid", DebridSlug.rd, Status.expiring, 3, null, "Real-Debrid")), h?.services)
    }
}
