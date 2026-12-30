package app.harbor.core.playback

import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min

/** Parts of a film's file, wherever it lies. */
fun interface FilmBytes {
    /** These bytes, fewer at the end of the file. */
    suspend fun read(from: Long, count: Int): ByteArray
}

/**
 * Where a film's key pictures lie in its file, from the file's own index (Matroska's Cues, MP4's sample tables),
 * and what a decoder has to know. With it a picture is one short read. A file may say anything: whatever it says of
 * sizes and numbers is held against what is there and against a limit.
 */
class FilmIndex internal constructor() {
    enum class Codec { H264, HEVC, AV1, VP9 }

    sealed class Failure(words: String) : Exception(words) {
        class Unknown : Failure("no film it knows")
        class Unsupported(what: String) : Failure(what)
        class Damaged : Failure("damaged")
    }

    /**
     * [at]: where its data begins, or for Matroska the cluster it is in. [size]: how long it is, where the index says
     * so. Matroska: how far into the cluster its block lies ([inside]), and its time there ([ticks]).
     */
    class Key internal constructor(val seconds: Double, internal val at: Long, internal val size: Long?, internal val inside: Long?, internal val ticks: Long)

    var codec = Codec.H264
        internal set
    /** avcC, hvcC, av1C or vpcC; VP9 mostly has none. */
    var setup = ByteArray(0)
        internal set
    var width = 0
        internal set
    var height = 0
        internal set
    /** The shape it is shown in, which only their ratio tells: some files give a size there, others "12 by 5". */
    var shownWidth = 0
        internal set
    var shownHeight = 0
        internal set
    /** Code points of ISO 23091-2; 2 where the file says nothing. */
    var primaries = 2
        internal set
    var transfer = 2
        internal set
    var matrix = 2
        internal set
    var keys: List<Key> = emptyList()
        internal set
    /** Matroska: the picture's track, and bytes left out at the start of each of its blocks. */
    internal var track = 0L
    internal var prefix = ByteArray(0)

    /** The key picture nearest to a time. */
    fun nearest(to: Double): Int? {
        if (keys.isEmpty()) return null
        var low = 0
        var high = keys.size
        while (low < high) { val mid = (low + high) / 2; if (keys[mid].seconds < to) low = mid + 1 else high = mid }
        if (low == 0) return 0
        if (low == keys.size) return low - 1
        return if (to - keys[low - 1].seconds <= keys[low].seconds - to) low - 1 else low
    }

    /** One key picture as the file has it. [guess]: how much to read at once where the index doesn't say. */
    suspend fun picture(i: Int, of: FilmBytes, guess: Int): ByteArray = sound {
        val key = keys[i]
        val size = key.size ?: return@sound Matroska.picture(key, track, prefix, of, guess.coerceIn(1, LARGEST))
        if (size !in 1..LARGEST) throw Failure.Damaged()
        of.read(key.at, size.toInt()).also { if (it.size.toLong() != size) throw Failure.Damaged() }
    }

