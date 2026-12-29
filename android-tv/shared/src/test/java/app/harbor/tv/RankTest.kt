package app.harbor.tv

import org.junit.Assert.assertEquals
import org.junit.Test

class RankTest {
    private val tv = DeviceProfile(
        tier = Tier.LITE, ramMb = 1800, cores = 4, sdk = 28, glEs = 3, displayHeight = 1080, refreshHz = 60,
        maxVideoHeight = 2160, hevc = true, hevc10 = true, av1 = false, dolbyVision = false,
        displayHdr10 = false, displayDolbyVision = false, passthroughEac3 = false, passthroughAc3 = false,
        passthroughDts = false, passthroughTrueHd = false,
    )

    private fun stream(name: String, url: String? = "u") = Stream(name, "", url, null, "a")

    @Test fun playableFirstThenBestForThisTvAndTiesKeepTheirOrder() {
        val list = listOf(
            stream("720p one"), stream("1080p torrent", url = null), stream("2160p"),
            stream("1080p first"), stream("720p two"), stream("1080p second"),
        )
        assertEquals(
            listOf("1080p first", "1080p second", "720p one", "720p two", "2160p", "1080p torrent"),
            ranked(list, tv).map { it.name },
        )
    }
}
