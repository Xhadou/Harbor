package app.harbor.tv

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import coil.compose.AsyncImage
import coil.request.ImageRequest
import kotlinx.coroutines.delay

/**
 * The artwork behind the browsing screens, as the Apple TV app keeps one picture behind
 * everything: Home's hero, the title the focus is on, the title page. It belongs to the app,
 * not to a screen, so opening a title keeps its picture where it was while the words change
 * over it, and a change of picture crossfades instead of cutting.
 *
 * Screens say what they want with [StageOf]; a screen that sets nothing leaves the stage dark.
 */
object Stage {
    /** The picture wanted now; null fades to the page's colour. */
    var image by mutableStateOf<String?>(null)
    /** The title whose trailer may play over the picture, after [trailerWaitMs] of rest. */
    var trailer by mutableStateOf<Meta?>(null)
    var trailerWaitMs by mutableStateOf(2_500L)
    /** 0: the picture at full strength (a hero); 1: nearly gone behind the page (a list). */
    var dim by mutableFloatStateOf(0f)
    /** A trailer is on screen. */
    var playing by mutableStateOf(false)
    /** Hold the trailer still: something opened over the stage. */
    var paused by mutableStateOf(false)
    /** The picture moves in very slowly while it is on show, as a featured picture does on the Apple TV app. */
    var drift by mutableStateOf(false)
}

/** Sets the stage while the calling screen is shown. */
@Composable
fun StageOf(image: String?, dim: Float = 0f, trailer: Meta? = null, trailerWaitMs: Long = 2_500L, paused: Boolean = false, drift: Boolean = false) {
    // Set during composition's apply, so the picture is asked for in the same frame as the page.
    androidx.compose.runtime.SideEffect {
        if (Stage.image != image) Stage.image = image
        if (Stage.dim != dim) Stage.dim = dim
        if (Stage.trailer?.id != trailer?.id) Stage.trailer = trailer
        Stage.trailerWaitMs = trailerWaitMs
        if (Stage.paused != paused) Stage.paused = paused
        if (Stage.drift != drift) Stage.drift = drift
    }
}

/** A picture on the stage: it appears once it has loaded, so a slow picture never shows as a gap. */
private class Layer(val url: String) { val alpha = Animatable(0f); val zoom = Animatable(1f); var loaded by mutableStateOf(false) }