    companion object {
        internal const val HEAD = 128 shl 10
        /** No key picture is larger: one of a film with 100 Mbit/s takes two or three megabytes. */
        internal const val LARGEST = 12 shl 20
        /** Nor an index: three hours with a dozen languages stay under ten. */
        internal const val TABLES = 24 shl 20
        /** More key pictures than these nobody can point at. */
        internal const val KEYS = 100_000

        suspend fun read(file: FilmBytes): FilmIndex = sound {
            val head = file.read(0, HEAD)
            val index = when {
                head.size > 4 && number(head, 0, 4) == 0x1A45DFA3L -> Matroska.read(file, head)
                head.size > 12 && word(head, 4) in setOf("ftyp", "moov", "free", "skip", "mdat", "wide") -> MP4.read(file, head)
                else -> throw Failure.Unknown()
            }
            index.keys = index.keys.sortedBy { it.seconds }
            val shape = index.shownWidth.toDouble() / index.shownHeight
            if (index.shownWidth <= 0 || index.shownHeight <= 0 || shape !in 0.2..6.0) { index.shownWidth = index.width; index.shownHeight = index.height }
            if (index.keys.isEmpty() || (index.setup.isEmpty() && index.codec != Codec.VP9) || index.width !in 1..16_384 || index.height !in 1..16_384) throw Failure.Unsupported("no index")
            index
        }

        /** A step beyond what was read is the file's fault, and no more than that. */
        private inline fun <T> sound(work: () -> T): T = try { work() } catch (_: IndexOutOfBoundsException) { throw Failure.Damaged() } catch (_: NegativeArraySizeException) { throw Failure.Damaged() }

        internal fun number(b: ByteArray, from: Int, to: Int): Long { var n = 0L; for (i in from until to) n = n shl 8 or (b[i].toLong() and 0xFF); return n }
        internal fun word(b: ByteArray, at: Int): String = if (at >= 0 && at + 4 <= b.size) String(b, at, 4, Charsets.ISO_8859_1) else ""
        /** A width or height; nonsense is none. */
        internal fun side(n: Long): Int = if (n in 1..1_000_000) n.toInt() else 0
        internal fun code(n: Long): Int = if (n in 0..255) n.toInt() else 2

        /** Profile 5 has colours of its own, which only a Dolby decoder knows: as plain HEVC it is green and pink. */
        internal fun ownColours(b: ByteArray, from: Int, to: Int): Boolean = to - from >= 4 && (b[from + 2].toInt() and 0xFF) shr 1 == 5
    }
}

// ---- Matroska

private object Matroska {
    /** What an element is and where its content lies in what was read; [size] null where the file leaves it open. */
    class Element(val id: Int, val from: Int, val size: Long?)

    private fun lead(b: Byte): Int = Integer.numberOfLeadingZeros(b.toInt() and 0xFF) - 24
    private fun number(b: ByteArray, from: Int, to: Int) = FilmIndex.number(b, from, to)

    fun element(b: ByteArray, at: Int): Element? {
        if (at !in b.indices || b[at].toInt() == 0) return null
        val l = lead(b[at]) + 1
        if (l > 4 || at + l >= b.size || b[at + l].toInt() == 0) return null
        val n = lead(b[at + l]) + 1
        if (at + l + n > b.size) return null
        val raw = number(b, at + l, at + l + n) and ((1L shl (7 * n)) - 1)
        return Element(number(b, at, at + l).toInt(), at + l + n, raw.takeIf { it != (1L shl (7 * n)) - 1 })
    }

    /** The elements within a stretch that are there as a whole. */
    inline fun each(b: ByteArray, from: Int, to: Int, body: (Element, Int) -> Unit) {
        var at = from
        while (at < to) {
            val e = element(b, at) ?: return
            val size = e.size ?: return
            if (size > to - e.from) return
            body(e, e.from + size.toInt())
            at = e.from + size.toInt()
        }
    }

