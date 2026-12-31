package app.harbor.tv

import androidx.annotation.OptIn
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.okhttp.OkHttpDataSource
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import app.harbor.core.usage.Meter
import app.harbor.core.usage.UsageBook
import app.harbor.core.usage.labelled
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import okhttp3.Call
import okhttp3.RequestBody.Companion.toRequestBody
import org.schabi.newpipe.extractor.MediaFormat
import org.schabi.newpipe.extractor.NewPipe
import org.schabi.newpipe.extractor.ServiceList
import org.schabi.newpipe.extractor.downloader.Downloader
import org.schabi.newpipe.extractor.downloader.Request
import org.schabi.newpipe.extractor.downloader.Response
import org.schabi.newpipe.extractor.stream.Frameset
import org.schabi.newpipe.extractor.stream.StreamInfo
import org.schabi.newpipe.extractor.stream.VideoStream

/** How trailers play on their own while browsing (Settings): with their sound, without, or not at all. */
enum class TrailerMode(val label: String) { Sound("With sound"), Muted("Muted"), Off("Off") }

/**
 * Trailers, as the Mac plays them behind its hero: Stremio gives a YouTube id, and the Mac asks
 * yt-dlp for a stream. Here NewPipeExtractor does the same. The picture comes as one stream and
 * the sound as another; on a TV the trailers that play by themselves play with their sound, as
 * Netflix's and the Apple TV app's do, and a remote has no spare button to unmute them with.
 */
object Trailers {
    /** Seconds skipped at the start: trailers open on a ratings card (`heroTrailerLeadIn` on the Mac). */
    const val LEAD_IN_MS = 7_000L

    /**
     * Tallest trailer for the stage (the hero's, a title page's) and the full screen one, on every
     * tier. There it covers the panel. A card's trailer is small and stays at its tier's
     * [Fx.trailerHeight].
     *
     * 1440 where the TV decodes VP9 up to 4K in hardware: YouTube's 1080p is thinly packed, and
     * the stage enlarges its picture past the black bars ([LETTERBOX_ZOOM]), which from 1440
     * lines is one for one on a 1080 panel.
     */
    val bigHeight: Int
        get() = Device.profile?.takeIf { it.vp9Height >= 2160 && it.displayHeight >= 1080 }?.let { 1440 } ?: 1080

    /** This TV's choice, kept by [TvSettings]; read by every trailer that plays by itself. */
    var mode by mutableStateOf(TrailerMode.Sound)

    private val lock = Mutex()
    private var ready = false
    /** A trailer's picture-only stream, its best sound for when it is played full screen, and whose they are. */
    class Picked(val video: String, val audio: String?, val id: String)
    /** What YouTube serves for one id: its picture-only streams and its best sound. */
    private class Served(val pictures: List<VideoStream>, val audio: String?, val frames: List<Frameset>)
    private val found = HashMap<String, Served?>()
    private val bars = HashMap<String, Float>()

    /** The black bar baked into [ytId]'s picture ([barZoom]), or null where it can't be told. */
    suspend fun bar(ytId: String): Float? {
        bars[ytId]?.let { return it }
        val frames = served(ytId)?.frames ?: return null
        return measureBar(frames)?.also { bars[ytId] = it }
    }

    /** Everything a trailer needs of the network, counted as one. */
    private val asTrailer = Call.Factory { Net.client.labelled(Meter.Label(UsageBook.Kind.trailer)).newCall(it) }

    private object OkDownloader : Downloader() {
        override fun execute(request: Request): Response {
            val body = request.dataToSend()?.toRequestBody()
            val builder = okhttp3.Request.Builder().url(request.url()).method(request.httpMethod(), body)
            request.headers().forEach { (k, values) -> values.forEach { builder.addHeader(k, it) } }
            asTrailer.newCall(builder.build()).execute().use { r ->
                return Response(r.code, r.message, r.headers.toMultimap(), r.body?.string(), r.request.url.toString())
            }
        }
    }

    /**
     * A playable picture-only URL from the first of [ytIds] YouTube will serve here, no taller
     * than [maxHeight], or null. Several ids, as on the Mac: a trailer can be blocked in one
     * country and its re-upload not. H.264 first: every TV decodes it in hardware. Answers are
     * kept for the session, so a slide that comes round again starts at once, until YouTube
     * refuses one's links ([forget]).
     */
    suspend fun picture(ytIds: List<String>, maxHeight: Int): String? {
        for (id in ytIds) one(id, maxHeight)?.let { return it.video }
        return null
    }