/** The stage itself: drawn once, under every screen. */
@Composable
fun StageLayer() {
    val fx = LocalFx.current
    val context = LocalContext.current
    val layers = remember { mutableStateListOf<Layer>() }
    val wanted = Stage.image
    // A new picture goes on top at 0 and fades in when it has loaded; those under it go once it is in.
    LaunchedEffect(wanted) {
        if (wanted == null) {
            layers.forEach { l -> l.alpha.animateTo(0f, tween(fx.crossfadeMs * 2)) }
            layers.clear()
            return@LaunchedEffect
        }
        if (layers.lastOrNull()?.url == wanted) return@LaunchedEffect
        // Moving fast along a row asks for a picture per card: only one that is rested on loads.
        delay(STAGE_SETTLE_MS)
        layers.removeAll { it.url == wanted }
        val l = Layer(wanted)
        layers.add(l)
        while (layers.size > 3) layers.removeAt(0)
    }
    val dim by animateFloatAsState(Stage.dim, tween(fx.crossfadeMs * 2, easing = FastOutSlowInEasing), label = "stageDim")
    Box(Modifier.fillMaxSize().background(H.bg)) {
        layers.forEach { l ->
            key(l.url) {
                val top = l === layers.lastOrNull()
                LaunchedEffect(l.loaded, top) {
                    if (!l.loaded) return@LaunchedEffect
                    if (top) {
                        // Lite has no overlapping fades: the picture under it goes first, then this one comes in.
                        if (!fx.backdropGradients) layers.filter { it !== l }.forEach { it.alpha.snapTo(0f) }
                        l.alpha.animateTo(1f, tween(fx.stageFadeMs, easing = LinearEasing))
                        layers.removeAll { it !== l }
                    }
                }
                // The slow move: one scale of one picture, a single textured quad a frame, cheap on every GPU.
                LaunchedEffect(l.loaded, top, Stage.drift) {
                    if (!l.loaded || !top) return@LaunchedEffect
                    if (Stage.drift) l.zoom.animateTo(1.07f, tween(DRIFT_MS, easing = LinearEasing))
                    else l.zoom.animateTo(1f, tween(fx.stageFadeMs * 2, easing = FastOutSlowInEasing))
                }
                val lite = !fx.backdropGradients
                val request = remember(l.url, lite) {
                    val ambient = l.url.startsWith(AMBIENT)
                    ImageRequest.Builder(context).data(l.url.removePrefix(AMBIENT))
                        .size(if (ambient) 400 else if (fx.imageScale > 1f) 1920 else 1280, if (ambient) 600 else if (fx.imageScale > 1f) 1080 else 720)
                        // The shade is painted into the picture once, as it loads: free on every frame after.
                        .transformations(if (ambient) AmbientWash(lite) else StageShade(lite)).build()
                }
                AsyncImage(
                    request, null,
                    Modifier.fillMaxSize().graphicsLayer {
                        // A slow drift while it comes in, as the Apple TV app's artwork settles.
                        val settle = if (fx.stageDrift) 0.04f * (1f - l.alpha.value) else 0f
                        val s = l.zoom.value + settle
                        scaleX = s; scaleY = s
                        // Grows from the top right, where the picture is whole, not from under the words.
                        transformOrigin = androidx.compose.ui.graphics.TransformOrigin(0.7f, 0.3f)
                    },
                    contentScale = ContentScale.Crop,
                    alpha = l.alpha.value,
                    onSuccess = { l.loaded = true },
                )
            }
        }
        Stage.trailer?.let { m ->
            key(m.id) {
                TrailerLayer(m, waitMs = Stage.trailerWaitMs, paused = Stage.paused || dim > 0.5f) { on -> Stage.playing = on }
            }
        }
        DisposableEffect(Unit) { onDispose { Stage.playing = false } }
        // A trailer has no shade painted in: while one plays, the same shade is drawn over it.
        val trailerShade by animateFloatAsState(if (Stage.playing) 1f else 0f, tween(fx.crossfadeMs * 2), label = "trailerShade")
        if (fx.backdropGradients && trailerShade > 0f) Box(Modifier.fillMaxSize().graphicsLayer { alpha = trailerShade }) {
            Box(Modifier.fillMaxSize().background(Brush.horizontalGradient(0f to H.bg.copy(alpha = 0.92f), 0.38f to H.bg.copy(alpha = 0.55f), 0.7f to Color.Transparent)))
            // Trailers burn their captions into their lowest third: that part fades fully into the page.
            Box(Modifier.fillMaxSize().background(Brush.verticalGradient(0.4f to Color.Transparent, 0.62f to H.bg.copy(alpha = 0.86f), 0.74f to H.bg)))
        }
        if (dim > 0f) Box(
            Modifier.fillMaxSize()
                .graphicsLayer { alpha = dim; compositingStrategy = CompositingStrategy.ModulateAlpha }
                .background(H.bg.copy(alpha = 0.86f)),
        )
    }
}

/** How long a picture must stay wanted before it is fetched: one move along a row is about 200 ms. */
private const val STAGE_SETTLE_MS = 260L

/** How long the slow move takes: long enough that it is felt more than seen. */
private const val DRIFT_MS = 24_000

/**
 * The stage's shade, painted into the picture: words sit on the left and rows along the foot,
 * so the picture gives way there, as the Apple TV app shades its artwork, and stays whole at the
 * top right. Lite's is darker all over, as its screens carry more words on less contrast.
 */
