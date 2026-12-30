package app.harbor.core.subtitles

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class SubtitlePickingTest {
    private fun sub(id: String, lang: String) = OnlineSubtitle(id, id, lang, OnlineSubtitle.Source.addon)
    private val langs = listOf("en", "fr")

    @Test fun replacesForAWantedLanguageOrASurerOne() {
        fun r(found: String, sure: Int, now: SubtitlePicking.Now?, ownFirst: Boolean = false) = SubtitlePicking.replaces(found, sure, now, langs, ownFirst)
        assertTrue(r("de", 0, null))
        assertTrue(r("en", 0, SubtitlePicking.Now("fr", false)))
        assertFalse(r("fr", 9, SubtitlePicking.Now("en", true)))
        assertTrue(r("en", 4, SubtitlePicking.Now("en", false)))
        assertFalse(r("en", 4, SubtitlePicking.Now("en", false), ownFirst = true))
        assertFalse(r("en", 9, SubtitlePicking.Now("en", true)))
    }

    @Test fun candidatesAreTheFewBestAndOneBeforeOnlyGivesWayToASurer() {
        val all = (1..8).map { sub("s$it", "en") }
        assertEquals(SubtitlePreflight.MOST, SubtitlePicking.candidates(all, { 0 }, null, 0, langs, false).size)
        val now = SubtitlePicking.Now("en", true)
        assertEquals(listOf("s1"), SubtitlePicking.candidates(all, { if (it.id == "s1") 7 else 4 }, now, 5, langs, false).map { it.id })
    }

    @Test fun picksTheFirstWhoseLinesSuitTheLength() {
        val good = (0 until 60).map { SubCue(it * 90.0, it * 90.0 + 2, "x") }
        // Made for something far longer than the film.
        val long = (1..4).map { SubCue(it * 5000.0, it * 5000.0 + 2, "x") }
        assertEquals(0, SubtitlePicking.pick(listOf(good, long), 5400.0))
        assertEquals(1, SubtitlePicking.pick(listOf(long, good), 5400.0))
        assertNull(SubtitlePicking.pick(emptyList(), 5400.0))
        assertEquals(600.0, SubtitlePicking.delay(900.0), 0.0)
    }
}
