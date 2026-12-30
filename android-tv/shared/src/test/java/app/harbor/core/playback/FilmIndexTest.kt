package app.harbor.core.playback

import app.harbor.core.playback.FilmIndex.Failure
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test
import java.io.ByteArrayOutputStream
import java.io.File
import java.nio.ByteBuffer
import kotlin.math.min
import kotlin.random.Random

/** The Mac's little films: four seconds each of red, black, blue, yellow and white, a key picture every two. */
internal object Films {
    private val mac = File("../../macos/Harbor/Tests/HarborKitTests/Fixtures/Films")
    private val own = File("../phone/src/androidTest/assets")
    fun bytes(name: String): ByteArray = (mac.resolve(name).takeIf { it.exists() } ?: own.resolve(name)).readBytes()
    fun index(name: String) = runBlocking { FilmIndex.read(Bytes(bytes(name))) }
}

/** A file that lies in memory, and what was asked of it. */
internal class Bytes(val all: ByteArray) : FilmBytes {
    var read = 0L
    var times = 0
    var most = 0
    override suspend fun read(from: Long, count: Int): ByteArray {
        synchronized(this) { times++; most = maxOf(most, count) }
        if (from < 0 || from >= all.size || count <= 0) return ByteArray(0)
        return all.copyOfRange(from.toInt(), min(all.size.toLong(), from + count).toInt()).also { synchronized(this) { read += it.size } }
    }
}

class FilmIndexTest {
    @Test fun theIndexKnowsEveryKeyPicture() {
        for (name in listOf("film.mkv", "film.mp4", "open.mp4", "high.mkv", "vp9.mkv", "vp9-10.mp4", "av1-10.mkv", "hevc.mp4", "pq.mkv")) {
            val index = Films.index(name)
            assertEquals(name, listOf(0, 2, 4, 6, 8, 10, 12, 14, 16, 18), index.keys.map { Math.round(it.seconds).toInt() })
            assertEquals(name, 480 to 200, index.width to index.shownHeight)
            assertEquals(5, index.nearest(9.2)); assertEquals(4, index.nearest(8.8)); assertEquals(9, index.nearest(500.0)); assertEquals(0, index.nearest(-1.0))
        }
        assertEquals(listOf(9, 16, 9), Films.index("pq.mkv").let { listOf(it.primaries, it.transfer, it.matrix) })
    }

    /** However little is read at first, a picture is the same, and a decoder is given whole units of it. */
    @Test fun aPictureIsWhole() = runBlocking {
        for (name in listOf("film.mkv", "film.mp4", "open.mp4", "high.mkv", "vp9.mkv", "vp9-10.mp4", "av1-10.mkv", "hevc.mp4")) {
            val file = Bytes(Films.bytes(name)); val index = FilmIndex.read(file); val data = KeyData.of(index)
            for (i in index.keys.indices) {
                val all = index.picture(i, file, 256 shl 10)
                assertTrue(name, all.isNotEmpty())
                assertArrayEquals("$name $i", all, index.picture(i, file, 40))
                val ready = data.ready(all)
                assertTrue(name, ready.size >= data.setup.size + all.size)
                if (index.codec == FilmIndex.Codec.H264 || index.codec == FilmIndex.Codec.HEVC) assertArrayEquals(byteArrayOf(0, 0, 0, 1), ready.copyOf(4))
            }
        }
    }

    @Test fun tenBitsAreKnownBeforeTheDecoderIs() {
        assertEquals(false, KeyData.of(Films.index("film.mkv")).deep)
        assertEquals(false, KeyData.of(Films.index("hevc.mp4")).deep)
        assertEquals(true, KeyData.of(Films.index("high.mkv")).deep)
        assertEquals(true, KeyData.of(Films.index("av1-10.mkv")).deep)
        runBlocking {
            for ((name, deep) in listOf("vp9.mkv" to false, "vp9-10.mp4" to true)) {
                val file = Bytes(Films.bytes(name)); val index = FilmIndex.read(file)
                assertEquals(name, deep, KeyData.deepVP9(index.picture(0, file, 4096)))
            }
        }
    }

