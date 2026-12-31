package app.harbor.phone.pages.start

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.RectF
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.FilterQuality
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import app.harbor.phone.base.LocalApp
import app.harbor.phone.look.Pictures
import app.harbor.phone.look.cssColor
import app.harbor.phone.look.inlinePicture
import app.harbor.phone.look.ownPicture
import app.harbor.tv.TvProfile
import java.io.File
import kotlin.math.floor
import kotlin.math.hypot
import kotlin.math.pow
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/**
 * The colours of a profile's own picture over the whole page, dark enough for white words. Never a title's picture:
 * a PIN may stand before what that profile watches.
 */
@Composable
fun FaceWash(profile: TvProfile) {
    val context = LocalContext.current
    val own = LocalApp.current?.app?.pictures?.file(profile.syncId)
    val key = Wash.key(profile, own)
    var wash by remember { mutableStateOf(Wash.kept[key]) }
    LaunchedEffect(key) { Wash.make(context, profile, own)?.let { wash = it } }
    Box(Modifier.fillMaxSize().background(Color.Black)) {
        // The one before stays whole under the one that comes: no black between two.
        AnimatedContent(wash, Modifier.fillMaxSize(), { fadeIn(tween(500)) togetherWith fadeOut(tween(1, 500)) }, label = "wash") {
            if (it != null) Image(remember(it) { it.asImageBitmap() }, null, Modifier.fillMaxSize(), contentScale = ContentScale.FillBounds, filterQuality = FilterQuality.High)
        }
        // Its light falls from where the face stands, and is gone at the foot. The steps between leave no edge.
        Box(Modifier.fillMaxSize().drawBehind { drawRect(Brush.radialGradient(*fall, center = Offset(size.width / 2, size.height * 0.36f), radius = 640.dp.toPx())) })
    }
}

private val fall = Array(9) { i -> (i / 8f).let { t -> t to Color.Black.copy(alpha = 0.72f * t * t * (3 - 2 * t)) } }

object Wash {
    internal val kept = HashMap<String, Bitmap>()
    /** `own`: a picture from the phone's photos, and when it was put there. */
    internal fun key(p: TvProfile, own: Pair<File, Long>? = null) = "${p.syncId}|${p.color}|${p.avatar.hashCode()}|${own?.second}"

    /** Made once for each picture; ahead for whoever may be pressed. On the main thread, worked out beside it. */
    suspend fun make(context: Context, p: TvProfile, own: Pair<File, Long>? = null): Bitmap? {
        val key = key(p, own)
        kept[key]?.let { return it }
        val avatar = p.avatar
        val url = p.avatarUri ?: avatar?.takeIf { it.startsWith("http") }
        val wash = withContext(Dispatchers.Default) {
            val face = own?.let { ownPicture(it.first) } ?: avatar?.let(::inlinePicture) ?: url?.let { Pictures.get(context, it, 192) }
            large(colours(face, cssColor(p.color).toArgb())) to (face != null || url == null)
        }
        // One whose picture didn't come is asked for again the next time.
        if (wash.second) kept[key] = wash.first
        return wash.first
    }

    /** The one it comes back to stands there from the first moment; the rest goes with the page. */
    fun keepOnly(p: TvProfile?) { val id = p?.syncId; kept.keys.retainAll { it.substringBefore('|') == id } }

    private const val N = 24
    /** How light it may be anywhere, as WCAG measures it: white words have 8 to 1 on it, greyer ones more than 4.5. */
    const val LIGHTEST = 0.075f

    /** `face` over `back` as N × N dots. */
    private fun dots(face: Bitmap?, back: Int): IntArray {
        val small = Bitmap.createBitmap(N, N, Bitmap.Config.ARGB_8888)
        small.eraseColor(back)
        if (face != null) {
            val soft = if (face.config == Bitmap.Config.HARDWARE) face.copy(Bitmap.Config.ARGB_8888, false) else face
            val k = N.toFloat() / minOf(soft.width, soft.height)
            val w = soft.width * k; val h = soft.height * k
            Canvas(small).drawBitmap(soft, null, RectF((N - w) / 2, (N - h) / 2, (N + w) / 2, (N + h) / 2), Paint(Paint.FILTER_BITMAP_FLAG))
        }
        return IntArray(N * N).also { small.getPixels(it, 0, N, 0, 0, N, N) }
    }

