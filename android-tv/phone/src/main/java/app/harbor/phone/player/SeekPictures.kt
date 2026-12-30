package app.harbor.phone.player

import android.content.Context
import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.util.LruCache
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.asCoroutineDispatcher
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.util.concurrent.Executors
import kotlin.math.abs

/**
 * The film where the finger is, for over the line: a second, quiet reader of it, opened by the first
 * finger on the line and closed with the film. A film Android's reader doesn't know has none.
 */
class SeekPictures(private val context: Context, private val scope: CoroutineScope) {
    /** Pictures are there to be shown, or may still come. */
    var shows by mutableStateOf(false)
        private set
    private var film: OpenedFilm? = null
    private var length = 0L
    private var reader: MediaMetadataRetriever? = null
    private val kept = LruCache<Long, Bitmap>(80)
    private var count by mutableIntStateOf(0)
    private var asked: Long? = null
    private var work: Job? = null
    private var misses = 0
    private val thread = Executors.newSingleThreadExecutor { Thread(it, "seek-pictures").apply { priority = Thread.MIN_PRIORITY; isDaemon = true } }.asCoroutineDispatcher()

    fun open(f: OpenedFilm, durationMs: Long) {
        if (film != null || durationMs <= 0 || f.url.contains(".m3u8")) return
        film = f; length = durationMs; shows = true
    }

    /** One picture for so much of the film: some 200 in all. */
    private val step: Long get() = (length / 200).coerceIn(5_000, 60_000)

    /** The finger is at [ms]: only where it is now is fetched, not where it was on the way. */
    fun look(ms: Long) {
        val f = film ?: return
        asked = ms / step * step
        if (work?.isActive == true || !shows) return
        work = scope.launch {
            while (true) {
                val at = asked ?: break
                asked = null
                if (kept.get(at) != null) continue
                val b = withContext(thread) { runCatching { picture(f, at) }.getOrNull() }
                if (film !== f) break
                if (b == null) { if (++misses >= 3) { shows = false; break } } else { misses = 0; kept.put(at, b); count++ }
            }
        }
    }

    private fun picture(f: OpenedFilm, at: Long): Bitmap? {
        val r = reader ?: MediaMetadataRetriever().also {
            if (f.url.startsWith("http")) it.setDataSource(f.url, f.headers) else it.setDataSource(context, Uri.parse(f.url))
            reader = it
        }
        return r.getScaledFrameAtTime(at * 1_000, MediaMetadataRetriever.OPTION_CLOSEST_SYNC, 392, 220)
    }

    /** The nearest there is, and whether it is another scene's. */
    fun near(ms: Long): Pair<Bitmap, Boolean>? {
        if (count == 0) return null
        val best = kept.snapshot().minByOrNull { abs(it.key - ms) } ?: return null
        return best.value to (abs(best.key - ms) > step * 3 / 2)
    }

    fun close() {
        work?.cancel(); film = null; shows = false; asked = null; count = 0; misses = 0
        kept.evictAll()
        val old = reader; reader = null
        if (old != null) thread.executor.execute { runCatching { old.release() } }
    }
}