    /**
     * For a trailer that plays by itself: with [sound], the first of [ytIds] that has both
     * picture and sound, else the first with a picture at all, played silent rather than not.
     */
    suspend fun forBackground(ytIds: List<String>, maxHeight: Int, sound: Boolean): Picked? {
        if (sound) withSound(ytIds, maxHeight)?.let { return it }
        for (id in ytIds) one(id, maxHeight)?.let { return Picked(it.video, null, id) }
        return null
    }

    /** The picture, with the sound laid alongside where there is one. */
    @OptIn(UnstableApi::class)
    fun source(picked: Picked, withSound: Boolean): androidx.media3.exoplayer.source.MediaSource {
        val sources = DefaultMediaSourceFactory(OkHttpDataSource.Factory(asTrailer))
        val video = sources.createMediaSource(MediaItem.fromUri(picked.video))
        val audio = picked.audio?.takeIf { withSound } ?: return video
        return androidx.media3.exoplayer.source.MergingMediaSource(video, sources.createMediaSource(MediaItem.fromUri(audio)))
    }

    /**
     * A trailer taken off the screen mid-sentence: its sound falls away over a moment instead of
     * stopping dead, then its player is let go. The picture has already gone with its view, and
     * its track is dropped at once: an old TV has room for one video decoder, and whatever took
     * this trailer's place (the full screen one, the film) failed to start while it held it.
     */
    @OptIn(UnstableApi::class)
    fun fadeAndRelease(player: ExoPlayer) {
        if (player.volume <= 0.01f || !player.isPlaying) { player.release(); return }
        player.trackSelectionParameters = player.trackSelectionParameters.buildUpon().setTrackTypeDisabled(C.TRACK_TYPE_VIDEO, true).build()
        background.launch {
            val from = player.volume
            val steps = 12
            for (i in 1..steps) { player.volume = from * (1f - i / steps.toFloat()); delay(SOUND_OUT_MS / steps) }
            player.release()
        }
    }

    /**
     * Times a trailer's links are asked for afresh after YouTube refuses them. The second ask
     * usually works; a title has been seen refused twice running.
     */
    const val ASK_AGAIN = 2

    /** How long a trailer's sound takes to come up, and to fall away. */
    const val SOUND_IN_MS = 900
    const val SOUND_OUT_MS = 320L

    /** The picture and the sound of the first of [ytIds] that has both: the Trailer button's. */
    suspend fun withSound(ytIds: List<String>, maxHeight: Int): Picked? {
        for (id in ytIds) one(id, maxHeight)?.takeIf { it.audio != null }?.let { return it }
        return null
    }

    private val background = kotlinx.coroutines.CoroutineScope(kotlinx.coroutines.SupervisorJob() + Dispatchers.Main)

    /** Looks [meta]'s trailer up ahead of time, so an opening card plays it at once. */
    suspend fun warm(meta: Meta, maxHeight: Int) {
        if (maxHeight == 0) return
        // The caller's: moving on to another card drops what had not started yet.
        withContext(Dispatchers.Default) { idsFor(meta).takeIf { it.isNotEmpty() }?.let { picture(it, maxHeight) } }
    }

    private val metaIds = java.util.concurrent.ConcurrentHashMap<String, List<String>>()

    /** The profile's TMDB key, where its Mac has one: set by the model. */
    var tmdbKey: () -> String? = { null }

    /**
     * The title's trailer ids. A catalog's entry may carry none (search results do not): then its
     * full meta is asked for, as the Mac does (`fetchMeta` in hero.tsx). A title known only to
     * TMDB (its lists' cards) is looked up by its IMDb id too, since Cinemeta's trailer is the
     * title's own where TMDB's newest is often a re-release's; failing both, TMDB's trailers.
     */
    suspend fun idsFor(meta: Meta): List<String> {
        val own = meta.trailerStreams.map { it.ytId }.filter { it.isNotBlank() }.distinct()
        if (own.isNotEmpty()) return own
        metaIds[meta.id]?.let { return it }
        val tt = imdbOf(meta.imdb_id ?: meta.id)
            ?: tmdbKey()?.let { key -> runCatching { Tmdb.imdbId(key, meta.id) }.getOrNull() }
        val cinemeta = if (tt == null) emptyList() else runCatching {
            val full = Stremio.meta(emptyList(), meta.type, tt, meta.name)
            full.trailerStreams.map { it.ytId }.filter { it.isNotBlank() }.distinct()
        }.getOrDefault(emptyList())
        val ids = cinemeta.ifEmpty { tmdbTrailers(meta) }
        metaIds[meta.id] = ids
        return ids
    }

