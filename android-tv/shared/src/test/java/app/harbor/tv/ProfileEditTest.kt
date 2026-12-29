package app.harbor.tv

import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class ProfileEditTest {
    private val roster = Parser.parseToJsonElement(
        """{"profiles":[""" +
            """{"syncId":"main","name":"Mum","avatar":null,"color":"#7dd3fc","isPrimary":true,"kid":null,"hideContent":{"adult":true},"lockedTabs":null,"settingsLinked":true,"createdAt":1,"updatedAt":1,"deletedAt":null,"future":"kept"},""" +
            """{"syncId":"rosa","name":"Rosa","avatar":"/avatars/harbor_cat_01.webp","color":"#60a5fa","isPrimary":false,"kid":{"age":9,"curfewMinutes":null},"shareStremioWith":"main","settingsLinked":true,"createdAt":2,"updatedAt":2,"deletedAt":null}""" +
            """],"v":3}""",
    ).jsonObject

    private fun profile(v: JsonObject, id: String) =
        v["profiles"]!!.jsonArray.first { it.jsonObject["syncId"]!!.jsonPrimitive.content == id }.jsonObject

    private fun str(o: JsonObject, k: String) = o[k]?.jsonPrimitive?.content

    @Test fun addRenameRemove() {
        val added = addProfile(roster, "s_new", "Dev", "#a78bfa", null, now = 50)!!
        val dev = profile(added, "s_new")
        assertEquals("Dev", str(dev, "name"))
        assertEquals("#a78bfa", str(dev, "color"))
        assertEquals("false", str(dev, "isPrimary"))
        // As the Mac makes one: it uses the primary's Stremio login until it signs in to its own.
        assertEquals("main", str(dev, "shareStremioWith"))
        assertEquals(JsonNull, dev["kid"])
        assertEquals(JsonNull, dev["deletedAt"])
        assertEquals("50", str(dev, "createdAt"))
        assertEquals("50", str(dev, "updatedAt"))
        // Everything else as it was.
        assertEquals(roster["v"], added["v"])
        assertEquals(profile(roster, "main"), profile(added, "main"))
        assertEquals(profile(roster, "rosa"), profile(added, "rosa"))

        val renamed = renameProfile(added, "rosa", "  Rosa B  ", now = 60)!!
        val rosa = profile(renamed, "rosa")
        assertEquals("Rosa B", str(rosa, "name"))
        assertEquals("60", str(rosa, "updatedAt"))
        assertEquals("/avatars/harbor_cat_01.webp", str(rosa, "avatar"))
        assertEquals(profile(roster, "rosa")["kid"], rosa["kid"])

        val coloured = setProfileColour(renamed, "rosa", "#fb923c", now = 61)!!
        assertEquals("#fb923c", str(profile(coloured, "rosa"), "color"))
        // A colour takes the picture's place.
        assertEquals(JsonNull, profile(coloured, "rosa")["avatar"])
        val pictured = setProfilePicture(coloured, "rosa", "/avatars/harbor_space_01.webp", now = 62)!!
        assertEquals("/avatars/harbor_space_01.webp", str(profile(pictured, "rosa"), "avatar"))

        val limited = setDailyLimit(pictured, "rosa", 90, now = 63)!!
        val kid = profile(limited, "rosa")["kid"]!!.jsonObject
        assertEquals("90", str(kid, "curfewMinutes"))
        assertEquals("9", str(kid, "age"))
        val grown = setKid(limited, "rosa", false, now = 64)!!
        assertEquals(JsonNull, profile(grown, "rosa")["kid"])
        val kidAgain = setKid(grown, "rosa", true, now = 65)!!
        assertEquals("7", str(profile(kidAgain, "rosa")["kid"]!!.jsonObject, "age"))

        val removed = removeProfile(kidAgain, "rosa", active = "main", heir = null, now = 70)!!
        // A removal stays on the roster as a tombstone, so a third device doesn't send it back.
        assertEquals("70", str(profile(removed, "rosa"), "deletedAt"))
        assertEquals("70", str(profile(removed, "rosa"), "updatedAt"))
        assertTrue(parseRoster(removed).none { it.syncId == "rosa" })
        assertEquals(listOf("main", "s_new"), parseRoster(removed).map { it.syncId })
        assertEquals("kept", str(profile(removed, "main"), "future"))
        assertEquals(roster["v"], removed["v"])
    }

    @Test fun firstProfileIsThePrimary() {
        val empty = Parser.parseToJsonElement("{}").jsonObject
        val first = addProfile(empty, "s_1", "Sam", "#7dd3fc", null, now = 5)!!
        val sam = profile(first, "s_1")
        assertEquals("true", str(sam, "isPrimary"))
        assertNull(sam["shareStremioWith"])
    }

    @Test fun neverRemovesPrimaryOrActive() {
        assertNull(removeProfile(roster, "main", active = "rosa", heir = null, now = 9))
        assertNull(removeProfile(roster, "rosa", active = "rosa", heir = null, now = 9))
        assertNull(removeProfile(roster, "gone", active = "main", heir = null, now = 9))
        // A primary is never a kid profile, as on the Mac.
        assertNull(setKid(roster, "main", true, now = 9))
        assertNotNull(removeProfile(roster, "rosa", active = "main", heir = null, now = 9))
    }

    @Test fun aBlankNameChangesNothing() {
        assertNull(renameProfile(roster, "rosa", "   ", now = 9))
        assertNull(addProfile(roster, "s_x", " ", "#7dd3fc", null, now = 9))
    }

    // Rosa is the primary now, still on the Stremio login Mum holds.
    private val handedOn = Parser.parseToJsonElement(
        """{"profiles":[""" +
            """{"syncId":"main","name":"Mum","color":"#7dd3fc","isPrimary":false,"kid":null,"createdAt":1,"updatedAt":1,"deletedAt":null},""" +
            """{"syncId":"rosa","name":"Rosa","color":"#60a5fa","isPrimary":true,"kid":null,"shareStremioWith":"main","createdAt":2,"updatedAt":2,"deletedAt":null},""" +
            """{"syncId":"nora","name":"Nora","color":"#60a5fa","isPrimary":false,"kid":{"age":7},"shareStremioWith":"main","createdAt":3,"updatedAt":3,"deletedAt":null}""" +
            """]}""",
    ).jsonObject

    @Test fun theLoginStaysWithItsHolderWhenThePrimaryChanges() {
        val list = parseRoster(handedOn)
        assertEquals("main", loginHolder(list, "rosa"))
        assertEquals("main", loginHolder(list, "main"))
        // A new profile goes straight to the holder, not through the primary.
        assertEquals("main", str(profile(addProfile(handedOn, "s_new", "Dev", "#a78bfa", null, now = 9)!!, "s_new"), "shareStremioWith"))
        val circle = list.map { if (it.syncId == "main") it.copy(shareWith = "rosa") else it }
        assertEquals("rosa", loginHolder(circle, "nora"))
    }

    @Test fun removingTheHolderPassesTheLoginOn() {
        assertEquals("rosa", loginHeir(parseRoster(handedOn), "main"))
        assertNull(loginHeir(parseRoster(handedOn), "nora"))
        val next = removeProfile(handedOn, "main", active = "rosa", heir = "rosa", now = 80)!!
        assertEquals(listOf("rosa", "nora"), parseRoster(next).map { it.syncId })
        assertEquals(JsonNull, profile(next, "rosa")["shareStremioWith"])
        assertEquals("rosa", str(profile(next, "nora"), "shareStremioWith"))
        assertEquals("80", str(profile(next, "nora"), "updatedAt"))
        // The roster changed under the TV: whoever was given the login isn't who takes it over.
        assertNull(removeProfile(handedOn, "main", active = "rosa", heir = "nora", now = 80))
        assertNull(removeProfile(handedOn, "main", active = "rosa", heir = null, now = 80))
    }

    @Test fun aRemovedProfilesPreferencesAreFoundWhereverItsIdIs() {
        val gone = removedProfiles(Parser.parseToJsonElement("""{"profiles":[{"syncId":"s_a","deletedAt":5},{"syncId":"s_b","deletedAt":null},{"syncId":"s_c"}]}"""))
        assertEquals(setOf("s_a"), gone)
        listOf("sharedPin.s_a", "pinTries.own.s_a", "speed.s_a.tt1", "recentSearches/s_a", "tracker.trakt.s_a").forEach { assertTrue(it, keptFor(it, gone)) }
        listOf("sharedPin.s_ab", "lastProfile", "speed.s_b.tt1").forEach { assertFalse(it, keptFor(it, gone)) }
    }
}