    /** Whether a profile's colour is seen through `face`. */
    fun letsThrough(face: Bitmap): Boolean = letsThrough(dots(face, 0))

    /** Whether a twentieth of the round part or more is see-through. */
    fun letsThrough(dots: IntArray): Boolean {
        val round = dots.indices.filter { i -> hypot(i % N - (N - 1) / 2f, i / N - (N - 1) / 2f) < N / 2f - 1 }
        return round.count { dots[it] ushr 24 < 230 } * 20 >= round.size
    }

    private fun colours(face: Bitmap?, back: Int): FloatArray {
        val dots = dots(face, back)
        return washed(FloatArray(N * N * 3) { i -> (dots[i / 3] shr (16 - 8 * (i % 3)) and 255) / 255f })
    }

    /** N × N dots, three numbers each: blurred till only the colours are left, and darkened. */
    fun washed(dots: FloatArray): FloatArray {
        var px = dots
        // Three times the mean of what lies around, along and across, is as good as a real blur.
        repeat(3) {
            for ((step, line) in listOf(1 to N, N to 1)) {
                val from = px
                px = FloatArray(from.size)
                for (i in 0 until N) for (l in 0 until N) for (c in 0..2) {
                    var sum = 0f
                    for (d in -6..6) sum += from[((i + d).coerceIn(0, N - 1) * step + l * line) * 3 + c]
                    px[(i * step + l * line) * 3 + c] = sum / 13
                }
            }
        }
        for (i in 0 until N * N) {
            // Blurred, colours turn grey: some of them comes back.
            val grey = 0.2126f * px[i * 3] + 0.7152f * px[i * 3 + 1] + 0.0722f * px[i * 3 + 2]
            for (c in 0..2) px[i * 3 + c] = (grey + (px[i * 3 + c] - grey) * 1.3f).coerceIn(0f, 1f)
        }
        // Halved in on: how light a dot is doesn't follow its numbers evenly.
        fun most(by: Float) = (0 until N * N).maxOf { light(px[it * 3] * by, px[it * 3 + 1] * by, px[it * 3 + 2] * by) }
        var dim = 1f
        if (most(1f) > LIGHTEST) {
            var low = 0f; var high = 1f
            repeat(12) { val mid = (low + high) / 2; if (most(mid) > LIGHTEST) high = mid else low = mid }
            dim = low
        }
        return FloatArray(px.size) { px[it] * dim }
    }

    /** Drawn larger along soft curves, with a grain too fine to see: over a whole screen eight bits' steps would show in anything this dark. */
    private fun large(px: FloatArray): Bitmap {
        val w = 180; val h = 390
        // The four dots a place lies among, and how much of each is there (a cubic B-spline).
        fun parts(size: Int) = Array(size) { i ->
            val at = (i + 0.5f) / size * N - 0.5f; val t = at - floor(at); val u = 1 - t
            val shares = floatArrayOf(u * u * u, 3 * t * t * t - 6 * t * t + 4, 3 * u * u * u - 6 * u * u + 4, t * t * t)
            Array(4) { k -> (floor(at).toInt() + k - 1).coerceIn(0, N - 1) to shares[k] / 6 }
        }
        val across = parts(w); val down = parts(h)
        val wide = FloatArray(w * N * 3)
        for (y in 0 until N) for (x in 0 until w) for ((at, share) in across[x]) for (c in 0..2) wide[(y * w + x) * 3 + c] += px[(y * N + at) * 3 + c] * share
        var seed = 1
        val out = IntArray(w * h)
        for (y in 0 until h) for (x in 0 until w) {
            var dot = 0xFF
            for (c in 0..2) {
                var sum = 0f
                for ((at, share) in down[y]) sum += wide[(at * w + x) * 3 + c] * share
                seed = seed * 1_664_525 + 1_013_904_223
                dot = (dot shl 8) or (sum * 255 + (seed ushr 16) / 65536f).toInt().coerceIn(0, 255)
            }
            out[y * w + x] = dot
        }
        return Bitmap.createBitmap(out, w, h, Bitmap.Config.ARGB_8888)
    }

    /** Relative luminance. */
    fun light(r: Float, g: Float, b: Float): Float {
        fun line(v: Float) = if (v <= 0.04045f) v / 12.92f else ((v + 0.055f) / 1.055f).pow(2.4f)
        return 0.2126f * line(r) + 0.7152f * line(g) + 0.0722f * line(b)
    }
}
