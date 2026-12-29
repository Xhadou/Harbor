package app.harbor.tv

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import androidx.tvprovider.media.tv.TvContractCompat
import androidx.tvprovider.media.tv.WatchNextProgram
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext

/*
 * The profile's Continue Watching on the TV's own home screen, in the launcher's Play Next
 * row (Android 8 and later), so a show resumes without opening Harbor first. A program opens
 * the title's page in Harbor, once a profile is picked.
 */

/** A title the launcher asked to open. */
data class TitleLink(val type: String, val id: String, val name: String, val videoId: String?)

object PlayNext {
    private const val SCHEME = "harbor-tv"
    private const val MAX = 10
    private val writes = Mutex()

    fun link(item: LibItem): Uri = Uri.Builder().scheme(SCHEME).authority("title")
        .appendPath(item.type).appendPath(item._id)
        .appendQueryParameter("name", item.name)
        .apply { item.state?.video_id?.takeIf { it != item._id }?.let { appendQueryParameter("video", it) } }
        .build()

    fun parse(uri: Uri?): TitleLink? {
        if (uri?.scheme != SCHEME || uri.host != "title") return null
        val (type, id) = uri.pathSegments.takeIf { it.size == 2 } ?: return null
        return TitleLink(type, id, uri.getQueryParameter("name").orEmpty(), uri.getQueryParameter("video"))
    }

    /**
     * Makes Harbor's programs in the row match `items`, newest first: new ones added, the rest
     * updated, ones no longer there removed. One the viewer took off the row stays off until the
     * title is watched again. An empty list clears the row (a profile with a PIN, a sign-out).
     */
    suspend fun publish(context: Context, items: List<LibItem>) = withContext(Dispatchers.IO) {
        writes.withLock {
            runCatching {
                val resolver = context.contentResolver
                val ours = mutableMapOf<String, WatchNextProgram>()
                resolver.query(TvContractCompat.WatchNextPrograms.CONTENT_URI, WatchNextProgram.PROJECTION, null, null, null)?.use { c ->
                    while (c.moveToNext()) WatchNextProgram.fromCursor(c).let { p -> p.internalProviderId?.let { ours[it] = p } }
                }
                for (item in items.take(MAX)) {
                    val held = ours.remove(item._id)
                    val program = program(context, item).toContentValues()
                    when {
                        held == null -> resolver.insert(TvContractCompat.WatchNextPrograms.CONTENT_URI, program)
                        // An update leaves the old episode's progress on a program that has none now: that one is made anew.
                        held.isBrowsable && !(item.upNext && held.lastPlaybackPositionMillis > 0) ->
                            resolver.update(TvContractCompat.buildWatchNextProgramUri(held.id), program, null, null)
                        held.isBrowsable || held.lastEngagementTimeUtcMillis < item.mtimeMs -> {
                            resolver.delete(TvContractCompat.buildWatchNextProgramUri(held.id), null, null)
                            resolver.insert(TvContractCompat.WatchNextPrograms.CONTENT_URI, program)
                        }
                    }
                }
                for (p in ours.values) resolver.delete(TvContractCompat.buildWatchNextProgramUri(p.id), null, null)
                android.util.Log.i("HarborTV", "play next: ${minOf(items.size, MAX)} programs")
            }.onFailure { android.util.Log.w("HarborTV", "play next failed: $it") }
        }
    }

    private fun program(context: Context, item: LibItem): WatchNextProgram {
        val tt = imdbOf(item._id)
        val wide = tt?.let { "https://images.metahub.space/background/medium/$it/img" }
        val episode = if (item.type == "movie") null else seasonEpisode(item._id, item.state?.video_id)
        val open = Intent(context, MainActivity::class.java).setAction(Intent.ACTION_VIEW).setData(link(item))
        return WatchNextProgram.Builder()
            // An episode to start is the launcher's "next", with no place in it.
            .setWatchNextType(if (item.upNext) TvContractCompat.WatchNextPrograms.WATCH_NEXT_TYPE_NEXT else TvContractCompat.WatchNextPrograms.WATCH_NEXT_TYPE_CONTINUE)
            .setType(if (item.type == "movie") TvContractCompat.PreviewPrograms.TYPE_MOVIE else TvContractCompat.PreviewPrograms.TYPE_TV_EPISODE)
            .setTitle(item.name)
            .apply {
                episode?.let { (s, e) -> setSeasonNumber(s); setEpisodeNumber(e) }
                (wide ?: item.poster)?.let { setPosterArtUri(Uri.parse(it)) }
                setPosterArtAspectRatio(if (wide != null) TvContractCompat.PreviewPrograms.ASPECT_RATIO_16_9 else TvContractCompat.PreviewPrograms.ASPECT_RATIO_2_3)
                item.state?.takeUnless { item.upNext }?.let { st ->
                    if (st.duration > 0) setDurationMillis(st.duration.coerceAtMost(Int.MAX_VALUE.toLong()).toInt())
                    setLastPlaybackPositionMillis(st.timeOffset.coerceAtMost(Int.MAX_VALUE.toLong()).toInt())
                }
            }
            .setLastEngagementTimeUtcMillis(item.mtimeMs)
            .setInternalProviderId(item._id)
            .setIntent(open)
            .build()
    }
}
