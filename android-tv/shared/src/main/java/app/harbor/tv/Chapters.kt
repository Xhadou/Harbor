package app.harbor.tv

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withTimeoutOrNull
import okhttp3.Call
import okhttp3.Callback
import okhttp3.Request
import okhttp3.Response
import java.io.IOException
import kotlin.coroutines.resumeWithException

/*
 * Skips from the file's own chapters, as the Mac reads them from mpv (skip-intro/chapters.ts).
 * Media3 doesn't hand MKV chapters over, so they're read here: the start of the file, and, when
 * the chapters are further in, the part its index points to. Other containers have none.
 */

data class Chapter(val startMs: Long, val title: String)

/** The skips a file's chapter titles name, and those only their place and length suggest. */
internal class ChapterSkips(val titled: SourceAnswer, val shaped: SourceAnswer)

object Chapters {
    private const val TIME_BOX_MS = 4_000L

    /**
     * The skips the video's chapters name or shape; none for a file without chapters. A read that
     * fails or outlasts its time-box counts as failed, so it is tried again on the next playback.
     */
    internal suspend fun segments(url: String?, durationMs: Long, read: suspend (String) -> List<Chapter> = ::readFile): ChapterSkips {
        if (url == null || !url.startsWith("http")) return ChapterSkips(SourceAnswer(), SourceAnswer())
        val chapters = try {
            withTimeoutOrNull(TIME_BOX_MS) { read(url) }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            android.util.Log.w("HarborTV", "chapters unreadable: ${e.javaClass.simpleName}")
            null
        } ?: return ChapterSkips(SourceAnswer.Failed, SourceAnswer.Failed)
        val (titled, shaped) = split(chapters, durationMs)
        return ChapterSkips(SourceAnswer(titled), SourceAnswer(shaped))
    }

    /** The file's own chapters, for a list of them; none where they can't be read. */
    suspend fun of(url: String): List<Chapter> = try {
        if (url.startsWith("http")) withTimeoutOrNull(TIME_BOX_MS) { readFile(url) }.orEmpty() else emptyList()
    } catch (e: CancellationException) {
        throw e
    } catch (_: Exception) {
        emptyList()
    }

    private const val HEAD = 256 * 1024
    private const val EBML = 0x1A45DFA3L
    private const val SEGMENT = 0x18538067L
    private const val SEEK_HEAD = 0x114D9B74L
    private const val SEEK = 0x4DBBL
    private const val SEEK_ID = 0x53ABL
    private const val SEEK_POSITION = 0x53ACL
    private const val CHAPTERS = 0x1043A770L
    private const val CLUSTER = 0x1F43B675L
    private const val EDITION = 0x45B9L
    private const val ATOM = 0xB6L
    private const val TIME_START = 0x91L
    private const val HIDDEN = 0x98L
    private const val DISPLAY = 0x80L
    private const val STRING = 0x85L

    private suspend fun readFile(url: String): List<Chapter> {
        val head = bytes(url, 0, HEAD) ?: return emptyList()
        return parse(head) { offset, length -> bytes(url, offset, length) }
    }

    /**
     * `length` bytes from `offset`, or fewer at the end; a server that ignores ranges is read from the
     * start. Cancelling cancels the request, so the time-box holds even while a stalled read blocks.
     */
    private suspend fun bytes(url: String, offset: Long, length: Int): ByteArray? = suspendCancellableCoroutine { c ->
        val call = Net.client.newCall(Request.Builder().url(url).header("Range", "bytes=$offset-${offset + length - 1}").build())
        c.invokeOnCancellation { call.cancel() }
        call.enqueue(object : Callback {
            override fun onFailure(call: Call, e: IOException) = c.resumeWithException(e)
            override fun onResponse(call: Call, response: Response) = c.resumeWith(runCatching {
                response.use { r ->
                    val input = r.body?.byteStream()
                    if (!r.isSuccessful || (r.code != 206 && offset > 0) || input == null) null
                    else {
                        val out = ByteArray(length)
                        var n = 0
                        while (n < length) { val got = input.read(out, n, length - n); if (got < 0) break; n += got }
                        out.copyOf(n)
                    }
                }
            })
        })
    }

