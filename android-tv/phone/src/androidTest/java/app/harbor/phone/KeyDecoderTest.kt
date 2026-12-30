package app.harbor.phone

import android.graphics.BitmapFactory
import android.media.MediaCodecList
import android.media.MediaFormat
import android.util.Log
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import app.harbor.core.playback.FilmBytes
import app.harbor.core.playback.FilmIndex
import app.harbor.phone.player.KeyDecoder
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test
import org.junit.runner.RunWith
import kotlin.math.min

/** Key pictures by the phone's own decoders. The films are four seconds each of red, black, blue, yellow and white, a key picture every two. */
@RunWith(AndroidJUnit4::class)
class KeyDecoderTest {
    private val assets = InstrumentationRegistry.getInstrumentation().context.assets

    private class Whole(val all: ByteArray) : FilmBytes {
        override suspend fun read(from: Long, count: Int): ByteArray = if (from !in all.indices) ByteArray(0) else all.copyOfRange(from.toInt(), min(all.size.toLong(), from + count).toInt())
    }

    private fun shows(name: String, mime: String, deep: Boolean): Unit = runBlocking {
        val file = Whole(assets.open(name).use { it.readBytes() }); val index = FilmIndex.read(file)
        val used = ArrayList<String>()
        val can = KeyDecoder.decoders(mime, deep, index.width, index.height)
        Log.i("KeyDecoderTest", "$name: ${can.map { it.name }}")
        assumeTrue("no decoder for $name here", can.isNotEmpty())
        val decoder = KeyDecoder(index) { used += it }
        try {
            val began = System.nanoTime()
            for ((i, wanted) in listOf(0 to "100", 4 to "001", 6 to "110", 9 to "111", 1 to "100")) {
                val p = decoder.picture(index.picture(i, file, 4096), i == 0)
                val b = BitmapFactory.decodeByteArray(p.jpeg, 0, p.jpeg.size)
                assertEquals("$name $i", 480 to 200, b.width to b.height)
                val dot = b.getPixel(240, 100); val c = listOf(dot shr 16 and 255, dot shr 8 and 255, dot and 255)
                assertEquals("$name $i $c $used", wanted, c.joinToString("") { if (it > 100) "1" else "0" })
                // The strong colours are strong, and white isn't grey.
                assertTrue("$name $i $c", c.all { it > 200 || it < 60 })
                assertFalse("$name $i", p.dark)
            }
            assertTrue("$name", decoder.picture(index.picture(3, file, 4096), false).dark)
            Log.i("KeyDecoderTest", "$name: $used, ${(System.nanoTime() - began) / 6_000_000} ms each")
        } finally { decoder.close() }
    }

    @Test fun h264() = shows("film.mkv", MediaFormat.MIMETYPE_VIDEO_AVC, false)
    @Test fun h264InMp4() = shows("film.mp4", MediaFormat.MIMETYPE_VIDEO_AVC, false)
    /** Key pictures that later ones reach behind. */
    @Test fun h264Open() = shows("open.mp4", MediaFormat.MIMETYPE_VIDEO_AVC, false)
    @Test fun hevc() = shows("hevc.mp4", MediaFormat.MIMETYPE_VIDEO_HEVC, false)
    @Test fun hevcTenBits() = shows("high.mkv", MediaFormat.MIMETYPE_VIDEO_HEVC, true)
    @Test fun hevcHighRange() = shows("pq.mkv", MediaFormat.MIMETYPE_VIDEO_HEVC, true)
    @Test fun av1HighRange() = shows("pq-av1.mkv", MediaFormat.MIMETYPE_VIDEO_AV1, true)
    @Test fun av1() = shows("av1-10.mkv", MediaFormat.MIMETYPE_VIDEO_AV1, true)
    @Test fun vp9() = shows("vp9.mkv", MediaFormat.MIMETYPE_VIDEO_VP9, false)
    @Test fun vp9TenBits() = shows("vp9-10.mp4", MediaFormat.MIMETYPE_VIDEO_VP9, true)

    /** A shape the file tells as "12 by 5" is one, and not twelve dots. */
    @Test fun shape(): Unit = runBlocking {
        assumeTrue("no decoder here", KeyDecoder.decoders(MediaFormat.MIMETYPE_VIDEO_AVC, false, 480, 200).isNotEmpty())
        val file = Whole(assets.open("shape.mkv").use { it.readBytes() }); val index = FilmIndex.read(file); val decoder = KeyDecoder(index)
        val p = decoder.picture(index.picture(0, file, 4096), true); decoder.close()
        BitmapFactory.decodeByteArray(p.jpeg, 0, p.jpeg.size).let { assertEquals(480 to 200, it.width to it.height) }
    }

    /** What this phone has, for the log. */
    @Test fun lists() {
        for (i in MediaCodecList(MediaCodecList.REGULAR_CODECS).codecInfos) if (!i.isEncoder) for (t in i.supportedTypes) if (t.startsWith("video/")) {
            val c = i.getCapabilitiesForType(t)
            Log.i("KeyDecoderTest", "${i.name} $t up to ${c.videoCapabilities?.supportedWidths} by ${c.videoCapabilities?.supportedHeights}, ${c.maxSupportedInstances} at once, P010 ${54 in c.colorFormats}, profiles ${c.profileLevels.map { it.profile }.distinct()}")
        }
    }
}