    suspend fun read(file: FilmBytes, head: ByteArray): FilmIndex {
        val ebml = element(head, 0)
        val behind = ebml?.size?.takeIf { it < head.size } ?: throw FilmIndex.Failure.Damaged()
        val segment = element(head, ebml.from + behind.toInt())
        if (segment == null || segment.id != 0x18538067) throw FilmIndex.Failure.Damaged()
        val base = segment.from
        val places = HashMap<Int, Long>()
        val parts = HashMap<Int, ByteArray>()
        // What lies at the beginning, up to the first pictures.
        var at = base
        while (true) {
            val e = element(head, at) ?: break
            val size = e.size ?: break
            if (e.id == 0x1F43B675) break
            places.putIfAbsent(e.id, (at - base).toLong())
            if (size > head.size - e.from) break
            val end = e.from + size.toInt()
            if (parts[e.id] == null) parts[e.id] = head.copyOfRange(e.from, end)
            if (e.id == 0x114D9B74) seekHead(head, e.from, end, places)
            at = end
        }
        suspend fun part(id: Int): ByteArray? {
            parts[id]?.let { return it }
            val place = places[id] ?: return null
            var b = file.read(base + place, 256 shl 10)
            val e = element(b, 0)
            val size = e?.size
            if (e == null || e.id != id || size == null || size > FilmIndex.TABLES) throw FilmIndex.Failure.Damaged()
            val end = e.from + size.toInt()
            if (end > b.size) b += file.read(base + place + b.size, end - b.size)
            if (end > b.size) throw FilmIndex.Failure.Damaged()
            return b.copyOfRange(e.from, end).also { parts[id] = it }
        }
        // A list of places may name another one.
        if (places[0x1C53BB6B] == null) part(0x114D9B74)?.let { seekHead(it, 0, it.size, places) }
        val tracks = part(0x1654AE6B) ?: throw FilmIndex.Failure.Damaged()
        var index: FilmIndex? = null
        each(tracks, 0, tracks.size) { e, end -> if (e.id == 0xAE && index == null) index = track(tracks, e.from, end) }
        val found = index ?: throw FilmIndex.Failure.Unsupported("no picture")
        var scale = 1_000_000L
        part(0x1549A966)?.let { info -> each(info, 0, info.size) { e, end -> if (e.id == 0x2AD7B1) scale = max(1, number(info, e.from, end)) } }
        val cues = part(0x1C53BB6B) ?: throw FilmIndex.Failure.Unsupported("no cues")
        val seen = HashSet<Long>()
        val keys = ArrayList<FilmIndex.Key>()
        each(cues, 0, cues.size) { point, pointEnd ->
            if (point.id != 0xBB || keys.size >= FilmIndex.KEYS) return@each
            var ticks = 0L
            each(cues, point.from, pointEnd) { e, end ->
                if (e.id == 0xB3) ticks = number(cues, e.from, end)
                if (e.id != 0xB7) return@each
                var track = 0L
                var cluster = -1L
                var inside: Long? = null
                each(cues, e.from, end) { p, to ->
                    when (p.id) {
                        0xF7 -> track = number(cues, p.from, to)
                        0xF1 -> cluster = number(cues, p.from, to)
                        0xF0 -> inside = number(cues, p.from, to)
                    }
                }
                if (track == found.track && cluster >= 0 && ticks >= 0 && seen.add(ticks)) keys += FilmIndex.Key(ticks.toDouble() * scale / 1e9, base + cluster, null, inside, ticks)
            }
        }
        found.keys = keys
        return found
    }

    private fun seekHead(b: ByteArray, from: Int, to: Int, places: HashMap<Int, Long>) = each(b, from, to) { seek, end ->
        if (seek.id != 0x4DBB) return@each
        var id = 0
        var place = -1L
        each(b, seek.from, end) { e, stop ->
            if (e.id == 0x53AB) id = number(b, e.from, stop).toInt()
            if (e.id == 0x53AC) place = number(b, e.from, stop)
        }
        // The list itself is named only where there is a second one.
        if (place >= 0) places.putIfAbsent(id, place)
    }

