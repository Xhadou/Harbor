package app.harbor.tv

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class LastSourceTest {
    private fun stream(url: String?, addon: String = "torrentio", group: String? = null) = Stream("1080p", "file", url, null, addon, group)

    @Test fun `the same link carries on`() {
        val list = listOf(stream("a"), stream("b"))
        assertEquals("b", resumePick(list, LastSource("tt1", "b", "torrentio", null))?.url)
    }

    @Test fun `the same link wins over the same release`() {
        val list = listOf(stream("a", group = "g"), stream("b"))
        assertEquals("b", resumePick(list, LastSource("tt1", "b", "torrentio", "g"))?.url)
    }

    @Test fun `the next episode keeps to the release`() {
        val list = listOf(stream("x", group = "4k"), stream("y", group = "1080"))
        assertEquals("y", resumePick(list, LastSource("tt1:1:1", "old", "torrentio", "1080"))?.url)
    }

    @Test fun `another addon's release with the same name is not the same`() {
        val list = listOf(stream("x", addon = "other", group = "1080"))
        assertNull(resumePick(list, LastSource("tt1:1:1", "old", "torrentio", "1080")))
    }

    @Test fun `a source no longer offered leaves the choice to the list`() {
        assertNull(resumePick(listOf(stream("a"), stream("b")), LastSource("tt1", "gone", "torrentio", null)))
    }

    @Test fun `a stream that cannot play is never picked`() {
        assertNull(resumePick(listOf(stream(null, group = "g")), LastSource("tt1", "gone", "torrentio", "g")))
    }

    @Test fun `nothing remembered, nothing picked`() {
        assertNull(resumePick(listOf(stream("a")), null))
    }
}
