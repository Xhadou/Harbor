package app.harbor.phone.player

import android.graphics.Bitmap
import android.media.Image
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaCodecInfo.CodecCapabilities
import android.media.MediaCodecInfo.CodecProfileLevel
import android.media.MediaCodecList
import android.media.MediaFormat
import android.os.Build
import android.os.Process
import android.os.SystemClock
import app.harbor.core.playback.FilmIndex
import app.harbor.core.playback.KeyColours
import app.harbor.core.playback.KeyData
import app.harbor.core.playback.KeyDecoding
import app.harbor.core.playback.PicturePlane
import kotlinx.coroutines.suspendCancellableCoroutine
import java.io.ByteArrayOutputStream
import java.nio.ByteBuffer
import java.util.concurrent.PriorityBlockingQueue
import java.util.concurrent.ThreadPoolExecutor
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicLong
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException

/**
 * Makes small pictures of a film's key pictures with the phone's own decoders, one at a time. A phone has few
 * decoders in hardware and the film needs one of them: so it takes one in software where there is one that keeps up,
 * one in hardware only where the phone has several to give, and gives either back as soon as nothing is wanted.
 */
class KeyDecoder(private val index: FilmIndex, private val wide: Int = 480, private val log: (String) -> Unit = {}) : KeyDecoding {
    private class Trouble(words: String) : Exception(words)

    /** Whoever waits goes first, then in turn. */
    private class Job(val first: Boolean, val turn: Long, private val work: Runnable) : Runnable by work, Comparable<Job> {
        override fun compareTo(other: Job): Int = if (first != other.first) (if (first) -1 else 1) else turn.compareTo(other.turn)
    }

    private val data = KeyData.of(index)
    private val turns = AtomicLong()
    private val thread = ThreadPoolExecutor(1, 1, 5, TimeUnit.SECONDS, PriorityBlockingQueue()) { run ->
        // Its end is the decoder's: five seconds without a picture.
        Thread({ try { run.run() } finally { free() } }, "key-pictures").apply { isDaemon = true }
    }.apply { allowCoreThreadTimeOut(true) }

    // Below is the thread's alone.
    private var choices: List<MediaCodecInfo>? = null
    /** A decoder and the largest picture it takes. A thread's own: the next one may begin before the last has given its back. */
    private class Held(val codec: MediaCodec, val room: Int)
    private val held = ThreadLocal<Held>()
    private var proven = false
    private var took = 0L
    private var count = 0

    override suspend fun picture(data: ByteArray, first: Boolean): KeyDecoding.Picture = suspendCancellableCoroutine { c ->
        val job = Job(first, turns.getAndIncrement()) {
            // One nobody waits for only takes what the film leaves over.
            Process.setThreadPriority(if (first) 0 else 9)
            if (c.isActive) try { c.resume(make(data) { !c.isActive }) } catch (e: Throwable) { c.resumeWithException(if (e is IllegalStateException) Trouble("the decoder gave up") else e) }
        }
        try { thread.execute(job) } catch (e: java.util.concurrent.RejectedExecutionException) { c.resumeWithException(Trouble("closed")) }
        c.invokeOnCancellation { thread.remove(job) }
    }

    override fun close() { thread.shutdownNow() }

    private fun free() {
        val old = held.get()?.codec ?: return
        held.remove()
        runCatching { old.stop() }
        runCatching { old.release() }
    }

    private fun make(raw: ByteArray, stopped: () -> Boolean): KeyDecoding.Picture {
        val deep = data.deep ?: KeyData.deepVP9(raw)
        val ready = data.ready(raw)
        val left = ArrayDeque(choices ?: decoders(mime, deep, index.width, index.height).also { choices = it })
        var again = proven
        while (true) {
            val info = left.firstOrNull() ?: throw Trouble("no decoder")
            try {
                val began = SystemClock.elapsedRealtime()
                val p = decode(info, deep, ready, stopped)
                if (!proven) log("key pictures: ${info.name}")
                proven = true
                hurry(info, SystemClock.elapsedRealtime() - began)
                return p
            } catch (e: Exception) {
                free()
                if (stopped() || Thread.currentThread().isInterrupted) throw e
                // The system takes a decoder back at times; one that never made a picture isn't the right one.
                if (again) { again = false; continue }
                if (proven) throw e
                left.removeFirst()
                choices = left.toList()
                if (left.isEmpty()) throw e
            }
        }
    }

    /** Too slow for a finger, where a faster one can be spared: the next pictures are that one's. */
    private fun hurry(info: MediaCodecInfo, ms: Long) {
        count++; took += ms
        if (count != 4 || took / count < SLOW || !soft(info)) return
        val other = choices.orEmpty().filter { !soft(it) }
        if (other.isEmpty()) return
        log("key pictures: ${info.name} takes ${took / count} ms")
        free(); choices = other + info; proven = false
    }