    private suspend fun tmdbTrailers(meta: Meta): List<String> =
        tmdbKey()?.let { key -> runCatching { Tmdb.videos(key, meta).filter { it.kind == "Trailer" || it.kind == "Teaser" }.map { it.ytId }.take(4) }.getOrNull() }.orEmpty()

    /**
     * The trailer to play by itself for [meta]: its own ids first; where YouTube serves none of
     * them here (a trailer blocked in this country), TMDB's other trailers for the title.
     */
    suspend fun resolve(meta: Meta, maxHeight: Int, sound: Boolean): Picked? {
        val ids = idsFor(meta)
        if (ids.isNotEmpty()) forBackground(ids, maxHeight, sound)?.let { return it }
        val more = tmdbTrailers(meta).filter { it !in ids }
        return if (more.isEmpty()) null else forBackground(more, maxHeight, sound)
    }

    /** As [resolve], for the Trailer button: picture and sound, or nothing. */
    suspend fun resolveWithSound(meta: Meta, maxHeight: Int): Picked? {
        val ids = idsFor(meta)
        if (ids.isNotEmpty()) withSound(ids, maxHeight)?.let { return it }
        val more = tmdbTrailers(meta).filter { it !in ids }
        return if (more.isEmpty()) null else withSound(more, maxHeight)
    }

    private suspend fun one(ytId: String, maxHeight: Int): Picked? {
        val served = served(ytId) ?: return null
        val vp9Height = Device.profile?.vp9Height ?: 0
        val video = sharpest(
            served.pictures, maxHeight, { it.height }, { it.fps },
            avc = { it.codec?.startsWith("avc1") == true },
            // Plain VP9 only: its 10-bit profile is HDR, which these views do not show right.
            vp9 = { (it.codec == "vp9" || it.codec?.startsWith("vp09.00") == true) && it.height <= vp9Height },
        )
        return video?.content?.let { Picked(it, served.audio, ytId) }
    }

    /**
     * Drops what was kept for [ytId]. YouTube now and then hands out links it then refuses (403);
     * kept, they left that title without a trailer until the app was closed. Asked again, it
     * gives links that work.
     */
    suspend fun forget(ytId: String) = lock.withLock<Unit> { found.remove(ytId) }

    private suspend fun served(ytId: String): Served? = lock.withLock {
        found[ytId]?.let { return it }
        if (found.containsKey(ytId)) return null
        val answer = withContext(Dispatchers.IO) {
            runCatching {
                if (!ready) { NewPipe.init(OkDownloader); ready = true }
                val info = StreamInfo.getInfo(ServiceList.YouTube, "https://www.youtube.com/watch?v=$ytId")
                // AAC first, as H.264 first: every TV decodes it.
                val sounds = info.audioStreams.filter { it.isUrl }
                val audio = (sounds.filter { it.format == MediaFormat.M4A }.ifEmpty { sounds }).maxByOrNull { it.averageBitrate }?.content
                Served(info.videoOnlyStreams.filter { it.isUrl }, audio, info.previewFrames)
            }.onFailure { android.util.Log.w("HarborTV", "trailer $ytId: ${it.forLog()}") }.getOrNull()
        }
        found[ytId] = answer
        answer
    }
}

/**
 * The sharpest of [streams] no taller than [maxHeight], of those the TV decodes: H.264, and the
 * [vp9] it has a decoder for. Of two the same height H.264, which every TV plays best, then one
 * at up to 30 frames a second, as an old TV drops frames from a faster one. Anything else only
 * where there is neither.
 */
internal fun <T> sharpest(
    streams: List<T>, maxHeight: Int, height: (T) -> Int, fps: (T) -> Int, avc: (T) -> Boolean, vp9: (T) -> Boolean,
): T? {
    val usable = streams.filter { height(it) in 1..maxHeight }
    return usable.filter { avc(it) || vp9(it) }.ifEmpty { usable }
        .maxWithOrNull(compareBy<T> { height(it) }.thenBy { avc(it) }.thenBy { fps(it) <= 30 }.thenBy { fps(it) })
}