    /** Some say "12 by 5" where others say 1920 by 800. */
    @Test fun aShapeIsNotTakenForASize() {
        val index = Films.index("shape.mkv")
        assertEquals(listOf(480, 202, 12, 5), listOf(index.width, index.height, index.shownWidth, index.shownHeight))
        assertEquals(480 to 200, KeyColours.small(index, 480, 202, 480))
        assertEquals(480 to 200, KeyColours.small(index, 3840, 1616, 480))
    }

    @Test fun aFileWithoutAnIndexIsSaidToBeOne() = runBlocking {
        fun b(vararg n: Int) = ByteArray(n.size) { n[it].toByte() }
        val junk = listOf(
            Films.bytes("pieces.mp4"), ByteArray(0), "not a film at all".toByteArray(), b(0x1A, 0x45, 0xDF, 0xA3), b(0x1A, 0x45, 0xDF, 0xA3, 0x84, 0, 0, 0, 0, 0x18, 0x53, 0x80, 0x67, 0xFF),
            b(0, 0, 0, 9, 0x66, 0x74, 0x79, 0x70, 0, 0, 0, 0, 1, 0x6D, 0x6F, 0x6F, 0x76),
        )
        for (j in junk) try { FilmIndex.read(Bytes(j)); fail("${j.size}") } catch (_: Failure) {}
    }

    /** Cut off or with bytes changed anywhere, it fails as a film does or it works, and nothing else; and no read is without a limit. */
    @Test(timeout = 60_000) fun aDamagedFileDoesNoHarm() = runBlocking {
        val random = Random(20_261_230)
        for (name in listOf("film.mkv", "film.mp4", "open.mp4", "high.mkv", "vp9-10.mp4", "av1-10.mkv", "hevc.mp4")) {
            val whole = Films.bytes(name)
            val from = if (name.endsWith("mkv")) 0 else maxOf(0, whole.size - 4000)
            repeat(1_500) { i ->
                var b = whole.copyOf()
                if (i % 4 == 0) b = b.copyOf(random.nextInt(1, b.size)) else repeat(1 + i % 5) { b[from + random.nextInt(min(4000, b.size - from))] = if (i % 3 == 0) -1 else random.nextInt().toByte() }
                val file = Bytes(b)
                val index = try { FilmIndex.read(file) } catch (_: Failure) { return@repeat }
                val data = try { KeyData.of(index) } catch (_: Failure) { null }
                for (k in index.keys.indices.take(12)) try { index.picture(k, file, 512).let { data?.ready(it) } } catch (_: Failure) {}
                assertTrue("$name $i ${file.most}", file.most <= FilmIndex.TABLES)
                assertTrue("$name $i ${file.times}", file.times < 600)
            }
        }
    }

    // ---- Files that lie

    private fun box(name: String, vararg parts: ByteArray): ByteArray = ByteArrayOutputStream().apply { val n = 8 + parts.sumOf { it.size }; write(n32(n.toLong())); write(name.toByteArray()); parts.forEach(::write) }.toByteArray()
    private fun n32(n: Long): ByteArray = ByteBuffer.allocate(4).putInt(n.toInt()).array()
    private fun rows(vararg n: Long): ByteArray = ByteArrayOutputStream().apply { write(n32(0)); n.forEach { write(n32(it)) } }.toByteArray()

    private fun film(stts: ByteArray, stsc: ByteArray, stsz: ByteArray, stco: ByteArray, stss: ByteArray? = null, elst: ByteArray? = null, more: ByteArray = ByteArray(0)): ByteArray {
        val entry = ByteArray(78).also { it[24] = 1; it[26] = 1 }
        val stbl = box("stbl", box("stsd", n32(0), n32(1), box("avc1", entry, box("avcC", ByteArray(20)), more)), box("stts", stts), box("stsc", stsc), box("stsz", stsz), box("stco", stco), stss?.let { box("stss", it) } ?: ByteArray(0))
        val trak = box("trak", box("mdia", box("mdhd", ByteArray(12), n32(1000), n32(0), n32(0)), box("hdlr", ByteArray(8), "vide".toByteArray(), ByteArray(12)), box("minf", stbl)), elst?.let { box("edts", box("elst", it)) } ?: ByteArray(0))
        return box("ftyp", ByteArray(8)) + box("moov", trak)
    }
    private val huge = 0xFFFF_FFFFL

