package app.harbor.phone

import app.harbor.core.base.tr
import app.harbor.phone.pages.settings.SettingsCatalog
import app.harbor.phone.pages.settings.SettingsFacts
import app.harbor.phone.pages.settings.SettingsHub
import app.harbor.tv.PhoneSettings
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Test

class SettingsHubTest {
    private var document = JsonObject(emptyMap())
    private val settings = PhoneSettings({ document }, { JsonObject(emptyMap()) }) { changes ->
        document = JsonObject(document + changes.mapValues { it.value ?: JsonNull })
    }
    private val facts = object : SettingsFacts {}
    private fun now(id: String, username: String? = "Alex") = SettingsHub.now(id, settings, facts, username, "1.3.2")

    @Test fun groups() {
        assertEquals(
            listOf(listOf("playback", "subtitles", "languages", "home", "titles"), listOf("harbor", "stremio", "sources", "metadata"), listOf("storage", "usage", "advanced", "about")),
            SettingsHub.groups(stremio = true).map { it.ids },
        )
        assertEquals(listOf("harbor", "sources", "metadata"), SettingsHub.groups(stremio = false)[1].ids)
        assertEquals(listOf("profiles", "addons", "trackers"), SettingsHub.shortcuts)
    }

    /** Every page of the first list is still a tile or a shortcut. */
    @Test fun nothingIsLeftOut() {
        val catalog = SettingsCatalog(settings, facts)
        (SettingsHub.shortcuts + SettingsHub.groups(true).flatMap { it.ids }).forEach { assertNotNull(it, catalog.page(it)) }
    }

    @Test fun rowsPairUp() {
        val watching = listOf("playback", "subtitles", "languages", "home", "titles")
        assertEquals(listOf(listOf("playback"), listOf("subtitles", "languages"), listOf("home", "titles")), SettingsHub.rows(watching, 2))
        assertEquals(listOf(listOf("playback"), listOf("subtitles", "languages", "home", "titles")), SettingsHub.rows(watching, 4))
        assertEquals(listOf(listOf("harbor"), listOf("sources")), SettingsHub.rows(listOf("harbor", "sources"), 1))
        assertEquals(2, SettingsHub.columns(390, false))
        assertEquals(4, SettingsHub.columns(820, false))
        assertEquals(1, SettingsHub.columns(820, true))
    }

    @Test fun aTileSaysWhatIsChosen() {
        settings.instantPlay.set(true)
        assertEquals(tr("Instant"), now("playback"))
        settings.instantPlay.set(false)
        assertEquals(tr("Pick a source"), now("playback"))
        settings.subtitlesOffByDefault.set(true)
        assertEquals(tr("Off"), now("subtitles"))
        settings.subtitlesOffByDefault.set(false)
        settings.preferredSubLangs.set(emptyList())
        assertNull(now("subtitles"))
        settings.streamSort.set("addon")
        assertEquals(tr("Addon order"), now("sources"))
        assertEquals("\u200E@alex", now("harbor"))
        assertNull(now("harbor", username = null))
        assertEquals("1.3.2", now("about"))
        assertNull(now("advanced"))
    }
}
