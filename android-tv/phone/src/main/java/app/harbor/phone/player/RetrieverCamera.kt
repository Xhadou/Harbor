package app.harbor.phone.player

import android.content.Context
import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Process
import app.harbor.core.playback.FilmCamera
import app.harbor.core.playback.FilmPicture
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.receiveAsFlow
import java.io.ByteArrayOutputStream
import java.util.concurrent.Executors

/**
 * For films [app.harbor.core.playback.KeyCamera] can't read itself: Android's own reader, one picture after another
 * and only where the finger is. It gives up after three it can't have.
 */
class RetrieverCamera(private val context: Context, private val film: OpenedFilm) : FilmCamera {
    private val done = Channel<FilmPicture>(Channel.UNLIMITED)
    override val taken = done.receiveAsFlow()
    private val thread = Executors.newSingleThreadExecutor { Thread({ Process.setThreadPriority(4); it.run() }, "seek-pictures").apply { isDaemon = true } }
    @Volatile private var asked: Double? = null
    @Volatile private var over = false

    // The thread's alone.
    private var reader: MediaMetadataRetriever? = null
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
            if (film.url.startsWith("http")) it.setDataSource(film.url, film.headers) else it.setDataSource(context, Uri.parse(film.url))
        }
        return r.getScaledFrameAtTime((at * 1_000_000).toLong(), MediaMetadataRetriever.OPTION_CLOSEST_SYNC, 480, 480)
    }

    override suspend fun prefetch(places: List<Double>, pointed: Boolean, duration: Double?, helpers: Int) { if (places.isEmpty()) asked = null }

    override fun stop() {
        if (over) return
        over = true
        done.close()
        thread.execute { runCatching { reader?.release() } }
        thread.shutdown()
    }
}