    private val mime = when (index.codec) {
        FilmIndex.Codec.H264 -> MediaFormat.MIMETYPE_VIDEO_AVC
        FilmIndex.Codec.HEVC -> MediaFormat.MIMETYPE_VIDEO_HEVC
        FilmIndex.Codec.AV1 -> MediaFormat.MIMETYPE_VIDEO_AV1
        FilmIndex.Codec.VP9 -> MediaFormat.MIMETYPE_VIDEO_VP9
    }

    private fun open(info: MediaCodecInfo, deep: Boolean, size: Int): MediaCodec {
        held.get()?.let { if (size <= it.room) return it.codec }
        free()
        val f = MediaFormat.createVideoFormat(mime, index.width, index.height)
        val most = maxOf(size + size / 2, 1 shl 20)
        f.setInteger(MediaFormat.KEY_MAX_INPUT_SIZE, most)
        f.setInteger(MediaFormat.KEY_COLOR_FORMAT, if (deep && P010 in info.getCapabilitiesForType(mime).colorFormats) P010 else CodecCapabilities.COLOR_FormatYUV420Flexible)
        // Not in real time, and the first to go where the film is short of one.
        f.setInteger(MediaFormat.KEY_PRIORITY, 1)
        if (Build.VERSION.SDK_INT >= 35) f.setInteger(MediaFormat.KEY_IMPORTANCE, 100)
        when (index.primaries) { 1 -> 1; 5 -> 2; 6 -> 4; 9 -> 6; else -> null }?.let { f.setInteger(MediaFormat.KEY_COLOR_STANDARD, it) }
        when (index.transfer) { 1, 6, 14, 15 -> 3; 16 -> 6; 18 -> 7; else -> null }?.let { f.setInteger(MediaFormat.KEY_COLOR_TRANSFER, it) }
        val c = MediaCodec.createByCodecName(info.name)
        held.set(Held(c, most))
        c.configure(f, null, null, 0)
        c.start()
        return c
    }

