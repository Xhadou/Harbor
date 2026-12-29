package app.harbor.tv

import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.longOrNull
import kotlinx.serialization.json.put
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** The sealed-section edits and the private Continue Watching read, as the Mac's keyed stores define them. */
class KeyedWritesTest {
    private val day = 24L * 60 * 60 * 1000
    private val hour = 3_600_000L

    private fun items(store: JsonElement?) = store!!.jsonObject["items"]!!.jsonObject
    private fun gone(store: JsonElement?) = store!!.jsonObject["gone"]!!.jsonObject
    private fun at(o: JsonObject, key: String) = o[key]!!.jsonObject["t"]!!.jsonPrimitive.longOrNull

    // ------------------------------------------------------------ keyedWith

    @Test fun anEntryIsWrittenWithItsTimeAndValueAndLeavesNoRemoval() {
        val first = keyedWith(null, "a", 10, buildJsonObject { put("x", 1) })
        assertEquals(10L, at(items(first), "a"))
        assertEquals(JsonPrimitive(1), items(first)["a"]!!.jsonObject["v"]!!.jsonObject["x"])
        assertTrue(gone(first).isEmpty())
    }

    @Test fun aSetEntryCarriesOnlyItsTime() {
        val s = keyedWith(null, "a", 10, JsonObject(emptyMap()), set = true)
        assertFalse(items(s)["a"]!!.jsonObject.containsKey("v"))
    }

    @Test fun aRemovalDropsTheEntryAndRecordsWhen() {
        val s = keyedWith(keyedWith(null, "a", 10, JsonPrimitive("v")), "a", 20, null)
        assertTrue(items(s).isEmpty())
        assertEquals(JsonPrimitive(20L), gone(s)["a"])
    }

    @Test fun writingAgainTakesTheRemovalRecordBack() {
        val removed = keyedWith(keyedWith(null, "a", 10, JsonPrimitive("v")), "a", 20, null)
        val back = keyedWith(removed, "a", 30, JsonPrimitive("v"))
        assertTrue(gone(back).isEmpty())
        assertEquals(30L, at(items(back), "a"))
    }

    @Test fun otherKeysAreLeftAsTheyWere() {
        val s = keyedWith(keyedWith(null, "a", 10, JsonPrimitive("v")), "b", 20, null)
        assertEquals(10L, at(items(s), "a"))
        assertEquals(JsonPrimitive(20L), gone(s)["b"])
    }

    // ------------------------------------------------------------ the write maps

    private fun edit(f: (MutableMap<String, JsonElement>) -> Unit, from: Map<String, JsonElement> = emptyMap()) =
        from.toMutableMap().also(f)

    @Test fun anEpisodeMarkedWatchedJoinsTheSetAndLeavesTheUnwatchedOnes() {
        val before = edit({ editUnwatched(it, "tt1", 2, 3, 5) })
        val m = edit({ editWatched(it, "tt1", 2, 3, 9) }, before)
        assertEquals(9L, at(items(m["episodes"]), "tt1|2|3"))
        assertFalse(items(m["episodes"])["tt1|2|3"]!!.jsonObject.containsKey("v"))
        assertTrue(items(m["unwatched"]).isEmpty())
        assertEquals(JsonPrimitive(9L), gone(m["unwatched"])["tt1|2|3"])
        assertEquals(JsonPrimitive(9L), gone(m["unwatchedAt"])["tt1|2|3"])
        assertNull(m["movies"])
    }

    @Test fun aFilmMarkedWatchedJoinsTheMovies() {
        val m = edit({ editWatched(it, "tt9", null, null, 7) })
        assertEquals(7L, at(items(m["movies"]), "tt9"))
        assertNull(m["episodes"])
    }

    @Test fun anEpisodeMarkedUnwatchedMovesToTheUnwatchedSetWithItsTime() {
        val before = edit({ editWatched(it, "tt1", 1, 4, 5) })
        val m = edit({ editUnwatched(it, "tt1", 1, 4, 9) }, before)
        assertTrue(items(m["episodes"]).isEmpty())
        assertEquals(JsonPrimitive(9L), gone(m["episodes"])["tt1|1|4"])
        assertEquals(9L, at(items(m["unwatched"]), "tt1|1|4"))
        assertEquals(JsonPrimitive(9L), items(m["unwatchedAt"])["tt1|1|4"]!!.jsonObject["v"])
        assertEquals(JsonPrimitive(9L), gone(m["watchedAt"])["tt1|1|4"])
    }

