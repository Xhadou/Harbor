package app.harbor.tv

import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** When something counts as watched, and that nothing moves until someone chooses. */
class WatchedPointTest {
    private val hour = 3_600_000L
    private fun at(share: Double) = Math.round(hour * share)

    @Test fun onlyARealNumberIsAChoice() {
        assertNull(watchedPercent(null))
        assertNull(watchedPercent(JsonNull))
        assertNull(watchedPercent(JsonPrimitive("80")))
        assertNull(watchedPercent(JsonPrimitive(true)))
        assertEquals(80.0, watchedPercent(JsonPrimitive(80))!!, 0.0)
        assertEquals(50.0, watchedPercent(JsonPrimitive(10))!!, 0.0)
        assertEquals(100.0, watchedPercent(JsonPrimitive(140))!!, 0.0)
    }

    @Test fun filmsAndAnimeAreChosenApart() {
        val p = WatchedPoints.from(buildJsonObject { put("nonAnimeWatchedThreshold", 95); put("animeWatchedThreshold", JsonNull) })
        assertTrue(p.chosen)
        assertEquals(0.95, p.of(anime = false)!!, 1e-9)
        assertNull(p.of(anime = true))
        assertFalse(WatchedPoints.from(MacDefaults.settings).chosen)
        assertFalse(WatchedPoints.from(null).chosen)
    }

    @Test fun theDefaultsCarryBothAsNotChosen() {
        assertEquals(JsonNull, MacDefaults.settings["animeWatchedThreshold"])
        assertEquals(JsonNull, MacDefaults.settings["nonAnimeWatchedThreshold"])
    }

    @Test fun withoutAChoiceEveryMarkIsWhereItWas() {
        assertFalse(countsAsWatched(at(0.7), hour, null))
        assertTrue(countsAsWatched(at(0.71), hour, null))
        assertFalse(positionFinished(at(0.89), hour, null))
        assertTrue(positionFinished(at(0.9), hour, null))
        assertFalse(pastPoint(LibState(timeOffset = at(0.99), duration = hour), null))
        assertFalse(countsAsWatched(at(0.9), 0, null))
    }

    @Test fun aChoiceIsTheOneMarkForAll() {
        for (percent in WATCHED_POINTS) {
            val point = percent / 100.0
            val short = at(point - 0.01); val past = at(point)
            assertFalse(countsAsWatched(short, hour, point)); assertTrue(countsAsWatched(past, hour, point))
            assertFalse(positionFinished(short, hour, point)); assertTrue(positionFinished(past, hour, point))
            assertFalse(episodeDoneWith(short, hour, point)); assertTrue(episodeDoneWith(past, hour, point))
            for (type in listOf("movie", "series")) {
                fun item(pos: Long) = LibItem("tt1", "T", type, state = LibState(timeOffset = pos, duration = hour))
                assertTrue("$type at $percent", item(short).inProgress(point))
                assertFalse("$type at $percent", item(past).inProgress(point))
            }
        }
    }

    @Test fun aPlaceLeftBeforeTheChoiceIsJudgedByIt() {
        val place = LibState(timeOffset = at(0.6), duration = hour)
        assertTrue(pastPoint(place, 0.5))
        assertFalse(pastPoint(place, 0.65))
        assertFalse(pastPoint(null, 0.5))
    }

    @Test fun animeIsKnownByItsIdOrOnceLearned() {
        val prefs = FakePrefs()
        val anime = AnimeTitles(prefs)
        listOf("kitsu:7936", "mal:1:2", "anilist:3", "anidb:4").forEach { assertTrue(it, it in anime) }
        assertFalse("tt0388629" in anime)
        assertTrue(anime.learn(listOf("tt0388629", "tmdb:37854")))
        assertFalse(anime.learn(listOf("tt0388629:1:2")))
        assertFalse(anime.learn(listOf("kitsu:1")))
        // Its episodes too, and after a restart.
        listOf("tt0388629:1:2", "tmdb:37854:1:1").forEach { assertTrue(it, it in AnimeTitles(prefs)) }
        assertFalse("tmdb:1" in AnimeTitles(prefs))
    }
}
