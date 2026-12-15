package app.harbor.tv

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class SettingsNavTest {
    @Test fun openPushesAndUpPops() {
        val nav = SettingsNav()
        nav.enter()
        nav.open(SettingsStep("profiles", "Profiles"))
        nav.open(SettingsStep("profile:a", "Riya"))
        assertEquals(listOf("profiles", "profile:a"), nav.path.map { it.key })
        assertTrue(nav.up())
        assertTrue(nav.up())
        assertTrue(nav.path.isEmpty())
        assertTrue(nav.inPage)
        // The topic's own page, then the topics.
        assertTrue(nav.up())
        assertFalse(nav.inPage)
        assertFalse(nav.up())
    }

    @Test fun upReturnsToOpener() {
        val nav = SettingsNav()
        nav.enter()
        nav.open(SettingsStep("profiles", "Profiles"), from = "Profiles")
        nav.open(SettingsStep("profile:a", "Riya"), from = "profile-a")
        nav.up()
        assertEquals("profile-a", nav.returnKey())
        nav.up()
        assertEquals("Profiles", nav.returnKey())
        // Opening again starts from the page's first row, not the row last returned to.
        nav.open(SettingsStep("profiles", "Profiles"), from = "Profiles")
        assertNull(nav.returnKey())
    }

    @Test fun topicChangeClearsPath() {
        val nav = SettingsNav()
        nav.enter()
        nav.open(SettingsStep("profiles", "Profiles"))
        nav.choose(SettingsTopic.Playback)
        assertEquals(SettingsTopic.Playback, nav.topic)
        assertTrue(nav.path.isEmpty())
        assertFalse(nav.inPage)
        assertEquals("Playback", nav.pageId())
    }

    @Test fun sameTopicKeepsPath() {
        val nav = SettingsNav()
        nav.enter()
        nav.open(SettingsStep("profiles", "Profiles"))
        nav.choose(SettingsTopic.Account)
        assertEquals("Account/profiles", nav.pageId())
    }
}