    @Test fun aFilmMarkedUnwatchedLeavesBothOfItsSets() {
        val before = edit({ editWatched(it, "tt9", null, null, 5) })
        val m = edit({ editUnwatched(it, "tt9", null, null, 9) }, before)
        assertTrue(items(m["movies"]).isEmpty())
        assertEquals(JsonPrimitive(9L), gone(m["movies"])["tt9"])
        assertTrue(items(m["flags"]).isEmpty())
        assertEquals(JsonPrimitive(9L), gone(m["flags"])["tt9"])
    }

    @Test fun aFinishedFilmLeavesContinueWatchingAndItsResumePoint() {
        val cw = buildJsonObject { put("id", "tt9") }
        val resume = buildJsonObject { put("ms", 5) }
        val playing = edit({ editWatching(it, "tt9", cw, "tt9", resume, false, 5) })
        assertEquals(5L, at(items(playing["cw"]), "tt9"))
        assertEquals(cw, items(playing["cw"])["tt9"]!!.jsonObject["v"])
        val done = edit({ editWatching(it, "tt9", cw, "tt9", resume, true, 9) }, playing)
        assertTrue(items(done["cw"]).isEmpty())
        assertTrue(items(done["resume"]).isEmpty())
        assertEquals(JsonPrimitive(9L), gone(done["cw"])["tt9"])
        assertEquals(JsonPrimitive(9L), gone(done["resume"])["tt9"])
    }

    @Test fun aDismissalCarriesItsTimeAndTheVideo() {
        val m = edit({ editDismissed(it, listOf("tt1", "tt2"), "tt1:1:2", 8) })
        val d = items(m["dismissed"])
        assertEquals(setOf("tt1", "tt2"), d.keys)
        assertEquals(JsonPrimitive(8L), d["tt1"]!!.jsonObject["v"]!!.jsonObject["t"])
        assertEquals(JsonPrimitive("tt1:1:2"), d["tt1"]!!.jsonObject["v"]!!.jsonObject["v"])
    }

    @Test fun ownershipPutsEachTitleInOrOutWithItsTime() {
        val m = edit({ editOwnership(it, listOf("tt1"), true, 4) })
        val out = edit({ editOwnership(it, listOf("tt1", "tt2"), false, 6) }, m)
        val o = items(out["owners"])
        assertEquals(JsonPrimitive(false), o["tt1"]!!.jsonObject["v"]!!.jsonObject["on"])
        assertEquals(6L, at(o, "tt1"))
        assertEquals(setOf("tt1", "tt2"), o.keys)
    }

    // ------------------------------------------------------------ removal records age

    private fun storeWithGone(gone: Map<String, Long>) = buildJsonObject {
        put("items", buildJsonObject { })
        put("gone", buildJsonObject { gone.forEach { (k, t) -> put(k, t) } })
    }

    @Test fun removalRecordsOlderThanNinetyDaysAreDropped() {
        val now = 200 * day
        val p = buildJsonObject {
            put("cw", storeWithGone(mapOf("old" to now - 91 * day, "edge" to now - 90 * day, "new" to now - day)))
        }
        val g = gone(pruneRemovals(p, now)["cw"])
        assertEquals(setOf("edge", "new"), g.keys)
    }

    @Test fun onlyTheNewestFiveThousandRemovalRecordsStay() {
        val now = 200 * day
        val many = (0 until GONE_MAX + 20).associate { "k$it" to now - 1_000L - it }
        val g = gone(pruneRemovals(buildJsonObject { put("cw", storeWithGone(many)) }, now)["cw"])
        assertEquals(GONE_MAX, g.size)
        assertTrue("k0" in g.keys)
        assertFalse("k${GONE_MAX + 19}" in g.keys)
    }

    @Test fun pruningLeavesEntriesAndOtherFieldsAlone() {
        val now = 200 * day
        val store = buildJsonObject {
            put("items", buildJsonObject { put("a", buildJsonObject { put("t", 1L) }) })
            put("gone", buildJsonObject { put("x", now - 100 * day) })
        }
        val p = buildJsonObject { put("cw", store); put("note", JsonPrimitive("keep")) }
        val out = pruneRemovals(p, now)
        assertEquals(store["items"], out["cw"]!!.jsonObject["items"])
        assertEquals(JsonPrimitive("keep"), out["note"])
    }

    @Test fun aPayloadWithNothingToAgeIsReturnedAsItWas() {
        val now = 200 * day
        val p = buildJsonObject { put("cw", storeWithGone(mapOf("a" to now - day))) }
        assertEquals(p, pruneRemovals(p, now))
    }

    // ------------------------------------------------------------ what a sealed write sends