    /** An element's id or size where it starts, and how many bytes that took. */
    private class VInt(val value: Long, val length: Int, val unknown: Boolean = false)

    private fun vint(b: ByteArray, at: Int, keepMarker: Boolean): VInt? {
        if (at >= b.size) return null
        val first = b[at].toInt() and 0xFF
        if (first == 0) return null
        val len = Integer.numberOfLeadingZeros(first) - 23
        if (len !in 1..8 || at + len > b.size) return null
        var v = (if (keepMarker) first else first and (0xFF shr len)).toLong()
        var allOnes = (first and (0xFF shr len)) == (0xFF shr len)
        for (i in 1 until len) {
            val x = b[at + i].toInt() and 0xFF
            if (x != 0xFF) allOnes = false
            v = (v shl 8) or x.toLong()
        }
        return VInt(v, len, unknown = !keepMarker && allOnes)
    }

    private class Element(val id: Long, val dataStart: Int, val size: Long, val unknown: Boolean) {
        val end get() = if (unknown) Long.MAX_VALUE else dataStart + size
    }

    private fun element(b: ByteArray, at: Int): Element? {
        val id = vint(b, at, keepMarker = true) ?: return null
        val size = vint(b, at + id.length, keepMarker = false) ?: return null
        return Element(id.value, at + id.length + size.length, size.value, size.unknown)
    }

    private fun children(b: ByteArray, from: Int, to: Long): Sequence<Element> = sequence {
        var at = from
        while (at < minOf(to, b.size.toLong())) {
            val e = element(b, at) ?: break
            yield(e)
            if (e.unknown) break
            at = (e.dataStart + e.size).toInt().takeIf { e.dataStart + e.size <= Int.MAX_VALUE } ?: break
        }
    }

    private fun uint(b: ByteArray, e: Element): Long {
        var v = 0L
        for (i in 0 until e.size.toInt().coerceAtMost(8)) v = (v shl 8) or (b[e.dataStart + i].toLong() and 0xFF)
        return v
    }

    internal suspend fun parse(head: ByteArray, fetch: suspend (Long, Int) -> ByteArray?): List<Chapter> {
        val ebml = element(head, 0)?.takeIf { it.id == EBML } ?: return emptyList()
        val segment = element(head, ebml.end.toInt())?.takeIf { it.id == SEGMENT } ?: return emptyList()
        var seekTo: Long? = null
        for (e in children(head, segment.dataStart, segment.end)) {
            when (e.id) {
                CHAPTERS -> if (e.end <= head.size) return chapters(head, e)
                SEEK_HEAD -> for (s in children(head, e.dataStart, e.end)) {
                    if (s.id != SEEK) continue
                    val inner = children(head, s.dataStart, s.end).toList()
                    val id = inner.firstOrNull { it.id == SEEK_ID }?.let { uint(head, it) }
                    if (id == CHAPTERS) seekTo = inner.firstOrNull { it.id == SEEK_POSITION }?.let { uint(head, it) }
                }
                CLUSTER -> break
            }
        }
        val pos = seekTo ?: return emptyList()
        // Chapters are small; a first read usually holds them, else one more for the rest.
        val at = segment.dataStart + pos
        var part = fetch(at, 64 * 1024) ?: return emptyList()
        val e = element(part, 0)?.takeIf { it.id == CHAPTERS && !it.unknown } ?: return emptyList()
        if (e.end > part.size) {
            if (e.end > 4 * 1024 * 1024) return emptyList()
            part = fetch(at, e.end.toInt()) ?: return emptyList()
        }
        return chapters(part, e)
    }

    /** The first edition's chapters that aren't hidden, by start. */
    private fun chapters(b: ByteArray, chapters: Element): List<Chapter> {
        val edition = children(b, chapters.dataStart, chapters.end).firstOrNull { it.id == EDITION } ?: return emptyList()
        return children(b, edition.dataStart, edition.end).filter { it.id == ATOM }.mapNotNull { atom ->
            val parts = children(b, atom.dataStart, atom.end).toList()
            if (parts.any { it.id == HIDDEN && uint(b, it) == 1L }) return@mapNotNull null
            val start = parts.firstOrNull { it.id == TIME_START }?.let { uint(b, it) } ?: return@mapNotNull null
            val title = parts.firstOrNull { it.id == DISPLAY }?.let { d ->
                children(b, d.dataStart, d.end).firstOrNull { it.id == STRING }?.let { s ->
                    String(b, s.dataStart, s.size.toInt(), Charsets.UTF_8).trim()
                }
            }.orEmpty()
            Chapter(start / 1_000_000, title)
        }.sortedBy { it.startMs }.toList()
    }

