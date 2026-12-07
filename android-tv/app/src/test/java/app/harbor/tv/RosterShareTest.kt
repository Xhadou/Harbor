package app.harbor.tv

import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class RosterShareTest {
    private val roster = Parser.parseToJsonElement(
        """{"profiles":[{"syncId":"main","name":"Mum","isPrimary":true,"updatedAt":1},""" +
            """{"syncId":"kid","name":"Tiya","shareStremioWith":"main","kid":null,"updatedAt":2}],"v":3}""",
    ).jsonObject

    private fun profile(v: JsonObject, id: String) = v["profiles"]!!.jsonArray.first { it.jsonObject["syncId"]!!.jsonPrimitive.content == id }.jsonObject

    @Test fun ownLoginChangesOnlyThatProfile() {
        val next = withShare(roster, "kid", null, 99)!!
        val kid = profile(next, "kid")
        assertEquals(JsonNull, kid["shareStremioWith"])
        assertEquals(99L, kid["updatedAt"]!!.jsonPrimitive.content.toLong())
        assertEquals("Tiya", kid["name"]!!.jsonPrimitive.content)
        assertEquals(profile(roster, "main"), profile(next, "main"))
        assertEquals(roster["v"], next["v"])
    }

    @Test fun sharingNamesThePrimary() {
        val next = withShare(withShare(roster, "kid", null, 5)!!, "kid", "main", 6)!!
        assertEquals("main", profile(next, "kid")["shareStremioWith"]!!.jsonPrimitive.content)
    }

    @Test fun aMissingProfileChangesNothing() {
        assertNull(withShare(roster, "gone", null, 1))
    }
}