    /** The track, where it is the picture's. */
    private fun track(b: ByteArray, from: Int, to: Int): FilmIndex? {
        val found = FilmIndex()
        var kind = 0L
        var name = ""
        var trouble: String? = null
        each(b, from, to) { e, end ->
            when (e.id) {
                0xD7 -> found.track = number(b, e.from, end)
                0x83 -> kind = number(b, e.from, end)
                0x86 -> name = String(b, e.from, min(end - e.from, 64), Charsets.ISO_8859_1).trimEnd('\u0000')
                0x63A2 -> found.setup = b.copyOfRange(e.from, end)
                0xE0 -> each(b, e.from, end) { v, stop ->
                    when (v.id) {
                        0xB0 -> found.width = FilmIndex.side(number(b, v.from, stop))
                        0xBA -> found.height = FilmIndex.side(number(b, v.from, stop))
                        0x54B0 -> found.shownWidth = FilmIndex.side(number(b, v.from, stop))
                        0x54BA -> found.shownHeight = FilmIndex.side(number(b, v.from, stop))
                        0x55B0 -> each(b, v.from, stop) { c, last ->
                            when (c.id) {
                                0x55B1 -> found.matrix = FilmIndex.code(number(b, c.from, last))
                                0x55BA -> found.transfer = FilmIndex.code(number(b, c.from, last))
                                0x55BB -> found.primaries = FilmIndex.code(number(b, c.from, last))
                            }
                        }
                    }
                }
                0x41E4 -> each(b, e.from, end) { m, stop -> if (m.id == 0x41ED && FilmIndex.ownColours(b, m.from, stop)) trouble = "colours of its own" }
                0x6D80 -> each(b, e.from, end) { c, stop ->
                    if (c.id == 0x6240) each(b, c.from, stop) { way, last ->
                        if (way.id == 0x5035) trouble = "locked"
                        if (way.id == 0x5034) {
                            var kindOf = 0L
                            var settings = ByteArray(0)
                            each(b, way.from, last) { p, over ->
                                if (p.id == 0x4254) kindOf = number(b, p.from, over)
                                if (p.id == 0x4255) settings = b.copyOfRange(p.from, over)
                            }
                            if (kindOf == 3L) found.prefix = settings else trouble = "packed"
                        }
                    }
                }
            }
        }
        if (kind != 1L || found.track <= 0) return null
        trouble?.let { throw FilmIndex.Failure.Unsupported(it) }
        found.codec = when (name) {
            "V_MPEG4/ISO/AVC" -> FilmIndex.Codec.H264
            "V_MPEGH/ISO/HEVC" -> FilmIndex.Codec.HEVC
            "V_AV1" -> FilmIndex.Codec.AV1
            "V_VP9" -> FilmIndex.Codec.VP9
            else -> throw FilmIndex.Failure.Unsupported("another format")
        }
        return found
    }

    /** A block of the track: where its data lies in what was read ([to] may be behind it), and its time in the cluster. */
    private class Block(val from: Int, val to: Long, val time: Int, val key: Boolean)

    private fun block(b: ByteArray, from: Int, end: Long, track: Long): Block? {
        if (from !in b.indices || b[from].toInt() == 0) return null
        val n = lead(b[from]) + 1
        if (from + n + 3 > b.size || end < from + n + 3) return null
        val number = number(b, from, from + n) and ((1L shl (7 * n)) - 1)
        val flags = b[from + n + 2].toInt()
        if (number != track || flags and 0x06 != 0) return null
        return Block(from + n + 3, end, number(b, from + n, from + n + 2).toShort().toInt(), flags and 0x80 != 0)
    }

    private suspend fun whole(block: Block, b: ByteArray, from: Long, prefix: ByteArray, file: FilmBytes): ByteArray {
        val size = block.to - block.from
        if (size !in 1..FilmIndex.LARGEST) throw FilmIndex.Failure.Damaged()
        val out = ByteArray(prefix.size + size.toInt())
        prefix.copyInto(out)
        val here = min(size, max(0, b.size - block.from).toLong()).toInt()
        b.copyInto(out, prefix.size, block.from, block.from + here)
        if (here < size) {
            val rest = file.read(from + block.from + here, size.toInt() - here)
            if (rest.size != size.toInt() - here) throw FilmIndex.Failure.Damaged()
            rest.copyInto(out, prefix.size + here)
        }
        return out
    }

    /** The block's content: a simple one, or the one in a group. */
    private fun inner(b: ByteArray, e: Element): Pair<Int, Long>? {
        val size = e.size ?: return null
        if (e.id == 0xA3) return e.from to e.from + size
        if (e.id != 0xA0) return null
        var at = e.from.toLong()
        while (at < min(e.from + size, b.size.toLong())) {
            val part = element(b, at.toInt()) ?: return null
            val n = part.size ?: return null
            if (part.id == 0xA1) return part.from to part.from + n
            at = part.from + n
        }
        return null
    }