    private fun decode(info: MediaCodecInfo, deep: Boolean, ready: ByteArray, stopped: () -> Boolean): KeyDecoding.Picture {
        val c = open(info, deep, ready.size)
        val until = SystemClock.elapsedRealtime() + 3_000
        val about = MediaCodec.BufferInfo()
        var fed = 0
        while (SystemClock.elapsedRealtime() < until) {
            if (stopped()) { c.flush(); throw Trouble("not wanted any more") }
            if (fed < 2) {
                val at = c.dequeueInputBuffer(if (fed == 0) 10_000 else 0)
                if (at >= 0) {
                    // The film ends behind each picture: a decoder keeps the last one back otherwise.
                    if (fed == 0) {
                        val b = c.getInputBuffer(at) ?: throw Trouble("no room")
                        if (b.capacity() < ready.size) throw Trouble("no room")
                        b.clear(); b.put(ready)
                        c.queueInputBuffer(at, 0, ready.size, 0, MediaCodec.BUFFER_FLAG_KEY_FRAME)
                    } else c.queueInputBuffer(at, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                    fed++
                }
            }
            val at = c.dequeueOutputBuffer(about, 10_000)
            if (at < 0) continue
            if (about.size > 0) return try { draw(c, at) } finally { c.releaseOutputBuffer(at, false); c.flush() }
            c.releaseOutputBuffer(at, false)
            if (about.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) break
        }
        throw Trouble("no picture came")
    }

    // ---- From the decoder's picture to a small one

    private fun draw(c: MediaCodec, at: Int): KeyDecoding.Picture {
        val f = c.getOutputFormat(at)
        fun said(key: String) = if (f.containsKey(key)) f.getInteger(key) else 0
        var x = 0; var y = 0; var across = index.width; var high = index.height
        val planes: List<PicturePlane>
        val image = runCatching { c.getOutputImage(at) }.getOrNull()
        if (image != null) {
            val deep = image.format == 0x36 // ImageFormat.YCBCR_P010, which Android 12 brought.
            if (!deep && image.format != android.graphics.ImageFormat.YUV_420_888) { image.close(); throw Trouble("a picture it can't read") }
            image.cropRect.let { x = it.left; y = it.top; across = it.width(); high = it.height() }
            planes = image.planes.map { p: Image.Plane -> PicturePlane(p.buffer, p.rowStride, p.pixelStride, deep) }
        } else {
            if (said(MediaFormat.KEY_COLOR_FORMAT) != P010) throw Trouble("a picture it can't read")
            val b = c.getOutputBuffer(at) ?: throw Trouble("no picture came")
            val row = said(MediaFormat.KEY_STRIDE).takeIf { it > 0 } ?: (said(MediaFormat.KEY_WIDTH) * 2)
            val rows = said(MediaFormat.KEY_SLICE_HEIGHT).takeIf { it > 0 } ?: said(MediaFormat.KEY_HEIGHT)
            if (f.containsKey("crop-right")) { x = said("crop-left"); y = said("crop-top"); across = said("crop-right") + 1 - x; high = said("crop-bottom") + 1 - y }
            fun from(place: Int): ByteBuffer = b.duplicate().apply { position(place) }.slice()
            planes = listOf(PicturePlane(from(0), row, 2, true), PicturePlane(from(row * rows), row, 4, true), PicturePlane(from(row * rows + 2), row, 4, true))
        }
        try {
            if (across < 2 || high < 2) throw Trouble("a picture without a size")
            val (w, h) = KeyColours.small(index, across, high, wide)
            val luma = planes[0].small(x, y, across, high, w, h, 3)
            val blue = planes[1].small(x / 2, y / 2, across / 2, high / 2, w, h, 1)
            val red = planes[2].small(x / 2, y / 2, across / 2, high / 2, w, h, 1)
            // What the film's own data says of its colours goes before the file's word for it.
            val primaries = when (said(MediaFormat.KEY_COLOR_STANDARD)) { 1 -> 1; 2 -> 5; 4 -> 6; 6 -> 9; else -> KeyColours.known(index.primaries, across, high) }
            val transfer = when (said(MediaFormat.KEY_COLOR_TRANSFER)) { 3 -> 1; 6 -> KeyColours.PQ; 7 -> KeyColours.HLG; else -> KeyColours.known(index.transfer, across, high) }
            val matrix = when (said(MediaFormat.KEY_COLOR_STANDARD)) { 1 -> 1; 2, 4 -> 6; 6 -> 9; else -> KeyColours.known(index.matrix, across, high) }
            val dots = KeyColours(primaries, transfer, matrix, full = said(MediaFormat.KEY_COLOR_RANGE) == 1).argb(luma, blue, red)
            val bitmap = Bitmap.createBitmap(dots, w, h, Bitmap.Config.ARGB_8888)
            val out = ByteArrayOutputStream(32 shl 10)
            bitmap.compress(Bitmap.CompressFormat.JPEG, 78, out)
            bitmap.recycle()
            return KeyDecoding.Picture(out.toByteArray(), KeyColours.dark(dots, w, h))
        } finally { image?.close() }
    }

    companion object {
        private const val P010 = 54 // COLOR_FormatYUVP010, which Android 13 brought.
        /** Longer for one picture than this, a finger notices. */
        private const val SLOW = 350
        /** The film's own, one for a trailer or another app, and only then this. */
        private const val SPARE = 4

        fun soft(i: MediaCodecInfo): Boolean = if (Build.VERSION.SDK_INT >= 29) i.isSoftwareOnly else i.name.startsWith("OMX.google.", true) || i.name.startsWith("c2.android.", true)

        /** Those that can take the film, software first. */
        fun decoders(mime: String, deep: Boolean, width: Int, height: Int): List<MediaCodecInfo> = MediaCodecList(MediaCodecList.REGULAR_CODECS).codecInfos.filter { i ->
            // The new kind is only a trial on Android 9, and gives black pictures.
            if (Build.VERSION.SDK_INT < 29 && i.name.startsWith("c2.", true)) return@filter false
            if (i.isEncoder || i.name.endsWith(".secure") || i.supportedTypes.none { it.equals(mime, true) } || (Build.VERSION.SDK_INT >= 29 && i.isAlias)) return@filter false
            val can = runCatching { i.getCapabilitiesForType(mime) }.getOrNull() ?: return@filter false
            if (can.isFeatureRequired(CodecCapabilities.FEATURE_SecurePlayback) || can.isFeatureRequired(CodecCapabilities.FEATURE_TunneledPlayback)) return@filter false
            can.videoCapabilities?.isSizeSupported(width, height) == true && (!deep || can.profileLevels.any { it.profile in tens(mime) }) && (soft(i) || can.maxSupportedInstances >= SPARE)
        }.sortedBy { !soft(it) }

        /** The profiles with ten bits a colour. */
        private fun tens(mime: String): Set<Int> = when (mime) {
            MediaFormat.MIMETYPE_VIDEO_AVC -> setOf(CodecProfileLevel.AVCProfileHigh10)
            MediaFormat.MIMETYPE_VIDEO_HEVC -> setOf(CodecProfileLevel.HEVCProfileMain10, CodecProfileLevel.HEVCProfileMain10HDR10, CodecProfileLevel.HEVCProfileMain10HDR10Plus)
            MediaFormat.MIMETYPE_VIDEO_AV1 -> setOf(CodecProfileLevel.AV1ProfileMain10, CodecProfileLevel.AV1ProfileMain10HDR10, CodecProfileLevel.AV1ProfileMain10HDR10Plus)
            else -> setOf(CodecProfileLevel.VP9Profile2, CodecProfileLevel.VP9Profile2HDR, CodecProfileLevel.VP9Profile2HDR10Plus)
        }
    }
}
