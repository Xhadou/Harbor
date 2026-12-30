package app.harbor.core.usage

import app.harbor.core.Fixtures
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.long
import kotlinx.serialization.json.longOrNull
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.ZoneOffset

/** The same file as the Mac's UsageTests.swift. */
class UsageBookTest {
    private val said = Fixtures.json("usage").jsonObject
    private val today = said.text("today")!!

    private fun JsonObject.text(key: String) = this[key]?.jsonPrimitive?.contentOrNull

    private fun book() = said["adds"]!!.jsonArray.map { it.jsonObject }.fold(UsageBook(said.text("since")!!)) { b, o ->
        b.add(
            UsageBook.Line(
                o.text("day")!!, UsageBook.Network.valueOf(o.text("network")!!), UsageBook.Kind.valueOf(o.text("kind")!!), o.text("title"), o.text("profile"),
                o.text("quality"), o.text("received")!!.toLong(), o.text("sent")!!.toLong(), o.text("seconds")!!.toDouble(),
            ),
            o.text("name")?.let { UsageBook.Title(it) },
        )
    }

    @Test fun sumsAndTitles() {
        for (folded in listOf(false, true)) {
            var b = book()
            if (folded) {
                b = b.fold(today)
                assertEquals(said["foldedDays"]!!.jsonArray.map { it.jsonPrimitive.content }, b.lines.map { it.day })
            }
            for ((p, want) in said["sums"]!!.jsonObject) {
                val s = b.sum(UsageBook.Period.valueOf(p), today)
                val o = want.jsonObject
                assertEquals(listOf("received", "sent", "wifi", "mobile").map { o[it]!!.jsonPrimitive.long }, listOf(s.received, s.sent, s.wifi, s.mobile))
                assertEquals(o["kinds"]!!.jsonObject.mapValues { it.value.jsonPrimitive.long }, s.kinds.mapKeys { it.key.name })
            }
            for ((p, want) in said["titles"]!!.jsonObject) {
                val got = b.titles(UsageBook.Period.valueOf(p), today, said.text("profile")!!)
                assertEquals(want.jsonArray.map { t -> t.jsonArray.map { it.jsonPrimitive.contentOrNull } }, got.map { listOf(it.id, it.quality, "${it.total}", it.perHour?.toString()) })
            }
        }
    }

    @Test fun whatIsKeptComesBack() {
        val b = book().copy(toldNear = "2026-12")
        assertEquals(b, Json.decodeFromString<UsageBook>(Json.encodeToString(b)))
    }

    @Test fun aProfileThatIsGoneLeavesOnlyItsSums() {
        val b = book().forget("p1")
        assertEquals(book().sum(UsageBook.Period.all, today), b.sum(UsageBook.Period.all, today))
        assertTrue(b.titles(UsageBook.Period.all, today, "p1").isEmpty())
        assertEquals(setOf("tt4"), b.titles.keys)
        assertTrue(b.lines.none { it.profile == "p1" })
    }

    @Test fun resetCountsFromToday() {
        assertEquals(UsageBook(today), book().copy(toldNear = "2026-12").reset(today))
    }

    @Test fun aDayIsTheViewersOwn() {
        val at = 1_798_655_400_000 // 2026-12-30, 20:30 in Greenwich
        assertEquals("2026-12-30", UsageBook.day(at, ZoneOffset.UTC))
        assertEquals("2026-12-31", UsageBook.day(at, ZoneOffset.ofHoursMinutes(5, 30)))
    }

    @Test fun limits() {
        for (l in said["limits"]!!.jsonArray.map { it.jsonArray }) {
            assertEquals(l[2].jsonPrimitive.content, MobileLimit(l[0].jsonPrimitive.intOrNull).state(l[1].jsonPrimitive.long).name)
        }
    }

    @Test fun room() {
        val films = said["saved"]!!.jsonArray.map { it.jsonObject }.map {
            SavedFilm(it.text("id")!!, it.text("title")!!, it.text("name")!!, it["bytes"]!!.jsonPrimitive.long, it.text("savedBy"), it["watchedAt"]?.jsonPrimitive?.longOrNull)
        }
        assertEquals(said["savedTitles"]!!.jsonArray.map { t -> t.jsonArray.map { it.jsonPrimitive.content } }, StorageRules.titles(films).map { listOf(it.id, "${it.bytes}", "${it.count}", "${it.watched}") })
        for (d in said["due"]!!.jsonArray.map { it.jsonArray }) {
            val due = StorageRules.due(films, DeleteWatched.valueOf(d[0].jsonPrimitive.content), "p1", d[1].jsonPrimitive.long, d[2].jsonArray.map { it.jsonPrimitive.content }.toSet())
            assertEquals(d[3].jsonArray.map { it.jsonPrimitive.content }, due)
        }
        for (f in said["fits"]!!.jsonArray.map { it.jsonArray }) {
            assertEquals(f[3].jsonPrimitive.content == "true", StorageRules.fits(f[0].jsonPrimitive.long, f[1].jsonPrimitive.long, f[2].jsonPrimitive.intOrNull))
        }
    }
}
