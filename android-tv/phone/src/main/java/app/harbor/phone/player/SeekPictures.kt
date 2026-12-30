package app.harbor.phone.player

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.SystemClock
import android.util.Log
import android.util.LruCache
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import app.harbor.core.playback.FilmCamera
import app.harbor.core.playback.FilmFile
import app.harbor.core.playback.FilmReach
import app.harbor.core.playback.KeyCamera
import app.harbor.core.playback.PicturePlaces
import app.harbor.core.playback.PictureShelf
import app.harbor.core.usage.Meter
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.FileInputStream
import kotlin.math.roundToInt

/**
 * What the film underneath is doing, as its pictures ask: they must never cost it its network, nor a frame. Times in
 * seconds; [dropped]: frames that came too late, in all.
 */
class FilmPace(val at: Double, val length: Double, val ahead: Double, val moves: Boolean, val seen: Boolean, val dropped: Int = 0)

/**
 * The film's pictures for over the line (HarborUI/Player/SeekPictures.swift), taken only while the film itself is
 * well ahead: round the finger, then along the whole film.
 */
class SeekPictures(private val context: Context, private val scope: CoroutineScope) {
    /** This film has pictures, or will. */
    var shows by mutableStateOf(false)
        private set
    /** Goes up with every picture. */
    private var count by mutableIntStateOf(0)
    private val kept = HashMap<Int, ByteArray>()
    private val none = HashSet<Int>()
    /** Unpacked, those shown last: all of them would take fifty megabytes. */
    private val ready = object : LruCache<Int, Bitmap>(16 shl 20) { override fun sizeOf(key: Int, value: Bitmap) = value.byteCount }
    private var camera: FilmCamera? = null
    private var pace: FilmPace? = null
    private var local = false
    private var name: String? = null
    private var looking: Double? = null
    /** What its bytes are counted as. */
    var label: Meter.Label? = null
    private val work = ArrayList<Job>()
    private var asking: Job? = null

    /** Four times a second; the pictures begin once the film has a lead. */
    fun follow(f: OpenedFilm, r: PlaybackRequest, now: FilmPace) {
        pace = now
        if (camera != null || now.length <= 0 || !well(now) || f.url.contains(".m3u8")) return
        local = !f.url.startsWith("http")
        val taker = PhoneCamera(camera(f), local) { PhoneCamera.now(context, it, pace?.seen == true) }
        camera = taker; shows = true
        val film = PictureShelf.name(r.title.id, r.videoId, now.length)
        name = film
        work += scope.launch {
            val before = withContext(Dispatchers.IO) { shelf(context).pictures(film) }
            before.forEach { (at, jpeg) -> kept.putIfAbsent(at, jpeg) }
            count++
            taker.know(before.keys)
            taker.open(); taker.prepare()
            work += scope.launch { warm(taker) }
            taker.taken.collect { p ->
                val b = bucket(p.seconds); val jpeg = p.jpeg
                if (jpeg == null) { none += b; return@collect }
                kept[b] = jpeg; ready.remove(b); count++
                scope.launch(Dispatchers.IO) { shelf(context).keep(jpeg, b, film) }
            }
        }
    }

    private fun camera(f: OpenedFilm): FilmCamera {
        val say = { words: String -> Log.i("HarborPlayer", words); Unit }
        return KeyCamera(
            PhoneCamera.limits, say,
            reach = { if (local) runCatching { FilmFile(open(f.url)) }.getOrNull() else FilmReach.of(f.url, f.headers, FilmPlayer.AGENT, PhoneCamera.limits.together + 2, label) },
            decoder = { KeyDecoder(it, log = say) },
            otherwise = { RetrieverCamera(context, f, label) },
        )
    }

    private fun open(url: String) = Uri.parse(url).let { u ->
        if (u.scheme == "content") context.contentResolver.openAssetFileDescriptor(u, "r")!!.createInputStream().channel else FileInputStream(u.path ?: url).channel
    }

    /** Read ahead by five seconds, or to the end. */
    private fun well(p: FilmPace) = !p.moves && p.length > 0 && (local || p.ahead >= 5 || p.at + p.ahead >= p.length - 1)

    private suspend fun warm(camera: FilmCamera) {
        var going = false; var dropped = pace?.dropped ?: 0; var quiet = 0L
        while (true) {
            val p = pace ?: return
            going = well(p)
            val missing = PicturePlaces.near(looking ?: p.at, looking != null, 0.0..p.length).filter { val b = place(it); b !in kept && b !in none }
            // The phone has its hands full with the film: for a while only what a finger waits for.
            val now = SystemClock.elapsedRealtime()
            if (p.dropped - dropped > 4) quiet = now + 10_000
            dropped = p.dropped
            if (going && now < quiet) {
                camera.prefetch(if (looking == null) emptyList() else missing.take(1).ifEmpty { listOf(p.at) }, looking != null, null, 0)
                delay(500)
                continue
            }
            // An empty list means stop: a place it has is as good as none.
            camera.prefetch(if (!going) emptyList() else missing.ifEmpty { listOf(p.at) }, looking != null, p.length.takeIf { going }, if (local) 1 else if (p.ahead >= 15) 4 else 1)
            delay(if (!going) 300 else if (looking == null) 2_000 else 500)
        }
    }

    /** The finger is at [ms]: asked for once it settles, so a sweep over the line asks for little. */
    fun look(ms: Long) {
        val at = ms / 1_000.0
        val camera = camera ?: return
        looking = at
        val b = place(at)
        if (b in kept || b in none) return
        asking?.cancel()
        asking = scope.launch { delay(25); if (pace?.let(::well) == true) camera.picture(at) }
    }

    /** The finger is gone. [moved]: the film goes where it was, and needs all of its network for that. */
    fun rest(moved: Boolean) {
        looking = null
        asking?.cancel()
        val camera = camera ?: return
        if (moved && !local) scope.launch { camera.prefetch(emptyList(), false, null, 0) }
    }

    /** The picture for a time, or the nearest there is while that one is on its way. */
    fun near(ms: Long): Bitmap? {
        if (count == 0) return null
        val b = place(ms / 1_000.0)
        val best = (if (b in kept) b else PicturePlaces.nearest(b, kept.keys)) ?: return null
        return ready.get(best) ?: kept[best]?.let { BitmapFactory.decodeByteArray(it, 0, it.size) }?.also { ready.put(best, it) }
    }

    /** The very picture for a time is there, and not just one near it. */
    fun has(ms: Long): Boolean = count > 0 && place(ms / 1_000.0) in kept

    fun close() {
        work.forEach { it.cancel() }; work.clear(); asking?.cancel()
        camera?.stop(); camera = null
        shows = false; pace = null; looking = null; name = null; count = 0
        kept.clear(); none.clear(); ready.evictAll()
    }

    private fun bucket(s: Double) = (s / 2).roundToInt()
    /** The place whose picture stands for a time. */
    private fun place(s: Double) = bucket(camera?.place(s) ?: s)

    private companion object {
        private var shelf: PictureShelf? = null
        fun shelf(context: Context): PictureShelf = synchronized(this) { shelf ?: PictureShelf(context.cacheDir.resolve("film-pictures")).also { shelf = it } }
    }
}
