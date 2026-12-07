package app.harbor.tv

import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Test
import java.io.ByteArrayOutputStream

class ChaptersTest {
    // A minimal EBML writer: an id's own bytes, then an 8-byte size.
    private fun el(id: Long, body: ByteArray): ByteArray {
        val out = ByteArrayOutputStream()
        val idBytes = generateSequence(id) { it shr 8 }.takeWhile { it > 0 }.map { (it and 0xFF).toByte() }.toList().reversed()
        idBytes.forEach { out.write(it.toInt()) }
        out.write(0x01)
        for (i in 6 downTo 0) out.write(((body.size.toLong() shr (8 * i)) and 0xFF).toInt())
        out.write(body)
        return out.toByteArray()
    }
    private fun uint(id: Long, v: Long) = el(id, ByteArray(8) { i -> ((v shr (8 * (7 - i))) and 0xFF).toByte() })
    private fun cat(vararg parts: ByteArray) = parts.fold(ByteArray(0)) { a, b -> a + b }

    private fun atom(startMs: Long, title: String, hidden: Boolean = false) = el(0xB6, cat(
        uint(0x91, startMs * 1_000_000),
        if (hidden) uint(0x98, 1) else ByteArray(0),
        el(0x80, el(0x85, title.toByteArray())),
    ))
    private val chapters = el(0x1043A770, el(0x45B9, cat(atom(0, "Prologue"), atom(90_000, "Opening"), atom(180_000, "Part A"), atom(1_300_000, "Secret", hidden = true))))
    private val header = el(0x1A45DFA3, el(0x4282, "matroska".toByteArray()))

    @Test fun inlineChapters() = runBlocking {
        val file = header + el(0x18538067, cat(el(0x1549A966, ByteArray(4)), chapters, el(0x1F43B675, ByteArray(16))))
        val got = Chapters.parse(file) { _, _ -> null }
        assertEquals(listOf(Chapter(0, "Prologue"), Chapter(90_000, "Opening"), Chapter(180_000, "Part A")), got)
    }

    @Test fun chaptersFoundThroughTheIndex() = runBlocking {
        val info = el(0x1549A966, ByteArray(4))
        val cluster = el(0x1F43B675, ByteArray(64))
        // SeekHead's own size is fixed (8-byte position), so the chapters' place can be worked out first.
        fun seekHead(pos: Long) = el(0x114D9B74, el(0x4DBB, cat(el(0x53AB, byteArrayOf(0x10, 0x43, 0xA7.toByte(), 0x70)), uint(0x53AC, pos))))
        val pos = (seekHead(0).size + info.size + cluster.size).toLong()
        val body = cat(seekHead(pos), info, cluster, chapters)
        val file = header + el(0x18538067, body)
        val segmentData = header.size + 4 + 8
        val head = file.copyOf(segmentData + seekHead(0).size + info.size + 10) // the read stops inside the cluster
        val got = Chapters.parse(head) { offset, length -> file.copyOfRange(offset.toInt(), minOf(file.size, offset.toInt() + length)) }
        assertEquals(3, got.size)
        assertEquals("Opening", got[1].title)
    }

    @Test fun namedChaptersBecomeSkips() {
        val segs = Chapters.toSegments(listOf(Chapter(0, "Previously on"), Chapter(60_000, "Intro"), Chapter(120_000, "Episode"), Chapter(2_500_000, "End Credits")), 2_700_000)
        assertEquals(listOf(SkipSegment(SkipKind.Recap, 0, 60_000), SkipSegment(SkipKind.Intro, 60_000, 120_000), SkipSegment(SkipKind.Outro, 2_500_000, 2_700_000)), segs)
    }

    @Test fun untitledAnimeThemesByShape() {
        // 24 min: cold open, 89 s opening, the episode, 90 s ending, a 25 s preview.
        val segs = Chapters.toSegments(listOf(Chapter(0, "Chapter 1"), Chapter(120_000, "Chapter 2"), Chapter(209_000, "Chapter 3"), Chapter(1_320_000, "Chapter 4"), Chapter(1_410_000, "Chapter 5")), 1_435_000)
        assertEquals(listOf(SkipSegment(SkipKind.Intro, 120_000, 209_000), SkipSegment(SkipKind.Outro, 1_320_000, 1_410_000)), segs)
    }
}