    private val INTRO = listOf("\\b(opening|op)\\b", "\\bop\\s?\\d+\\b", "\\bintro\\b", "\\bopening\\s*credits\\b", "\\btheme\\s*song\\b").map { Regex(it, RegexOption.IGNORE_CASE) }
    private val OUTRO = listOf("\\b(ending|ed)\\b", "\\bed\\s?\\d+\\b", "\\b(outro|outtro)\\b", "\\bend\\s*credits?\\b", "\\bclosing\\s*credits?\\b", "\\bcredits?\\b").map { Regex(it, RegexOption.IGNORE_CASE) }
    private val RECAP = listOf(Regex("\\b(recap|previously)\\b", RegexOption.IGNORE_CASE))

    // Anime ships the opening and ending as chapters titled "Chapter 2" or in Japanese, so
    // their place and length are the only sign: 30–110 s, in the first or last fifth of an
    // episode under 35 min.
    private const val EPISODE_MAX_MS = 35 * 60_000L
    private const val THEME_MIN_MS = 30_000L
    private const val THEME_MAX_MS = 110_000L
    private const val IDEAL_INTRO_MS = 90_000L
    private const val EDGE = 0.2

    private fun classify(title: String): SkipKind? = when {
        title.isBlank() -> null
        RECAP.any { it.containsMatchIn(title) } -> SkipKind.Recap
        INTRO.any { it.containsMatchIn(title) } -> SkipKind.Intro
        OUTRO.any { it.containsMatchIn(title) } -> SkipKind.Outro
        else -> null
    }

    /** Each chapter runs to the next one's start (chaptersToSegments on the Mac). */
    internal fun toSegments(chapters: List<Chapter>, durationMs: Long): List<SkipSegment> =
        split(chapters, durationMs).let { (titled, shaped) -> (titled + shaped).sortedBy { it.startMs } }

    /** The skips chapter titles name, and those found by shape where no title names one. */
    private fun split(chapters: List<Chapter>, durationMs: Long): Pair<List<SkipSegment>, List<SkipSegment>> {
        if (chapters.isEmpty()) return emptyList<SkipSegment>() to emptyList()
        val sorted = chapters.sortedBy { it.startMs }
        fun span(i: Int) = sorted[i].startMs to (sorted.getOrNull(i + 1)?.startMs ?: if (durationMs > 0) durationMs else sorted[i].startMs + IDEAL_INTRO_MS)
        val named = sorted.indices.mapNotNull { i ->
            val kind = classify(sorted[i].title) ?: return@mapNotNull null
            val (s, e) = span(i)
            if (e > s) SkipSegment(kind, s, e) else null
        }
        val unnamed = mutableListOf<SkipSegment>()
        if (durationMs in 1..EPISODE_MAX_MS) {
            val candidates = sorted.indices.map(::span).filter { (s, e) ->
                (e - s) in THEME_MIN_MS..THEME_MAX_MS && named.none { s < it.endMs && it.startMs < e }
            }
            if (named.none { it.kind == SkipKind.Intro }) {
                candidates.filter { it.first <= durationMs * EDGE }.minByOrNull { Math.abs(it.second - it.first - IDEAL_INTRO_MS) }
                    ?.let { unnamed += SkipSegment(SkipKind.Intro, it.first, it.second) }
            }
            if (named.none { it.kind == SkipKind.Outro }) {
                // One ending or none: several late chapters of theme length is a music disc, not an episode.
                val endings = candidates.filter { it.second >= durationMs * (1 - EDGE) && unnamed.none { u -> u.startMs == it.first } }
                if (endings.size == 1) unnamed += SkipSegment(SkipKind.Outro, endings[0].first, endings[0].second)
            }
        }
        return named to unnamed.sortedBy { it.startMs }
    }
}