    suspend fun picture(key: FilmIndex.Key, track: Long, prefix: ByteArray, file: FilmBytes, guess: Int): ByteArray {
        if (key.inside != null) {
            // It counts from behind the cluster's own head, which is 5 to 12 bytes long.
            val from = key.at + key.inside
            val b = file.read(from, guess)
            for (at in 5..12) {
                val e = element(b, at) ?: continue
                val (start, end) = inner(b, e) ?: continue
                val block = block(b, start, end, track) ?: continue
                if (e.id == 0xA0 || block.key) return whole(block, b, from, prefix, file)
            }
        }
        // Else through the cluster, up to the track's first block of that time.
        var b = file.read(key.at, guess)
        var reach = guess
        while (true) {
            val cluster = element(b, 0)
            if (cluster == null || cluster.id != 0x1F43B675) throw FilmIndex.Failure.Damaged()
            var at = cluster.from.toLong()
            var time = 0L
            while (at < b.size) {
                val e = element(b, at.toInt()) ?: break
                val size = e.size ?: break
                if (e.id == 0xE7 && size <= 8 && e.from + size <= b.size) time = number(b, e.from, e.from + size.toInt())
                val block = inner(b, e)?.let { (start, end) -> block(b, start, end, track) }
                if (block != null && abs(time + block.time - key.ticks) <= 1) return whole(block, b, key.at, prefix, file)
                at = e.from + size
            }
            if (b.size != reach || reach >= FilmIndex.LARGEST / 2) throw FilmIndex.Failure.Damaged()
            b += file.read(key.at + reach, reach)
            reach *= 2
        }
    }
}

// ---- MP4

private object MP4 {
    class Box(val name: String, val from: Int, val to: Long) { val end: Int get() = to.toInt() }

    private fun number(b: ByteArray, from: Int, to: Int) = FilmIndex.number(b, from, to)
    private fun n32(b: ByteArray, at: Int): Long = number(b, at, at + 4)

    private fun box(b: ByteArray, at: Int, end: Long): Box? {
        if (at < 0 || at + 8 > b.size) return null
        var size = n32(b, at)
        var from = at + 8
        if (size == 1L) { if (at + 16 > b.size) return null; size = number(b, at + 8, at + 16); from = at + 16; if (size !in 0..(1L shl 50)) return null }
        if (size == 0L) size = end - at
        return if (size >= from - at) Box(FilmIndex.word(b, at + 4), from, at + size) else null
    }

    /** The boxes within a stretch that are there as a whole. */
    private fun boxes(b: ByteArray, from: Int, to: Int): List<Box> {
        val out = ArrayList<Box>()
        var at = from
        while (at < to && out.size < 1_000) {
            val x = box(b, at, to.toLong()) ?: break
            if (x.to > to) break
            out += x; at = x.end
        }
        return out
    }

    suspend fun read(file: FilmBytes, head: ByteArray): FilmIndex {
        var at = 0L
        var b = head
        var base = 0L
        repeat(64) {
            if (at - base + 16 > b.size) { b = file.read(at, 64 shl 10); base = at }
            val x = box(b, (at - base).toInt(), 1L shl 50) ?: throw FilmIndex.Failure.Damaged()
            if (x.name == "moov") {
                val size = x.to - x.from
                if (size > FilmIndex.TABLES) throw FilmIndex.Failure.Damaged()
                val here = min(size, (b.size - x.from).toLong()).toInt()
                val rest = if (here < size) file.read(base + b.size, size.toInt() - here) else ByteArray(0)
                if (here + rest.size.toLong() != size) throw FilmIndex.Failure.Damaged()
                val moov = b.copyOfRange(x.from, x.from + here).copyOf(size.toInt())
                rest.copyInto(moov, here)
                return parse(moov)
            }
            at = base + x.to
        }
        throw FilmIndex.Failure.Damaged()
    }

    /** A table of numbers after its version and flags: how many rows there are is held against what is there. */
    private fun rows(b: ByteArray, x: Box, skip: Int = 0, width: Int): Pair<Int, Int> {
        val head = x.from + 4 + skip
        if (head + 4 > x.end) return 0 to 0
        return min(n32(b, head), ((x.end - head - 4) / width).toLong()).toInt() to head + 4
    }

