package app.harbor.core.library

import app.harbor.tv.Meta
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class SearchRulesTest {
    private fun meta(name: String, year: String? = null, id: String = name) = Meta(id = id, type = "movie", name = name, releaseInfo = year)

    @Test fun aMusicVideoIsNotTheFilmOfItsName() {
        assertFalse(isAnimeTwin(meta("Dune", "2021"), listOf(AnimeHit(meta("DUNE", "2021"), "MUSIC"))))
        assertTrue(isAnimeTwin(meta("Frieren", "2023"), listOf(AnimeHit(meta("Frieren", "2024"), "TV"))))
    }

    @Test fun oneTitleUnderTwoIdsShowsOnce() {
        val out = dedupeByTitle(listOf(meta("Dune", "2021", "a"), meta("Dune", "2021", "b"), meta("Dune", "1984", "c")))
        assertEquals(listOf("a", "c"), out.map { it.id })
    }

    @Test fun aSlipOfTheKeysIsClose() {
        assertTrue(nameClose("Nolan", "nolam"))
        assertFalse(nameClose("Nolan", "spielberg"))
    }
}
