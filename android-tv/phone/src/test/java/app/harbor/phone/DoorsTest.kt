package app.harbor.phone

import app.harbor.phone.pages.discover.doors
import app.harbor.phone.pages.discover.seeAllOf
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class DoorsTest {
    @Test fun moviesStandsTallBesideShowsAndAnime() {
        assertEquals(listOf(listOf("movies"), listOf("shows", "anime"), listOf("collections")), doors(listOf("movies", "shows", "anime", "collections")))
    }

    @Test fun aMissingDoorLeavesNoHole() {
        assertEquals(listOf(listOf("shows"), listOf("anime"), listOf("collections")), doors(listOf("shows", "anime", "collections")))
        assertEquals(listOf(listOf("movies")), doors(listOf("movies")))
        assertEquals(emptyList<List<String>>(), doors(emptyList()))
    }

    @Test fun seeAllStandsUnderTheFirstUnnumberedRowWithMore() {
        assertEquals("c", seeAllOf(listOf(Triple("ten", true, true), Triple("b", false, false), Triple("c", false, true))))
        assertNull(seeAllOf(listOf(Triple("ten", true, true))))
    }
}
