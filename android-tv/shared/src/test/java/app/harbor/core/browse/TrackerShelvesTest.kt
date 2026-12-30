package app.harbor.core.browse

import app.harbor.core.Fixtures
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Test

/** The answers in tracker-shelves.json are the released app's. */
class TrackerShelvesTest {
    private val golden = Fixtures.json("tracker-shelves").jsonObject

    @Test fun whatAirsNextOfWhatIsWatched() {
        val items = golden["items"]!!.jsonObject.mapValues { (_, e) ->
            val v = e.jsonObject
            SimklItem(v.str("kind") ?: v.str("type")!!, v.str("title")!!, v.str("status")!!, imdb = v.str("imdb"), tmdb = v.int("tmdb"), mal = v.int("mal"), kitsu = v.int("kitsu"))
        }
        val got = SimklRows.upNext(items, golden["pages"]!!.jsonArray, golden["now"]!!.jsonPrimitive.content.toLong(), golden["today"]!!.jsonPrimitive.content.toLong())
        assertEquals(golden["upNext"]!!.jsonArray.map { it.jsonPrimitive.content }, got.map { it.name })
    }

    @Test fun todaysTrendTakesTheKindsInTurn() {
        val t = golden["trending"]!!.jsonObject
        assertEquals(t["order"]!!.jsonArray.map { it.jsonArray[1].jsonPrimitive.content }, SimklToday.trending(t["page"]).map { it.name })
    }

    @Test fun theListOnItsWayToTrakt() {
        val g = golden["export"]!!.jsonObject
        val plan = WatchlistMove(g["list"]!!.jsonArray.map { it.jsonObject.str("id")!! to it.jsonObject.str("type")!! })
        val want = g["plan"]!!.jsonObject
        fun wrapped(l: List<JsonObject>) = l.map { JsonObject(mapOf("ids" to it)) }
        assertEquals(want["movies"]!!.jsonArray.toList(), wrapped(plan.films))
        assertEquals(want["shows"]!!.jsonArray.toList(), wrapped(plan.shows))
    }
}