    private fun entries(n: Int) = buildJsonObject { (0 until n).forEach { put("k$it", buildJsonObject { put("t", it.toLong() + 1); put("v", "x".repeat(50)) }) } }
    private val size = { p: JsonObject -> p.toString().toByteArray().size }

    @Test fun aWriteAgesRemovalRecordsBeforeTrimming() {
        val now = 200 * day
        val store = buildJsonObject {
            put("items", entries(10))
            put("gone", buildJsonObject {
                put("stale", now - 91 * day)
                put("fresh", now - day)
            })
        }
        val p = buildJsonObject { put("cw", store) }
        // Fits only once the stale record is gone: the entries must all survive that.
        val budget = size(pruneRemovals(p, now))
        val fit = fitForSend(p, now, budget, size)!!
        assertEquals(0, fit.dropped)
        assertEquals(setOf("fresh"), gone(fit.payload["cw"]).keys)
        assertEquals(10, items(fit.payload["cw"]).size)
    }

    @Test fun aWriteKeepsOnlyTheNewestFiveThousandRemovalRecords() {
        val now = 200 * day
        val many = (0 until GONE_MAX + 20).associate { "k$it" to now - 1_000L - it }
        val fit = fitForSend(buildJsonObject { put("cw", storeWithGone(many)) }, now, Int.MAX_VALUE, size)!!
        val g = gone(fit.payload["cw"])
        assertEquals(GONE_MAX, g.size)
        assertTrue("k0" in g.keys)
        assertFalse("k${GONE_MAX + 19}" in g.keys)
    }

    @Test fun aWriteStillTrimsTheOldestEntriesAfterAgeing() {
        val now = 200 * day
        val store = buildJsonObject {
            put("items", entries(40))
            put("gone", buildJsonObject { put("stale", now - 91 * day); put("fresh", now - day) })
        }
        val p = buildJsonObject { put("cw", store) }
        val budget = size(pruneRemovals(p, now)) / 2
        val fit = fitForSend(p, now, budget, size)!!
        assertTrue(fit.dropped > 0)
        assertTrue(size(fit.payload) <= budget)
        val kept = items(fit.payload["cw"])
        assertTrue("k39" in kept.keys)
        assertFalse("k0" in kept.keys)
        assertEquals(setOf("fresh"), gone(fit.payload["cw"]).keys)
    }

    @Test fun aWriteThatCannotFitIsRefused() {
        val p = buildJsonObject { put("cw", storeWithGone(emptyMap())) }
        assertNull(fitForSend(p, 200 * day, 1, size))
    }

    // ------------------------------------------------------------ the 90 / 92 percent rules

    @Test fun anEpisodeStaysUntilNinetyTwoPercent() {
        assertFalse(episodeDoneWith((hour * 0.91).toLong(), hour))
        assertTrue(episodeDoneWith((hour * 0.92).toLong(), hour))
        assertTrue(episodeDoneWith((hour * 0.99).toLong(), hour))
        assertFalse(episodeDoneWith(60_000, 0))
    }

    private fun entry(id: String, type: String, pos: Long, dur: Long, t: Long) = buildJsonObject {
        put("t", t)
        put("v", buildJsonObject {
            put("id", id); put("type", type); put("name", "Name $id"); put("positionMs", pos); put("durationMs", dur); put("t", t)
        })
    }

    private fun watching(vararg e: Pair<String, JsonObject>, dismissed: Map<String, Long> = emptyMap()) = buildJsonObject {
        put("cw", buildJsonObject { put("items", buildJsonObject { e.forEach { (k, v) -> put(k, v) } }); put("gone", buildJsonObject { }) })
        put("dismissed", buildJsonObject {
            put("items", buildJsonObject { dismissed.forEach { (k, t) -> put(k, buildJsonObject { put("t", t) }) } })
            put("gone", buildJsonObject { })
        })
    }

    private fun marks(films: Map<String, Long>) = buildJsonObject {
        put("movies", buildJsonObject { put("items", buildJsonObject { films.forEach { (k, t) -> put(k, buildJsonObject { put("t", t) }) } }); put("gone", buildJsonObject { }) })
    }

    private fun ids(w: JsonObject, m: JsonObject? = null) = privateContinueOf(w) { m }.map { it._id }

    @Test fun anEpisodeAtNinetyOnePercentIsKeptAndAtNinetyTwoIsGone() {
        val w = watching("a" to entry("a", "series", (hour * 0.91).toLong(), hour, 5), "b" to entry("b", "series", (hour * 0.92).toLong(), hour, 5))
        assertEquals(listOf("a"), ids(w))
    }

