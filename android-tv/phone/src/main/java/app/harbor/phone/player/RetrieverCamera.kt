package app.harbor.phone.player

import android.content.Context
import android.graphics.Bitmap
import android.media.MediaDataSource
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Process
import app.harbor.core.playback.FilmCamera
import app.harbor.core.playback.FilmPicture
import app.harbor.core.playback.FilmReach
import app.harbor.core.usage.Meter
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.receiveAsFlow
import kotlinx.coroutines.runBlocking
import java.io.ByteArrayOutputStream
import java.util.concurrent.Executors

/**
 * For films [app.harbor.core.playback.KeyCamera] can't read itself: Android's own reader, one picture after another
 * and only where the finger is. It gives up after three it can't have.
 */
class RetrieverCamera(private val context: Context, private val film: OpenedFilm, private val label: Meter.Label? = null) : FilmCamera {
    private val done = Channel<FilmPicture>(Channel.UNLIMITED)
    override val taken = done.receiveAsFlow()
    private val thread = Executors.newSingleThreadExecutor { Thread({ Process.setThreadPriority(4); it.run() }, "seek-pictures").apply { isDaemon = true } }
    @Volatile private var asked: Double? = null
    @Volatile private var over = false

    // The thread's alone.
    private var reader: MediaMetadataRetriever? = null
    private var bytes: FarFilm? = null
    private var misses = 0

    override suspend fun picture(at: Double) {
        if (over) return
        asked = at
        runCatching { thread.execute(::take) }
    }

    /** Only where the finger is now, not where it was on the way. */
    private fun take() {
        val at = asked ?: return
        asked = null
        if (over || misses >= 3) return
        val b = runCatching { read(at) }.getOrNull()
        if (b == null) misses++ else misses = 0
        done.trySend(FilmPicture(at, b?.let { ByteArrayOutputStream().also { out -> it.compress(Bitmap.CompressFormat.JPEG, 78, out) }.toByteArray() }))
    }

    private fun read(at: Double): Bitmap? {
        val r = reader ?: MediaMetadataRetriever().also {
            reader = it
            if (film.url.startsWith("http")) it.setDataSource(FarFilm(checkNotNull(FilmReach.of(film.url, film.headers, FilmPlayer.AGENT, 1, label))).also { f -> bytes = f })
            else it.setDataSource(context, Uri.parse(film.url))
        }
        return r.getScaledFrameAtTime((at * 1_000_000).toLong(), MediaMetadataRetriever.OPTION_CLOSEST_SYNC, 480, 480)
    }

    override suspend fun prefetch(places: List<Double>, pointed: Boolean, duration: Double?, helpers: Int) { if (places.isEmpty()) asked = null }

    override fun stop() {
        if (over) return
        over = true
        done.close()
        bytes?.close()
        thread.execute { runCatching { reader?.release() } }
        thread.shutdown()
    }
}

/** A film on the network for Android's reader: over Harbor's own connection, as what the system fetches itself nobody could count. */
private class FarFilm(private val film: FilmReach) : MediaDataSource() {
    /** It reads a few bytes here and a few there, and comes back to both. */
    private val blocks = object : LinkedHashMap<Long, ByteArray>(16, 0.75f, true) {
        override fun removeEldestEntry(eldest: MutableMap.MutableEntry<Long, ByteArray>) = size > KEPT
    }

    private fun block(n: Long): ByteArray = blocks[n] ?: runBlocking { film.read(n * BLOCK, BLOCK) }.also { blocks[n] = it }

    @Synchronized
    override fun readAt(position: Long, buffer: ByteArray, offset: Int, size: Int): Int = try {
        val b = block(position / BLOCK)
        val from = (position % BLOCK).toInt()
        if (size == 0) 0 else if (from >= b.size) -1 else minOf(size, b.size - from).also { b.copyInto(buffer, offset, from, from + it) }
    } catch (_: Exception) { -1 }

    @Synchronized
    override fun getSize(): Long = film.length ?: runCatching { block(0); film.length }.getOrNull() ?: -1

    override fun close() = film.close()

    private companion object {
        const val BLOCK = 256 shl 10
        const val KEPT = 24
    }
}
