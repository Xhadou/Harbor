package app.harbor.tv

import android.graphics.BitmapFactory
import app.harbor.core.usage.Meter
import app.harbor.core.usage.UsageBook
import app.harbor.core.usage.labelled
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import okhttp3.Request
import org.schabi.newpipe.extractor.stream.Frameset

/*
 * Most trailers are a wide film letterboxed into a 16:9 frame: the black bars are in the picture
 * itself, so a trailer playing as scenery is enlarged past them. How far depends on the trailer
 * (some have none), and is measured from the preview frames YouTube keeps of the whole video,
 * before it starts, so nothing re-zooms in front of anyone.
 */

/**
 * 2.39:1 in a 16:9 frame fills it at about 1.34×. At 1.3 a sliver of bar stayed along the top
 * of the screen, a hard dark line over the page; 1.36 takes it all, with a little to spare.
 * The most a trailer is ever enlarged, and what one that can't be measured gets.
 */
internal const val LETTERBOX_ZOOM = 1.36f

/** Fewer preview frames than this with anything in them say too little about a trailer. */
private const val ENOUGH_FRAMES = 8

/**
 * The share of a preview frame's height that each black bar takes, or null for a frame with
 * nothing in it. Only what both ends have counts: a dark sky or a title over one bar is not bar.
 */
internal fun frameBar(argb: IntArray, width: Int, height: Int): Float? {
    fun lit(y: Int): Boolean {
        var bright = 0
        for (x in 0 until width) {
            val c = argb[y * width + x]
            if (maxOf(c shr 16 and 0xFF, c shr 8 and 0xFF, c and 0xFF) > 28) bright++
        }
        return bright > width * 3 / 100
    }
    val top = (0 until height).firstOrNull(::lit) ?: return null
    val bottom = height - 1 - (height - 1 downTo 0).first(::lit)
    return minOf(top, bottom).toFloat() / height
}

/**
 * One trailer's bar, from its frames': the middle one. Trailers open on full-frame cards, which
 * read as no bar, and cut to dark shots, which read as more: neither is most of a trailer.
 */
internal fun trailerBar(bars: List<Float>): Float? =
    bars.takeIf { it.size >= ENOUGH_FRAMES }?.sorted()?.let { it[(it.size - 1) / 2] }

/** How far to enlarge a picture of [videoAspect] to lose a [bar] measured on 16:9 preview frames. */
fun barZoom(bar: Float?, videoAspect: Float): Float {
    if (bar == null) return LETTERBOX_ZOOM
    // The preview frames pad a stream wider than theirs with bars the stream itself lacks.
    val padding = ((1f - (16f / 9f) / videoAspect) / 2f).coerceAtLeast(0f)
    val own = (bar - padding) / (1f - 2f * padding)
    // Under half a preview row is no bar. Over it, one row more than measured: a sliver shows.
    if (own < 0.5f / 90f) return 1f
    return (1f / (1f - 2f * (own + 1f / 90f))).coerceAtMost(LETTERBOX_ZOOM)
}

/** [trailerBar] of a video's preview frames: three sheets spread across it, 25 frames each. */
internal suspend fun measureBar(levels: List<Frameset>): Float? = withContext(Dispatchers.IO) {
    runCatching {
        val level = levels.filter { it.frameHeight in 1..90 }.maxByOrNull { it.frameHeight } ?: return@runCatching null
        val sheets = level.urls.let { u -> if (u.size <= 3) u else listOf(u.first(), u[u.size / 2], u[u.size - 2]) }
        val client = Net.client.newBuilder().callTimeout(2, TimeUnit.SECONDS).build().labelled(Meter.Label(UsageBook.Kind.trailer))
        val bars = sheets.flatMap { url ->
            val bytes = client.newCall(Request.Builder().url(url).build()).execute().use { r -> r.body?.bytes().takeIf { r.isSuccessful } }
            val sheet = bytes?.let { BitmapFactory.decodeByteArray(it, 0, it.size) } ?: return@flatMap emptyList<Float>()
            val w = level.frameWidth
            val h = level.frameHeight
            val frame = IntArray(w * h)
            buildList {
                for (y in 0..sheet.height - h step h) for (x in 0..sheet.width - w step w) {
                    sheet.getPixels(frame, 0, w, x, y, w, h)
                    frameBar(frame, w, h)?.let(::add)
                }
            }.also { sheet.recycle() }
        }
        trailerBar(bars)
    }.onFailure { android.util.Log.w("HarborTV", "trailer preview frames: ${it.forLog()}") }.getOrNull()
}