    @Test fun aFilmIsGoneFromNinetyPercent() {
        val w = watching("a" to entry("a", "movie", (hour * 0.89).toLong(), hour, 5), "b" to entry("b", "movie", (hour * 0.9).toLong(), hour, 5))
        assertEquals(listOf("a"), ids(w))
    }

    @Test fun aFilmMarkedWatchedAfterItsLastPlayIsGoneEvenWithLittleProgress() {
        val w = watching("a" to entry("a", "movie", (hour * 0.3).toLong(), hour, 5))
        assertEquals(emptyList<String>(), ids(w, marks(mapOf("a" to 9L))))
    }

    @Test fun aFilmPlayedAgainAfterTheMarkIsKept() {
        val w = watching("a" to entry("a", "movie", (hour * 0.3).toLong(), hour, 20))
        assertEquals(listOf("a"), ids(w, marks(mapOf("a" to 9L))))
    }

    @Test fun aFilmMarkedWatchedBetweenSeventyAndNinetyStays() {
        val w = watching("a" to entry("a", "movie", (hour * 0.8).toLong(), hour, 5))
        assertEquals(listOf("a"), ids(w, marks(mapOf("a" to 9L))))
    }

    @Test fun theMarksAreOpenedOnlyWhenAFilmNeedsThem() {
        var opened = 0
        val onlyEpisodes = watching("a" to entry("a", "series", hour / 2, hour, 5))
        assertEquals(listOf("a"), privateContinueOf(onlyEpisodes) { opened++; null }.map { it._id })
        assertEquals(0, opened)
        val film = watching("f" to entry("f", "movie", hour / 2, hour, 5), "g" to entry("g", "movie", hour / 3, hour, 6))
        privateContinueOf(film) { opened++; null }
        assertEquals(1, opened)
    }

    @Test fun aDismissedTitleIsGoneUntilItIsWatchedAgain() {
        val w = watching("a" to entry("a", "series", hour / 2, hour, 5), "b" to entry("b", "series", hour / 2, hour, 15), dismissed = mapOf("a" to 5L, "b" to 10L))
        assertEquals(listOf("b"), ids(w))
    }

    @Test fun theNewestComeFirstAndOneCardPerTitle() {
        val w = watching("a" to entry("a", "series", hour / 2, hour, 5), "b" to entry("b", "series", hour / 2, hour, 9), "c" to entry("c", "movie", hour / 2, hour, 7))
        assertEquals(listOf("b", "c", "a"), ids(w))
    }

    @Test fun anEntryWithNoPlaceIsNotListed() {
        val w = watching("a" to entry("a", "series", 0, hour, 5))
        assertEquals(emptyList<String>(), ids(w))
    }

    @Test fun aChosenPointDecidesFilmsAndEpisodesAlike() {
        val at70 = (hour * 0.7).toLong()
        val w = watching("a" to entry("a", "movie", at70, hour, 5), "b" to entry("b", "series", at70, hour, 6), "kitsu:1" to entry("kitsu:1", "series", at70, hour, 7))
        fun left(titles: Double?, anime: Double?) = privateContinueOf(w, { if (animeId(it)) anime else titles }) { null }.map { it._id }
        assertEquals(listOf("kitsu:1", "b", "a"), left(null, null))
        assertEquals(listOf("kitsu:1"), left(0.7, null))
        assertEquals(listOf("b", "a"), left(0.75, 0.6))
        // The whole way: only the very end takes them off.
        assertEquals(listOf("kitsu:1", "b", "a"), left(1.0, 1.0))
        // The last place is still known once it is off the row.
        assertEquals(listOf("kitsu:1", "b", "a"), privatePlacesOf(w).map { it._id })
    }

    @Test fun aFinishedEpisodeStaysWhereTheRowGoesOn() {
        fun cw(id: String, type: String, share: Double, t: Long) = buildJsonObject {
            put("id", id); put("type", type); put("name", id); put("videoId", "$id:1:1"); put("positionMs", (hour * share).toLong()); put("durationMs", hour); put("t", t)
        }
        var store: JsonElement? = null
        for ((e, t) in listOf(cw("a", "series", 0.97, 30) to 30L, cw("b", "movie", 0.97, 20) to 20L, cw("c", "series", 0.98, 10) to 10L)) store = keyedWith(store, e["id"]!!.jsonPrimitive.content, t, e)
        val w = JsonObject(mapOf("cw" to store!!, "dismissed" to keyedWith(null, "c", 11, buildJsonObject { put("t", 11) })))
        assertEquals(emptyList<String>(), privateContinueOf(w) { null }.map { it._id })
        assertEquals(listOf("a"), privateContinueOf(w, finished = true) { null }.map { it._id })
    }
}
