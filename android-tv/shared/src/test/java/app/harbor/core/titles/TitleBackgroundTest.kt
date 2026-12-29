package app.harbor.core.titles

import app.harbor.core.Fixtures
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class TitleBackgroundTest {
    private val golden = Fixtures.json("title-background") as JsonObject

    private fun JsonElement?.all(): List<JsonElement> = this.list
    private fun JsonElement?.words(): List<String> = all().mapNotNull { it.text }

    @Test fun episodesArePickedAsTheCurrentAppPicksThem() {
        for (r in golden["risky"].all()) assertEquals(r["title"].text, r["risky"].bool, PodcastRank.isRisky(r["title"].text!!))
        for (s in golden["searches"].all()) {
            val got = PodcastRank.kept(s["raw"].all().mapNotNull { it.obj }, s["titles"].words(), s["year"].int, s["directors"].words())
            assertEquals(s["kept"].words(), got.map { it.id })
        }
    }

    @Test fun pagesAreReadAsTheCurrentAppReadsThem() {
        for (s in golden["slugs"].all()) {
            assertEquals(s["slugs"].words(), ProductionPage.slugs(s["title"].text!!, s["original"].text, s["year"].int!!))
        }
        for (p in golden["pages"].all()) {
            val e = p["expect"]
            val got = ProductionPage.of(p["html"].text!!)?.facts("https://s/x", e["imdbId"].text, e["titles"].words(), e["year"].int!!)
            val want = p["facts"].obj
            if (want == null) {
                assertTrue(got == null || got.isEmpty)
                continue
            }
            assertEquals(want["acquisition"].text, got?.acquisition)
            assertEquals(want["cameras"].words(), got?.cameras)
            assertEquals(want["lenses"].words(), got?.lenses)
            assertEquals(want["filmStock"].words(), got?.stock)
            assertEquals(want["negativeWidth"].text, got?.width)
            assertEquals(want["aperture"].text, got?.aperture)
            assertEquals(want["aspectRatio"].text, got?.ratio)
            assertEquals(want["finish"].text, got?.finish)
        }
    }

    @Test fun theLinesStandWhereTheReleasedAppHasThem() {
        val raw = JsonObject(
            mapOf(
                "status" to JsonPrimitive("Released"), "budget" to JsonPrimitive(5_000_000), "vote_average" to JsonPrimitive(7.5), "vote_count" to JsonPrimitive(3),
            ),
        )
        val b = TitleBackground(
            Adaptation("A", listOf("B")),
            ProductionFacts(acquisition = "Celluloid", cameras = listOf("C"), width = "65mm", page = "p"),
            listOf(PodcastTalk("1", "t", "s", minutes = 40)),
        )
        val lines = TitleFacts.from(raw, "movie", "US").lines(b)
        assertEquals(listOf("Status", "Based on", "Budget", "Shot on", "Camera", "Discussed on", "Rating"), lines.map { it.label })
        assertEquals(TitleFacts.Value.Made(listOf("Film", "65mm"), "p"), lines[3].value)
    }

    @Test fun entryOfAVideo() {
        assertEquals("kitsu:43078", AnimeParts.entry("kitsu:43078:3", "tt1"))
        assertEquals("mal:5", AnimeParts.entry("tt1:1:2", "mal:5"))
        assertEquals(null, AnimeParts.entry("tt1:1:2", "tt1"))
    }
}
