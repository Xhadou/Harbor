package app.harbor.tv

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class UpdatesTest {
    private val channel = ReleaseChannel(Regex("^tv-v(\\d+)\\.(\\d+)\\.(\\d+)$"), Regex("harbor-tv-.*\\.apk"), "harbor-tv-", "")
    private fun release(tag: String, file: String) =
        """{"tag_name":"$tag","body":"## New\n- **One**","assets":[{"name":"$file","browser_download_url":"https://x/$file","size":5}]}"""

    @Test fun aLongListIsAskedFor() = assertTrue(Updates.API.endsWith("per_page=100"))

    @Test fun ourReleaseIsFoundUnderManyOfTheOtherApps() {
        val others = (0 until 60).map { release("android-v1.0.$it", "harbor-android-v1.0.$it.apk") }
        val list = "[" + (others + release("tv-v0.12.0", "harbor-tv-0.12.0.apk") + release("tv-v0.11.1", "harbor-tv-0.11.1.apk")).joinToString(",") + "]"
        val got = Updates.newest(channel, "0.11.0", list)
        assertEquals(TvRelease("0.12.0", listOf("One"), "https://x/harbor-tv-0.12.0.apk", 5), got)
        assertNull(Updates.newest(channel, "0.12.0", list))
    }
}
