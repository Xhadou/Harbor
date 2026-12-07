package app.harbor.tv

import kotlinx.serialization.json.jsonObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class TrackPlanTest {
    private fun settings(json: String) = TrackDefaults.from(Parser.parseToJsonElement(json).jsonObject)

    @Test fun macNamesBecomeLanguageKeys() {
        val d = settings("""{"preferredSubLangs":["English","Portuguese (Brazil)"],"preferredAudioLangs":["Japanese","English"]}""")
        assertEquals(listOf("en", "pt-BR"), d.subLangs)
        assertEquals(listOf("ja", "en"), d.audioLangs)
        assertFalse(d.subsOff)
    }

    @Test fun missingListsFallBackLikeTheMac() {
        val d = settings("""{"preferredLanguages":["French"],"subtitlesOffByDefault":true}""")
        assertEquals(listOf("fr"), d.subLangs)
        assertEquals(listOf("fr"), d.audioLangs)
        assertTrue(d.subsOff)
        assertEquals(listOf("en"), settings("{}").subLangs)
    }

    @Test fun japaneseIsDroppedUnlessAnime() {
        val d = TrackDefaults(listOf("ja", "en"), listOf("ja", "en"), false)
        assertEquals(listOf("en"), trackPlan(d, null, anime = false).audio)
        assertEquals(listOf("ja", "en"), trackPlan(d, null, anime = true).audio)
        // Nothing else left: Japanese stays.
        assertEquals(listOf("ja"), trackPlan(TrackDefaults(listOf("ja"), listOf("ja"), false), null, anime = false).text)
    }

    @Test fun originalIsTheTitlesLanguage() {
        val d = TrackDefaults(listOf("en"), listOf(ORIGINAL, "en"), false)
        assertEquals(listOf("ja", "en"), trackPlan(d, null, anime = true).audio)
        assertEquals(listOf("ko", "en"), trackPlan(d, null, anime = false, original = "ko").audio)
        assertEquals(listOf("en"), trackPlan(d, null, anime = false).audio)
    }

    @Test fun theShowsChoiceComesFirst() {
        val d = TrackDefaults(listOf("en", "fr"), listOf("en"), false)
        val plan = trackPlan(d, ShowTracks(text = "fr", audio = "ja"), anime = true)
        assertEquals(listOf("fr", "en"), plan.text)
        assertEquals(listOf("ja", "en"), plan.audio)
        assertFalse(plan.textOff)
    }

    @Test fun offForTheShowOrByDefault() {
        val on = TrackDefaults(listOf("en"), listOf("en"), false)
        val off = on.copy(subsOff = true)
        assertTrue(trackPlan(on, ShowTracks(text = OFF_KEY), anime = false).textOff)
        assertTrue(trackPlan(off, null, anime = false).textOff)
        // Turned on for this show overrides "off by default".
        assertFalse(trackPlan(off, ShowTracks(text = "en"), anime = false).textOff)
    }

    @Test fun animeByIdOrGenre() {
        assertTrue(isAnime("kitsu:123", emptyList()))
        assertTrue(isAnime("tt1", listOf("Action", "Anime")))
        assertFalse(isAnime("tt1", listOf("Animation")))
    }
}
