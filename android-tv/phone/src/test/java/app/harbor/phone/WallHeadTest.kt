package app.harbor.phone

import app.harbor.phone.pages.lists.wallHead
import app.harbor.tv.Meta
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class WallHeadTest {
    private fun films(n: Int) = (1..n).map { Meta(id = "$it", type = "movie", name = "$it") }

    @Test fun theFirstGoesLargeOnlyWithPostersToFollow() {
        assertNull(wallHead(films(3)).first)
        assertEquals(3, wallHead(films(3)).second.size)
        assertEquals("1", wallHead(films(4)).first?.id)
        assertEquals(listOf("2", "3", "4"), wallHead(films(4)).second.map { it.id })
    }
}
