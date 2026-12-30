package app.harbor.core.browse

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class AddonCollectionsTest {
    @Test fun aCollectionIsToldByTheWordAndItsMembersByTheirIds() {
        assertTrue(AddonCollections.isOne("movie", "tmdb.collections", "Films"))
        assertFalse(AddonCollections.isOne("movie", "recollections", "Films"))
        assertEquals("series", AddonCollections.type("tmdb:tv:1", "movie"))
        assertEquals("movie", AddonCollections.type("tt1", "movie"))
        assertTrue(AdultText.matches("P0rn films"))
        assertFalse(AdultText.matches("Sussex"))
    }
}
