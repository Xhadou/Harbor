package app.harbor.core.browse

import app.harbor.core.Fixtures
import app.harbor.tv.Meta
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Test
import java.time.Instant
import java.time.ZoneOffset

/** Held against what the current app learns and draws. */
class TasteBookTest {
    private val golden = Fixtures.json("taste").jsonObject
    private val now = golden["now"]!!.jsonPrimitive.content.toLong()

    private fun book(life: JsonObject) = TasteBook(JsonObject(mapOf("events" to life["events"]!!)).toString())

    private fun close(mine: Map<*, Double>, theirs: JsonElement?) {
        val b = theirs?.jsonObject.orEmpty().mapValues { it.value.jsonPrimitive.content.toDouble() }
        val a = mine.mapKeys { it.key.toString() }
        assertEquals(b.keys, a.keys)
        for ((k, v) in a) assertEquals(b.getValue(k), v, 1e-9)
    }

    @Test fun whatIsLikedIsTheCurrentApps() {
        val cards = golden["cards"]!!.jsonArray.map { it.jsonObject }
        for (life in golden["lives"]!!.jsonArray.map { it.jsonObject }) {
            val t = book(life).taste(now)
            val a = life["affinity"]!!.jsonObject
            close(t.genres, a["genres"]); close(t.decades, a["decades"]); close(t.languages, a["languages"])
            close(t.cast, a["cast"]); close(t.directors, a["directors"]); close(t.creators, a["creators"]); close(t.keywords, a["keywords"])
            cards.zip(life["scores"]!!.jsonArray).forEach { (c, s) ->
                val m = Meta(id = "x", type = "movie", releaseInfo = c["releaseInfo"]?.jsonPrimitive?.content, genres = c["genres"]!!.jsonArray.map { it.jsonPrimitive.content })
                assertEquals(s.jsonPrimitive.content.toDouble(), t.score(m), 1e-9)
            }
        }
    }

    @Test fun theRowsDrawnFromItAreTheCurrentApps() {
        val options = BrowseOptions.from(Json.parseToJsonElement("""{"region":"US","streaming":{${StreamingService.all.joinToString { "\"${it.key}\":${it.key in setOf("netflix", "hulu")}" }}}}""").jsonObject)
        for (life in golden["lives"]!!.jsonArray.map { it.jsonObject }) {
            val taste = book(life).taste(now)
            for ((day, rows) in life["rows"]!!.jsonObject) {
                val at = Instant.parse("${day}T12:00:00Z").toEpochMilli()
                val mine = DailyRows.today(BrowseClock({ at }, ZoneOffset.UTC), options, taste, MemoryStore(), "p")
                assertEquals(rows.jsonArray.map { it.jsonArray[0].jsonPrimitive.content }, mine.map { it.key })
                assertEquals(rows.jsonArray.map { it.jsonArray[1].jsonPrimitive.content }, mine.map { it.title })
            }
        }
    }
}
