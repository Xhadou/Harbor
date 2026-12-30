package app.harbor.tv

import app.harbor.core.usage.Meter
import app.harbor.core.usage.UsageBook.Kind
import org.junit.Assert.assertEquals
import org.junit.Test

/** What the player's bytes are counted as. */
class PlayLabelTest {
    private fun play(type: String = "movie", group: String? = null) = Screen.Play("https://cdn.example/a.mkv", "Pilot", type, "tt1", "A Show", "https://art.example/p.jpg", "tt1:1:1", "Addon", group)
    private fun stream(name: String, detail: String = "") = Stream(name, detail, "https://cdn.example/a.mkv", null, "Addon")

    @Test fun aFilmWithItsShowTheProfileAndTheQuality() = assertEquals(
        Meter.Label(Kind.film, Meter.Use("tt1", "A Show", "https://art.example/p.jpg", "me", "4K")),
        playLabel(play("series"), stream("Addon", "A.Show.S01E01.2160p.WEB-DL"), "me"),
    )

    @Test fun withoutASourceListTheReleaseGroupTellsTheQuality() =
        assertEquals("1080p", playLabel(play(group = "addon|1080p|bluray"), null, "me").use?.quality)

    @Test fun aQualityNobodySaidIsNone() = assertEquals(null, playLabel(play(), stream("Addon", "A film"), "me").use?.quality)

    @Test fun aChannelIsLiveTv() {
        for (type in listOf("tv", "channel", "events")) assertEquals(type, Kind.live, playLabel(play(type), null, "me").kind)
        for (type in listOf("movie", "series", "anime")) assertEquals(type, Kind.film, playLabel(play(type), null, "me").kind)
    }
}