    /** Four thousand million pictures of the same size, times that run over, runs over runs: done in a moment. */
    @Test(timeout = 10_000) fun numbersWithoutAnEndAreNotCountedOut() = runBlocking {
        val good = film(rows(1, 100, 40), rows(1, 1, 100, 1), rows(10, 100), rows(1, 5000), rows(2, 1, 51))
        assertEquals(listOf(5000L, 5500L), FilmIndex.read(Bytes(good)).keys.map { it.at })
        assertEquals(listOf(0.0, 2.0), FilmIndex.read(Bytes(good)).keys.map { it.seconds })
        val all = LongArray(20_000) { huge - 20_000 + it }
        val liars = listOf(
            film(rows(1, huge, huge), rows(1, 1, huge, 1), rows(huge, huge), rows(1, 5000), rows(20_000, *all)),
            film(rows(1, huge, huge), rows(1, 1, huge, 1), rows(huge, huge), rows(1, 5000)),
            film(rows(huge, 1, 1), rows(huge, 1, 1, 1), rows(0, huge, 7), rows(huge, 1), rows(huge, 1)),
            // Every run starts over at the first chunk.
            film(rows(1, huge, 1), rows(20_000, *LongArray(60_000) { if (it % 3 == 0) (if (it % 6 == 0) 1L else 20_001L) else 1L }), rows(1, huge), rows(20_000, *LongArray(20_000)), rows(1, huge - 1)),
            film(rows(1, 100, 40), rows(1, 1, 100, 1), rows(10, 100), rows(1, 5000), elst = ByteArray(0)),
        )
        for ((n, l) in liars.withIndex()) {
            val file = Bytes(l)
            val index = try { FilmIndex.read(file) } catch (_: Failure) { continue }
            for (k in index.keys.indices.take(5)) try { index.picture(k, file, 512); if (n < 2) fail("$n $k") } catch (_: Failure) {}
            assertTrue(file.most <= FilmIndex.TABLES)
        }
    }

    /** One element in another, forever; and one that says it is larger than any film. */
    @Test(timeout = 10_000) fun nestingWithoutAnEndIsNotFollowed() = runBlocking {
        val ebml = byteArrayOf(0x1A, 0x45, 0xDF.toByte(), 0xA3.toByte(), 0x80.toByte(), 0x18, 0x53, 0x80.toByte(), 0x67, 0x01, -1, -1, -1, -1, -1, -1, -1)
        for (id in listOf(byteArrayOf(0xAE.toByte()), byteArrayOf(0xE0.toByte()), byteArrayOf(0x11, 0x4D, 0x9B.toByte(), 0x74), byteArrayOf(0x16, 0x54, 0xAE.toByte(), 0x6B))) {
            for (size in listOf(byteArrayOf(0x01, 0x7F, -1, -1, -1, -1, -1, -1), byteArrayOf(0x10, 0x00, 0x7F, 0x00), byteArrayOf(0x80.toByte()))) {
                val deep = ByteArrayOutputStream().apply { write(ebml); repeat(30_000) { write(id); write(size) } }.toByteArray()
                val file = Bytes(deep)
                try { FilmIndex.read(file); fail() } catch (_: Failure) {}
                assertTrue(file.most <= FilmIndex.TABLES)
            }
        }
        val boxes = ByteArrayOutputStream().apply { repeat(5_000) { i -> write(n32(8L * (5_000 - i))); write((if (i == 0) "moov" else "trak").toByteArray()) } }.toByteArray()
        try { FilmIndex.read(Bytes(boxes)); fail() } catch (_: Failure) {}
    }

