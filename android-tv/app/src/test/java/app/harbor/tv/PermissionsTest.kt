package app.harbor.tv

import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class PermissionsTest {
    private val primary = TvProfile("main", "Mum", null, "#7dd3fc", isPrimary = true)
    private val sharing = TvProfile("dev", "Dev", null, "#60a5fa", isPrimary = false, shareWith = "main")
    private val ownLogin = TvProfile("ana", "Ana", null, "#a78bfa", isPrimary = false)
    private val kid = TvProfile("rosa", "Rosa", null, "#f472b6", isPrimary = false, shareWith = "main", kid = true)

    @Test fun secondaryHidesManagement() {
        val p = SecondaryPrivileges.Default
        for (c in listOf(Capability.AddProfiles, Capability.HarborAccount, Capability.StremioAccount, Capability.SignOutStremio, Capability.OtherProfiles, Capability.Permissions)) {
            assertFalse("$c", Permissions.allows(sharing, p, c))
        }
        // Its own profile is always its own to change.
        assertTrue(Permissions.allows(sharing, p, Capability.OwnProfile))
        // Addons that belong to the primary's Stremio login are the primary's.
        assertFalse(Permissions.topicShown(sharing, p, SettingsTopic.Addons))
        assertTrue(Permissions.topicShown(ownLogin, p, SettingsTopic.Addons))
        assertTrue(Permissions.topicShown(sharing, p, SettingsTopic.Account))
        assertTrue(Permissions.topicShown(sharing, p, SettingsTopic.Playback))

        // What the primary allows, it may.
        val allowed = p.with("canAddProfiles", true).with("canViewHarborAccount", true).with("canViewProviderAccount", true)
        assertTrue(Permissions.allows(sharing, allowed, Capability.AddProfiles))
        assertTrue(Permissions.allows(sharing, allowed, Capability.HarborAccount))
        assertTrue(Permissions.topicShown(sharing, allowed, SettingsTopic.Addons))
        // Some things stay the primary's whatever is allowed.
        assertFalse(Permissions.allows(sharing, allowed, Capability.Permissions))
        assertFalse(Permissions.allows(sharing, allowed, Capability.OtherProfiles))
        assertFalse(Permissions.allows(sharing, allowed, Capability.DeleteAccount))

        // A kid profile has no Settings at all.
        val all = SecondaryPrivileges(SecondaryPrivileges.FIELDS.associateWith { true })
        SettingsTopic.entries.forEach { assertFalse("$it", Permissions.topicShown(kid, all, it)) }
        Capability.entries.forEach { assertFalse("$it", Permissions.allows(kid, all, it)) }
    }

    @Test fun primarySeesAll() {
        val p = SecondaryPrivileges.Default
        Capability.entries.forEach { assertTrue("$it", Permissions.allows(primary, p, it)) }
        SettingsTopic.entries.forEach { assertTrue("$it", Permissions.topicShown(primary, p, it)) }
        // A TV without Harbor profiles has one person on it, who sees everything.
        Capability.entries.forEach { assertTrue("$it", Permissions.allows(null, p, it)) }
    }

    @Test fun defaultsMatchMac() {
        // src/lib/settings/types.ts SecondaryProfilePrivileges, src/lib/settings/defaults.ts DEFAULT_SECONDARY_PRIVILEGES.
        assertEquals(
            listOf("canAddProfiles", "canManageStartup", "canViewAccountProvider", "canViewHarborAccount", "canViewProviderAccount", "canSignOutRoot"),
            SecondaryPrivileges.FIELDS,
        )
        assertEquals("secondaryPrivileges", SecondaryPrivileges.SETTING)
        SecondaryPrivileges.FIELDS.forEach { assertFalse(it, SecondaryPrivileges.Default[it]) }
        assertEquals(SecondaryPrivileges.Default, SecondaryPrivileges.from(null))

        // As getSecondaryPrivileges: the stored fields over the defaults; a wrong type is a default.
        val doc = Parser.parseToJsonElement(
            """{"theme":"dark","secondaryPrivileges":{"canAddProfiles":true,"canSignOutRoot":"yes","later":true}}""",
        ).jsonObject
        val read = SecondaryPrivileges.from(doc)
        assertTrue(read["canAddProfiles"])
        assertFalse(read["canSignOutRoot"])
        assertFalse(read["canViewHarborAccount"])

        // Written back whole, with every field, and what this build doesn't know kept.
        val written = read.with("canViewHarborAccount", true).toJson(doc["secondaryPrivileges"] as JsonObject)
        assertEquals("true", written["canViewHarborAccount"]!!.jsonPrimitive.content)
        assertEquals("true", written["canAddProfiles"]!!.jsonPrimitive.content)
        assertEquals("false", written["canManageStartup"]!!.jsonPrimitive.content)
        assertEquals("true", written["later"]!!.jsonPrimitive.content)
    }
}