    private val formats = mapOf(
        "avc1" to (FilmIndex.Codec.H264 to "avcC"), "avc3" to (FilmIndex.Codec.H264 to "avcC"),
        "hvc1" to (FilmIndex.Codec.HEVC to "hvcC"), "hev1" to (FilmIndex.Codec.HEVC to "hvcC"),
        "dvh1" to (FilmIndex.Codec.HEVC to "hvcC"), "dvhe" to (FilmIndex.Codec.HEVC to "hvcC"),
        "av01" to (FilmIndex.Codec.AV1 to "av1C"), "vp09" to (FilmIndex.Codec.VP9 to "vpcC"),
    )

    private fun parse(b: ByteArray): FilmIndex {
        for (trak in boxes(b, 0, b.size)) {
            if (trak.name != "trak") continue
            val own = boxes(b, trak.from, trak.end)
            val media = own.firstOrNull { it.name == "mdia" }?.let { boxes(b, it.from, it.end) } ?: continue
            val hdlr = media.firstOrNull { it.name == "hdlr" } ?: continue
            if (FilmIndex.word(b, hdlr.from + 8) != "vide") continue
            val mdhd = media.firstOrNull { it.name == "mdhd" }?.takeIf { it.from + 24 <= it.end } ?: continue
            val stbl = media.firstOrNull { it.name == "minf" }?.let { m -> boxes(b, m.from, m.end).firstOrNull { it.name == "stbl" } } ?: continue
            val tables = boxes(b, stbl.from, stbl.end).asReversed().associateBy { it.name }
            val stsd = tables["stsd"] ?: continue
            val entry = box(b, stsd.from + 8, stsd.to)?.takeIf { it.to <= stsd.to && it.from + 78 <= it.to } ?: continue
            // A cover picture is a track as well.
            val (codec, name) = formats[entry.name] ?: continue
            val within = boxes(b, entry.from + 78, entry.end)
            val setup = within.firstOrNull { it.name == name } ?: throw FilmIndex.Failure.Unsupported("no setup")
            if (within.any { (it.name == "dvcC" || it.name == "dvvC") && FilmIndex.ownColours(b, it.from, it.end) }) throw FilmIndex.Failure.Unsupported("colours of its own")
            val index = FilmIndex()
            index.codec = codec
            index.setup = b.copyOfRange(setup.from, setup.end)
            index.width = number(b, entry.from + 24, entry.from + 26).toInt()
            index.height = number(b, entry.from + 26, entry.from + 28).toInt()
            within.firstOrNull { it.name == "pasp" && it.from + 8 <= it.end }?.let { p ->
                val h = n32(b, p.from); val v = n32(b, p.from + 4)
                if (h > 0 && v > 0 && h != v && h < 1 shl 20 && v < 1 shl 20) { index.shownWidth = FilmIndex.side(index.width * h / v); index.shownHeight = index.height }
            }
            within.firstOrNull { it.name == "colr" && it.from + 10 <= it.end && FilmIndex.word(b, it.from) in setOf("nclx", "nclc") }?.let { c ->
                index.primaries = FilmIndex.code(number(b, c.from + 4, c.from + 6))
                index.transfer = FilmIndex.code(number(b, c.from + 6, c.from + 8))
                index.matrix = FilmIndex.code(number(b, c.from + 8, c.from + 10))
            }
            val scale = max(1L, n32(b, mdhd.from + if (b[mdhd.from].toInt() == 1) 20 else 12)).toDouble()
            index.keys = keys(b, tables, scale, late(b, own))
            return index
        }
        throw FilmIndex.Failure.Unsupported("no picture")
    }

    /** How far into its track the film begins. */
    private fun late(b: ByteArray, trak: List<Box>): Long {
        val elst = trak.firstOrNull { it.name == "edts" }?.let { e -> boxes(b, e.from, e.end).firstOrNull { it.name == "elst" } } ?: return 0
        if (elst.from >= elst.end) return 0
        val wide = b[elst.from].toInt() == 1
        val (count, at) = rows(b, elst, width = if (wide) 20 else 12)
        for (i in 0 until count) {
            val from = if (wide) number(b, at + i * 20 + 8, at + i * 20 + 16) else n32(b, at + i * 12 + 4)
            // All ones: nothing is shown for a while.
            if (if (wide) from < 0 else from == 0xFFFF_FFFFL) continue
            return from
        }
        return 0
    }