private class StageShade(private val lite: Boolean) : coil.transform.Transformation {
    override val cacheKey = "harbor.stageShade.v2.$lite"
    override suspend fun transform(input: android.graphics.Bitmap, size: coil.size.Size): android.graphics.Bitmap {
        val out = input.copy(android.graphics.Bitmap.Config.ARGB_8888, true)
        val c = android.graphics.Canvas(out)
        val w = out.width.toFloat(); val h = out.height.toFloat()
        // The page under the picture takes a little of the picture's own colour, as the Apple TV
        // app tints its pages from the artwork, instead of every title fading into the same black.
        val bg = tintOf(input)
        fun a(alpha: Float) = (((alpha * 255).toInt() shl 24) or bg)
        val p = android.graphics.Paint()
        if (lite) c.drawColor(a(0.28f))
        p.shader = android.graphics.LinearGradient(0f, 0f, w, 0f, intArrayOf(a(0.9f), a(0.55f), a(0f)), floatArrayOf(0f, 0.38f, 0.72f), android.graphics.Shader.TileMode.CLAMP)
        c.drawRect(0f, 0f, w, h, p)
        p.shader = android.graphics.LinearGradient(0f, 0f, 0f, h, intArrayOf(a(0f), a(0.35f), a(0.8f), a(1f)), floatArrayOf(0.3f, 0.55f, 0.82f, 1f), android.graphics.Shader.TileMode.CLAMP)
        c.drawRect(0f, 0f, w, h, p)
        return out
    }
}

/** Marks a stage picture to be shown as a wash of its colours: a poster, where a title has no wide picture. */
private const val AMBIENT = "ambient:"

/** A poster as the stage shows it: never stretched across the screen, only its colours, softly. */
internal fun ambientOf(poster: String?): String? = poster?.takeIf { it.isNotBlank() }?.let { AMBIENT + it }

/**
 * A poster boiled down to a few patches of its colour and smoothed back up: the soft glow the
 * Apple TV app puts behind a title it has no wide picture for. Made once as it loads, at a
 * small size; the screen scales it up smoothly for free. Then the same shade as any picture.
 */
private class AmbientWash(private val lite: Boolean) : coil.transform.Transformation {
    override val cacheKey = "harbor.ambientWash.v1.$lite"
    override suspend fun transform(input: android.graphics.Bitmap, size: coil.size.Size): android.graphics.Bitmap {
        val soft = if (input.config == android.graphics.Bitmap.Config.HARDWARE) input.copy(android.graphics.Bitmap.Config.ARGB_8888, false) else input
        // The poster's upper part, where its picture is, rather than the title printed at its foot.
        val crop = android.graphics.Bitmap.createBitmap(soft, 0, 0, soft.width, (soft.height * 0.6f).toInt().coerceAtLeast(1))
        val tiny = android.graphics.Bitmap.createScaledBitmap(crop, 6, 4, true)
        val out = android.graphics.Bitmap.createScaledBitmap(tiny, 320, 180, true).copy(android.graphics.Bitmap.Config.ARGB_8888, true)
        val c = android.graphics.Canvas(out)
        // Darkened, so the wash reads as light falling on the page, never as a coloured panel.
        c.drawColor(android.graphics.Color.argb(if (lite) 110 else 90, 0x0B, 0x0C, 0x0E))
        return StageShade(lite).transform(out, size)
    }
}

/** The page's colour mixed with a fifth of the picture's average, darkened: a tint, never a colour. */
private fun tintOf(b: android.graphics.Bitmap): Int {
    val small = android.graphics.Bitmap.createScaledBitmap(if (b.config == android.graphics.Bitmap.Config.HARDWARE) b.copy(android.graphics.Bitmap.Config.ARGB_8888, false) else b, 8, 8, true)
    var r = 0; var g = 0; var bl = 0
    for (x in 0 until 8) for (y in 0 until 8) { val c = small.getPixel(x, y); r += (c shr 16) and 255; g += (c shr 8) and 255; bl += c and 255 }
    r /= 64; g /= 64; bl /= 64
    // A quarter of the way to the picture's colour at 40 % strength: a 200 red lifts the page's 11 to about 28.
    fun mix(base: Int, c: Int) = (base * 0.75f + c * 0.4f * 0.25f).toInt().coerceIn(0, 255)
    return (mix(0x0B, r) shl 16) or (mix(0x0C, g) shl 8) or mix(0x0E, bl)
}
