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

    private fun marks(list: List<Stream>, last: LastSource?, video: String) = list.map { lastPlayedMark(it, list, last, video) }

    @Test fun `the source last played says so`() {
        val list = listOf(stream("a", group = "g"), stream("b", group = "h"))
        assertEquals(listOf(null, "LAST PLAYED"), marks(list, LastSource("tt1", "b", "torrentio", "h"), "tt1"))
        // Its link has changed since: the same release of the same video is still it.
        assertEquals(listOf("LAST PLAYED", null), marks(list, LastSource("tt1", "old", "torrentio", "g"), "tt1"))
    }

    @Test fun `another episode marks the release, once`() {
        val list = listOf(stream("a", group = "g"), stream("b", group = "g"))
        assertEquals(listOf("SAME RELEASE AS LAST TIME", null), marks(list, LastSource("tt1:1:1", "old", "torrentio", "g"), "tt1:1:2"))
    }

    @Test fun `nothing remembered, nothing marked`() {
        assertEquals(listOf(null, null), marks(listOf(stream("a"), stream("b")), null, "tt1"))
    }
}