    private fun keys(b: ByteArray, tables: Map<String, Box>, scale: Double, late: Long): List<FilmIndex.Key> {
        val stsz = tables["stsz"]; val stsc = tables["stsc"]; val stts = tables["stts"]; val chunks = tables["stco"] ?: tables["co64"]
        if (stsz == null || stsc == null || stts == null || chunks == null || stsz.from + 12 > stsz.end) throw FilmIndex.Failure.Unsupported("no tables")
        val same = n32(b, stsz.from + 4)
        val (rowsOf, sizes) = if (same == 0L) rows(b, stsz, skip = 4, width = 4) else 0 to 0
        val listed = if (same == 0L) rowsOf.toLong() else n32(b, stsz.from + 8)
        // In pieces: this holds nothing of it.
        if (listed <= 0) throw FilmIndex.Failure.Unsupported("in pieces")
        fun size(s: Long): Long = if (same > 0) same else n32(b, sizes + s.toInt() * 4)
        val stss = tables["stss"]
        val wanted: LongArray = if (stss != null) {
            val (n, at) = rows(b, stss, width = 4)
            LongArray(min(n, FilmIndex.KEYS)) { n32(b, at + it * 4) - 1 }.filter { it in 0 until listed }.distinct().sorted().toLongArray()
        } else (0 until listed step max(1, listed / 2_000)).toList().toLongArray()

        // Time, from runs of samples as long as each other; then how much later each is shown.
        val times = LongArray(wanted.size)
        var w = 0
        run {
            val (n, at) = rows(b, stts, width = 8)
            var first = 0L; var time = 0L
            for (i in 0 until n) {
                val count = n32(b, at + i * 8); val each = n32(b, at + i * 8 + 4)
                while (w < wanted.size && wanted[w] < first + count) { times[w] = time + (wanted[w] - first) * each; w++ }
                first += count; time += count * each
            }
        }
        if (w != wanted.size) throw FilmIndex.Failure.Damaged()
        tables["ctts"]?.let { ctts ->
            val (n, at) = rows(b, ctts, width = 8)
            var first = 0L
            w = 0
            for (i in 0 until n) {
                val count = n32(b, at + i * 8); val more = n32(b, at + i * 8 + 4).toInt()
                while (w < wanted.size && wanted[w] < first + count) { times[w] += more; w++ }
                first += count
            }
        }

        // Place: the chunk a sample is in, and what lies before it there.
        val (runs, runAt) = rows(b, stsc, width = 12)
        val long = chunks.name == "co64"
        val (chunkCount, chunkAt) = rows(b, chunks, width = if (long) 8 else 4)
        val out = ArrayList<FilmIndex.Key>(wanted.size)
        var sample = 0L
        var before = 0L
        w = 0
        for (r in 0 until runs) {
            val first = n32(b, runAt + r * 12) - 1; val per = n32(b, runAt + r * 12 + 4)
            val last = if (r + 1 < runs) min(n32(b, runAt + (r + 1) * 12) - 1, chunkCount.toLong()) else chunkCount.toLong()
            if (first < before || per <= 0 || first > last) throw FilmIndex.Failure.Damaged()
            before = last
            for (c in first.toInt() until last.toInt()) {
                var s = sample
                var place = if (long) number(b, chunkAt + c * 8, chunkAt + c * 8 + 8) else n32(b, chunkAt + c * 4)
                while (w < wanted.size && wanted[w] < sample + per) {
                    if (same > 0) { place += (wanted[w] - s) * same; s = wanted[w] } else while (s < wanted[w]) place += size(s++)
                    out += FilmIndex.Key(max(0.0, (times[w] - late) / scale), place, size(wanted[w]), null, 0)
                    w++
                }
                sample += per
                if (w == wanted.size) return out
            }
        }
        return out
    }
}
