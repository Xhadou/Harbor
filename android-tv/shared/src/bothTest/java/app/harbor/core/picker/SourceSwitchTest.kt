package app.harbor.core.picker

import app.harbor.core.streams.AddonStream
import app.harbor.core.streams.DebridSlug
import app.harbor.core.streams.ScoredStream
import app.harbor.core.streams.SourceSort
import app.harbor.core.streams.StreamParser
import app.harbor.core.streams.Tier
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class SourceSwitchTest {
    private fun source(title: String, addon: String = "a", url: String? = null, hash: Int? = null, cached: Boolean = false, langs: List<String>? = null): ScoredStream {
        val s = AddonStream(addon, addon.replaceFirstChar { it.uppercase() }, addonUrl = "https://$addon", title = title, url = url, infoHash = hash?.let { "$it".repeat(40) })
        val p = StreamParser.parse(s)
        return ScoredStream(p.copy(cached = if (cached) mapOf(DebridSlug.rd to true) else p.cached, audioLanguages = langs ?: p.audioLanguages), 0.0, emptyList(), Tier.p1080)
    }

    private val found = FoundSources(
        all = listOf(
            source("Film.2024.2160p.BluRay.REMUX.x265-A", hash = 1, cached = true, langs = listOf("English")),
            source("Film.2024.1080p.WEB-DL.x264-B", "b", url = "https://x/1.mkv", langs = listOf("German")),
            source("Film.2024.1080p.WEB-DL.x264-C", "b", hash = 2, langs = emptyList()),
            source("Film.2024.HDCAM.x264-D", "b", hash = 3, langs = listOf("Multi")),
            source("Buy it", "watchhub", url = "https://shop/1", langs = listOf("French")),
        ),
        flagged = listOf(FlaggedSource(source("Film.2024.1080p.exe", "b", hash = 4), "suspicious-extension:exe")),
    )

    private fun SourceSwitch.of(playing: String? = null, languages: List<String> = emptyList(), services: Boolean = false) =
        list(found, playing, languages = languages, services = services, sort = SourceSort.default)

    private fun names(l: SourceSwitch.Listing): String = l.rows.joinToString("") { it.source.stream.title!!.takeLast(1) }

    @Test fun countsAndHidesWhatAsked() {
        val s = SourceSwitch()
        val all = s.of(languages = listOf("English"), services = true)
        assertEquals("ABCD", names(all))
        assertEquals(listOf(SourceSwitch.Quality.k4, SourceSwitch.Quality.p1080, SourceSwitch.Quality.sd, SourceSwitch.Quality.cam), all.qualities.map { it.quality })
        assertEquals(listOf(SourceTable.Option("Remux", 1), SourceTable.Option("WEB-DL", 2), SourceTable.Option("CAM", 1)), all.formats)
        assertEquals(listOf("B", "A", "Watchhub"), all.addons.map { it.name })
        assertEquals(listOf(5, 2, 1, 1), listOf(all.total, all.uncached, all.otherLanguages, all.flagged))
        assertEquals(0, s.active("both"))
        assertEquals(1, s.active("p2p"))

        val cached = SourceSwitch(cachedOnly = true)
        assertEquals("AB", names(cached.of(services = true)))
        assertEquals("ABCD", names(cached.of()))
        val mine = SourceSwitch(languagesOnly = true)
        assertEquals("ACD", names(mine.of(languages = listOf("English"), services = true)))
        assertEquals(1, mine.active(null))
    }

    @Test fun whatPlaysStandsFirstWhateverIsChosen() {
        val l = SourceSwitch(quality = SourceSwitch.Quality.k4).of(playing = "https://x/1.mkv")
        assertEquals("BA", names(l))
        assertEquals(listOf(true, false), l.rows.map { it.isPlaying })
    }

    @Test fun flaggedComeLastWithTheirReason() {
        val l = SourceSwitch(showsFlagged = true).of()
        assertEquals("suspicious-extension:exe", l.rows.last().reason)
        assertTrue(l.rows.dropLast(1).all { it.reason == null })
    }

    @Test fun aChoiceThatNamesNothingIsLetGo() {
        val l = SourceSwitch(quality = SourceSwitch.Quality.telesync, format = "HDTV", addon = "https://gone").of()
        assertEquals("ABCD", names(l))
        assertEquals(SourceSwitch(), l.choices)
        // Before anything came nothing is let go.
        val early = SourceSwitch(quality = SourceSwitch.Quality.telesync)
        assertEquals(early, early.list(FoundSources(), null, languages = emptyList(), services = false, sort = SourceSort.default).choices)
        // The shop is only there when it is asked for.
        assertEquals(1, SourceSwitch(addon = "https://watchhub").of().rows.size)
    }

    @Test fun groupsByAddon() {
        val g = SourceSwitch.groups(found.all)
        assertEquals(listOf("B", "A", "Watchhub"), g.map { it.name })
        assertEquals(listOf(1, 1, 1), g.map { it.instant })
        assertEquals(3, g[0].rows.size)
    }

    @Test fun marksLanguages() {
        assertEquals("🇩🇪", LanguageMark.flag("German"))
        assertNull(LanguageMark.flag("Multi"))
        assertEquals("EN, JA, DE", LanguageMark.short(listOf("English", "Japanese", "jp", "German")))
    }
}
