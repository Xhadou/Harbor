package app.harbor.tv

import app.harbor.core.subtitles.withoutNotes
import app.harbor.core.titles.episodeStill
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** The rules settings of the phone switch on. */
class SettingRulesTest {
    @Test fun `notes for the hard of hearing go, what is said stays`() {
        assertEquals("Who's there?", withoutNotes("[door creaks]\nWho's there?"))
        assertEquals("- Run!\n- Why?", withoutNotes("- JOHN: Run!\n- MARY (WHISPERING): Why?"))
        assertEquals("", withoutNotes("(SIGHS)"))
        assertEquals("Wait (for me) here", withoutNotes("Wait (for me) here"))
    }

    @Test fun `a track with a blocked word isn't picked, unless every one has it`() {
        val tracks = listOf("English Commentary", "English")
        assertEquals(listOf("English"), allowed(tracks, listOf("commentary")) { it })
        assertEquals(tracks, allowed(tracks, listOf("english")) { it })
        assertEquals(tracks, allowed(tracks, emptyList()) { it })
    }

    @Test fun `episode pictures come in the size asked for`() {
        assertEquals("https://image.tmdb.org/t/p/w780/a.jpg", episodeStill("https://image.tmdb.org/t/p/original/a.jpg", sharp = true))
        assertEquals("https://image.tmdb.org/t/p/w300/a.jpg", episodeStill("https://image.tmdb.org/t/p/w780/a.jpg", sharp = false))
        assertEquals("https://episodes.metahub.space/tt1/1/2/w300.jpg", episodeStill("https://episodes.metahub.space/tt1/1/2/w780.jpg", sharp = false))
        assertEquals("https://elsewhere/a.jpg", episodeStill("https://elsewhere/a.jpg", sharp = true))
        assertNull(episodeStill(null, sharp = true))
    }

    @Test fun `who is asked about a title follows the metadata settings`() {
        val own = Addon("https://own.example", "Own", listOf(Addon.Resource("meta", null, null)))
        val cinemeta = Stremio.metaBases(emptyList(), "movie", "tt1").single()
        assertEquals(listOf(own.base, cinemeta), Stremio.metaBases(listOf(own), "movie", "tt1"))
        assertEquals(listOf(cinemeta, own.base), Stremio.metaBases(listOf(own), "movie", "tt1", cinemeta = true))
        assertEquals(listOf(own.base, cinemeta), Stremio.metaBases(listOf(own), "movie", "tt1", cinemeta = false))
        assertEquals(listOf(own.base), Stremio.metaBases(listOf(own), "movie", "tt1", strict = true, cinemeta = true))
    }

    @Test fun `without TMDB first an addon's match leads`() {
        val tmdb = Meta(id = "tmdb:movie:1", type = "movie", name = "Theirs")
        val addon = Meta(id = "own:1", type = "series", name = "Mine")
        val sources = listOf(SearchSource(SearchSource.Kind.TMDB) { emptyList() }, SearchSource(SearchSource.Kind.ADDON) { emptyList() })
        val answers = listOf(listOf(tmdb), listOf(addon))
        assertEquals("Films", searchRows(sources, answers).first().title)
        assertEquals("Series", searchRows(sources, answers, tmdbFirst = false).first().title)
    }
}
