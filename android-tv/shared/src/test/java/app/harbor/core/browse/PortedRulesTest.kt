package app.harbor.core.browse

import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class PortedRulesTest {
    @Test fun servicesTickedFromTheStartUntilSettingsSayOtherwise() {
        val ticked = StreamingService.ticked(JsonObject(mapOf("netflix" to JsonPrimitive(false), "tubi" to JsonPrimitive(true)))).map { it.key }
        assertTrue("netflix" !in ticked && "tubi" in ticked && "hulu" in ticked)
    }

    @Test fun sagaNames() {
        assertEquals("Alien", Sagas.plain("Alien Collection"))
        assertTrue(Sagas.sameSaga("The Dark Knight Trilogy", "Dark Knight"))
    }

    @Test fun awardNames() {
        assertEquals("journey s end", Awards.plain("Journey’s End"))
        assertEquals(listOf("Joel Coen", "Ethan Coen"), Awards.names("Joel Coen & Ethan Coen"))
        assertEquals("Haikyu!!", Awards.withoutNumber("Haikyu!! 2"))
        assertEquals("Kaiju No. 8", Awards.withoutNumber("Kaiju No. 8"))
    }

    @Test fun seasonsAreLeftOff() {
        assertEquals("Bleach", animeFranchiseName("Bleach Season 2"))
    }

    @Test fun reviewWords() {
        val words = CriticWords("<i>Jane Doe</i> is **great**, \"says Doe\"", listOf(CriticWords.Person(7, "Jane Doe")))
        assertEquals(listOf(7), words.named)
        assertTrue(words.parts.first().slanted)
    }

    @Test fun fixedListsArePaged() {
        assertEquals("Casablanca", BlackAndWhite.films.page(1).first().name)
        assertEquals(24, AwardWinners.films.page(1).size)
        assertTrue(AwardWinners.films.page(99).isEmpty())
    }

    @Test fun shortPeriodsHaveNoDecades() {
        assertEquals(emptyList<Int>(), AroundFacts().decades(2026))
        assertNull(PersonWords.shortBio("  "))
    }
}