    @Test fun dolbysOwnColoursAreLeftToOthers() = runBlocking {
        val tables = arrayOf(rows(1, 100, 40), rows(1, 1, 100, 1), rows(10, 100), rows(1, 5000))
        fun of(profile: Int) = film(tables[0], tables[1], tables[2], tables[3], more = box("dvcC", byteArrayOf(1, 0, (profile shl 1).toByte(), 9)))
        assertNotNull(FilmIndex.read(Bytes(of(8))))
        try { FilmIndex.read(Bytes(of(5))); fail() } catch (_: Failure.Unsupported) {}
    }

    @Test fun theyLieEvenlyHoweverFew() {
        assertEquals(listOf(400.0, 200.0, 600.0, 100.0, 300.0, 500.0, 700.0), PicturePlaces.spread(800.0, 7, 30.0))
        assertEquals(listOf(90.0, 45.0, 135.0), PicturePlaces.spread(180.0, 63, 30.0))
        for (d in listOf(0.0, -1.0, Double.NaN)) assertTrue(PicturePlaces.spread(d, 63, 30.0).isEmpty())
        assertEquals(120, PicturePlaces.spread(1e12, 120, 15.0).size)
    }

    // ---- Colours

    private fun one(c: KeyColours, y: Int, u: Int, v: Int) = c.argb(intArrayOf(y), intArrayOf(u), intArrayOf(v))[0].let { listOf(it shr 16 and 255, it shr 8 and 255, it and 255) }

    @Test fun ordinaryColoursStayWhatTheyAre() {
        val hd = KeyColours(1, 1, 1, false)
        assertEquals(listOf(255, 255, 255), one(hd, 940, 512, 512)); assertEquals(listOf(0, 0, 0), one(hd, 64, 512, 512))
        assertEquals(listOf(255, 255, 255), one(KeyColours(1, 1, 1, true), 1023, 512, 512))
        val red = one(hd, 250, 409, 960)
        assertTrue("$red", red[0] > 250 && red[1] < 5 && red[2] < 5)
    }

    /** White paper is light and not grey, a lamp is lighter still, red is red, and black is black. */
    @Test fun highRangeIsNotGrey() {
        val pq = KeyColours(9, KeyColours.PQ, 9, false)
        val paper = one(pq, 573, 512, 512); val lamp = one(pq, 723, 512, 512); val skin = one(pq, 450, 512, 512)
        assertTrue("$paper", paper[0] in 215..245 && paper.max() - paper.min() < 4)
        assertTrue("$lamp", lamp[0] >= 250)
        assertTrue("$skin", skin[0] in 110..170)
        assertEquals(listOf(0, 0, 0), one(pq, 64, 512, 512))
        var before = 0.0
        for (i in 1..500) KeyColours.fitted(i / 100.0).let { assertTrue(it >= before && it <= 1.0); before = it }
        val hlg = one(KeyColours(9, KeyColours.HLG, 9, false), 721, 512, 512)
        assertTrue("$hlg", hlg[0] in 215..245)
    }

    @Test fun aPictureIsMadeSmallFromItsOwnStretch() {
        // 8 by 4 in rows of 10, a frame of 255 about the middle 4 by 2 of 100.
        val b = ByteBuffer.allocateDirect(40); for (y in 0 until 4) for (x in 0 until 10) b.put(y * 10 + x, (if (x in 2..5 && y in 1..2) 100 else 255).toByte())
        assertArrayEquals(intArrayOf(400, 400), PicturePlane(b, 10, 1, false).small(2, 1, 4, 2, 2, 1, 3))
        val deep = ByteBuffer.allocateDirect(16); for (x in 0 until 8) { deep.put(x * 2, 0x40); deep.put(x * 2 + 1, x.toByte()) }
        assertArrayEquals(IntArray(8) { (it shl 8 or 0x40) shr 6 }, PicturePlane(deep, 16, 2, true).small(0, 0, 8, 1, 8, 1, 3))
        assertTrue(KeyColours.dark(IntArray(480 * 200) { -0x1000000 + 0x101010 }, 480, 200))
        assertFalse(KeyColours.dark(IntArray(480 * 200) { -0x1000000 + 200 }, 480, 200))
        assertFalse(KeyColours.dark(IntArray(480 * 200) { if (it % 480 < 30 && it < 480 * 20) -1 else -0x1000000 }, 480, 200))
    }
}
