package app.harbor.core.subtitles

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class SubtitleLinesTest {
    private val spoken: (String) -> String = { "lang-$it" }
    private fun found(url: String, lang: String, percent: Int? = null, sure: Boolean = false, hi: Boolean? = null) =
        RankedSubtitle(OnlineSubtitle(url, url, lang, OnlineSubtitle.Source.addon, hearingImpaired = hi, format = "srt"), percent, sure)

    @Test fun aFetchedOneStandsOnceAsTheTrackItBecame() {
        val tracks = listOf(SubtitleTrack(1, "eng", "English", "subrip"), SubtitleTrack(2, "eng", external = true, selected = true, externalFilename = "/c/a.srt"))
        val all = SubtitleLine.all(tracks, listOf(found("u1", "en", 40), found("u2", "fr")), mapOf("u1" to "/c/a.srt"), spoken)
        assertEquals(listOf("t1", "fu1", "fu2"), all.map { it.id })
        assertEquals(2, all[1].track?.number)
        assertEquals("SRT", all[0].detail.substringAfterLast(" · "))
        assertNull(all[2].track)
    }

    @Test fun betterOnlyWhereItSurelyFitsAndTheOneShowingDoesNot() {
        val on = SubtitleTrack(3, "en", external = true, selected = true, externalFilename = "/c/a.srt")
        fun better(vararg more: RankedSubtitle) = SubtitleLine.better(SubtitleLine.all(listOf(on), listOf(found("u1", "en", 40)) + more, mapOf("u1" to "/c/a.srt"), spoken))?.id
        assertEquals("fu2", better(found("u2", "en", 90, sure = true)))
        assertNull(better(found("u2", "en", 50, sure = true)))
        assertNull(better(found("u2", "en", 90)))
        assertNull(better(found("u2", "fr", 90, sure = true)))
        assertNull(better(found("u2", "en", 90, sure = true, hi = true)))
        // The film's own is taken to fit.
        assertNull(SubtitleLine.better(SubtitleLine.all(listOf(SubtitleTrack(1, "en", selected = true)), listOf(found("u2", "en", 90, sure = true)), emptyMap(), spoken)))
    }
}
