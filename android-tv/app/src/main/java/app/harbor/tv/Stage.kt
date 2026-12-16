package app.harbor.tv

import androidx.compose.runtime.derivedStateOf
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
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import coil.request.ImageRequest
import kotlinx.coroutines.async
import kotlinx.coroutines.asCoroutineDispatcher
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
    /** Kept but not drawn: a screen that covers everything (the player) is on top. */
    var hidden by mutableStateOf(false)
    /** The pictures the focus can move to next: made while it rests. */
    var ahead by mutableStateOf(Ahead())
}

/** `beside`: the cards either side, made after a short rest; `across`: those above and below, after a longer one. */
data class Ahead(val beside: List<String> = emptyList(), val across: List<String> = emptyList())

/**
 * The stage's pictures, made (decoded and shaded) once and kept: the one on show and those the
 * focus can move to next, made ahead while it rests. A move then finds its picture ready, and it
 * comes in with the words every time; made only when asked for, it took up to two seconds on the
 * test TV, most of them reading and shading it. Kept apart from Coil's memory cache, 28 MB there:
 * five stage pictures filled it and pushed the cards' own pictures out. Used on the main thread only.
 */
internal object StagePictures {
    private const val KEEP = 6
    private val made = object : LinkedHashMap<String, androidx.compose.ui.graphics.ImageBitmap>(KEEP, 0.75f, true) {
        override fun removeEldestEntry(eldest: MutableMap.MutableEntry<String, androidx.compose.ui.graphics.ImageBitmap>?) = size > KEEP
    }
    private val making = HashMap<String, kotlinx.coroutines.Deferred<androidx.compose.ui.graphics.ImageBitmap?>>()
    // Not a screen's: a picture half made when the focus moves on is still finished and kept.
    private val scope = kotlinx.coroutines.CoroutineScope(kotlinx.coroutines.SupervisorJob() + kotlinx.coroutines.Dispatchers.Main.immediate)
    // Pictures made ahead are made one at a time on a thread of low priority: the moving cards come first.
    private val early = java.util.concurrent.Executors.newSingleThreadExecutor { r ->
        Thread({ android.os.Process.setThreadPriority(android.os.Process.THREAD_PRIORITY_BACKGROUND); r.run() }, "stage-ahead")
    }.asCoroutineDispatcher()

    fun ready(url: String) = made[url]
    fun isMaking(url: String) = url in making

    /** The picture, made now unless it is made or being made already. `ahead`: not wanted yet. */
    suspend fun make(context: android.content.Context, url: String, fx: Fx, ahead: Boolean = false): androidx.compose.ui.graphics.ImageBitmap? {
        made[url]?.let { return it }
        val job = making[url] ?: scope.async(start = kotlinx.coroutines.CoroutineStart.LAZY) {
            try {
                val request = stageRequest(context.applicationContext, url, fx).let { if (ahead) it.newBuilder().dispatcher(early).build() else it }
                val result = coil.Coil.imageLoader(context).execute(request)
                val bitmap = ((result as? coil.request.SuccessResult)?.drawable as? android.graphics.drawable.BitmapDrawable)?.bitmap
                bitmap?.asImageBitmap()?.also { made[url] = it }
            } finally { making.remove(url) }
        }.also { making[url] = it; it.start() }
        return job.await()
    }
}

/** Sets the stage while the calling screen is shown. */
@Composable
fun StageOf(image: String?, dim: Float = 0f, trailer: Meta? = null, trailerWaitMs: Long = 2_500L, paused: Boolean = false, drift: Boolean = false) {
    // A screen kept underneath another says nothing; coming back, this runs again.
    if (LocalOffstage.current) return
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

/**
 * Leaves the stage's picture where it is, held still, for a screen that covers it: the player.
 * The way back then finds the title's artwork in place instead of waiting for it again. No
 * trailer is kept under it: one film at a time has the decoder.
 */
@Composable
fun StageHeld() {
    androidx.compose.runtime.SideEffect {
        if (Stage.trailer != null) Stage.trailer = null
        if (!Stage.paused) Stage.paused = true
        if (Stage.drift) Stage.drift = false
    }
}

/** A picture on the stage: it goes up once it is made, so a slow picture never shows as a gap. */
private class Layer(val url: String, val picture: androidx.compose.ui.graphics.ImageBitmap) { val alpha = Animatable(0f); val zoom = Animatable(1f) }

/** The stage itself: drawn once, under every screen. */
@Composable
fun StageLayer() {
    val fx = LocalFx.current
    val context = LocalContext.current
    val layers = remember { mutableStateListOf<Layer>() }
    val wanted = Stage.image
    val lastWant = remember { longArrayOf(0L) }
    // A new picture goes on top at 0 and fades in once it is made; those under it go once it is in.
    LaunchedEffect(wanted) {
        if (wanted == null) {
            layers.forEach { l -> l.alpha.animateTo(0f, tween(fx.crossfadeMs * 2)) }
            layers.clear()
            return@LaunchedEffect
        }
        val now = android.os.SystemClock.uptimeMillis()
        val moving = now - lastWant[0] < STAGE_SETTLE_MS
        lastWant[0] = now
        if (layers.lastOrNull()?.url == wanted) return@LaunchedEffect
        // A picture made ahead is ready now. One still to make is made at once after a rest;
        // moving fast along a row, only the card rested on is made.
        val picture = StagePictures.ready(wanted) ?: run {
            if (moving && !StagePictures.isMaking(wanted)) delay(STAGE_SETTLE_MS)
            StagePictures.make(context, wanted, fx)
        } ?: return@LaunchedEffect
        // It goes up as the card's own move ends, while the words are coming in: a picture changing
        // under the moving cards has the whole screen redrawn on every frame of the move, and on
        // the test TV half of those frames came late (from 200 ms too); from 300 ms they come as
        // before. Made ahead, it is never later than this.
        delay((STAGE_IN_MS - (android.os.SystemClock.uptimeMillis() - now)).coerceAtLeast(0L))
        layers.removeAll { it.url == wanted }
        layers.add(Layer(wanted, picture))
        while (layers.size > 3) layers.removeAt(0)
    }
    // Once the focus rests and its own picture is up, the ones it can move to next are made, in
    // turn: along the row first; up and down only once it has stopped moving along the row.
    val ahead = Stage.ahead
    LaunchedEffect(ahead) {
        delay(STAGE_SETTLE_MS)
        Stage.image?.takeIf { StagePictures.isMaking(it) }?.let { StagePictures.make(context, it, fx) }
        for (u in ahead.beside) StagePictures.make(context, u, fx, ahead = true)
        delay(AHEAD_ACROSS_MS)
        for (u in ahead.across) StagePictures.make(context, u, fx, ahead = true)
    }
    val dim = animateFloatAsState(Stage.dim, tween(fx.crossfadeMs * 2, easing = FastOutSlowInEasing), label = "stageDim")
    Box(Modifier.fillMaxSize().drawWithContent { if (!Stage.hidden) drawContent() }.background(H.bg)) {
        layers.forEach { l ->
            // By the layer itself: coming back to a picture puts a new layer of it on top.
            key(l) {
                val top = l === layers.lastOrNull()
                LaunchedEffect(top) {
                    if (top) {
                        l.alpha.animateTo(1f, tween(fx.stageFadeMs, easing = LinearEasing))
                        layers.removeAll { it !== l }
                    }
                }
                // The slow move: one scale of one picture, a single textured quad a frame, cheap on every GPU.
                LaunchedEffect(top, Stage.drift) {
                    if (!top) return@LaunchedEffect
                    if (Stage.drift) l.zoom.animateTo(1.07f, tween(DRIFT_MS, easing = LinearEasing))
                    else l.zoom.animateTo(1f, tween(fx.stageFadeMs * 2, easing = FastOutSlowInEasing))
                }
                androidx.compose.foundation.Image(
                    l.picture, null,
                    Modifier.fillMaxSize().graphicsLayer {
                        // A slow drift while it comes in, as the Apple TV app's artwork settles.
                        val settle = if (fx.stageDrift) 0.04f * (1f - l.alpha.value) else 0f
                        val s = l.zoom.value + settle
                        scaleX = s; scaleY = s
                        // The picture's fade, read while drawing: as an argument it composed every frame.
                        alpha = l.alpha.value
                        compositingStrategy = CompositingStrategy.ModulateAlpha
                        // Grows from the top right, where the picture is whole, not from under the words.
                        transformOrigin = androidx.compose.ui.graphics.TransformOrigin(0.7f, 0.3f)
                    },
                    contentScale = ContentScale.Crop,
                )
            }
        }
        val mostlyDim by remember { derivedStateOf { dim.value > 0.5f } }
        val dimmed by remember { derivedStateOf { dim.value > 0f } }
        Stage.trailer?.let { m ->
            key(m.id) {
                TrailerLayer(m, waitMs = Stage.trailerWaitMs, maxHeight = Trailers.bigHeight, paused = Stage.paused || mostlyDim) { on -> Stage.playing = on }
            }
        }
        DisposableEffect(Unit) { onDispose { Stage.playing = false } }
        // A trailer has no shade painted in: while one plays, the same shade is drawn over it.
        val trailerShade = animateFloatAsState(if (Stage.playing) 1f else 0f, tween(fx.crossfadeMs * 2), label = "trailerShade")
        val shaded by remember { derivedStateOf { trailerShade.value > 0f } }
        // One small picture of the shade, stretched: a single textured quad, which every GPU
        // here draws cheaply, where two full-screen gradients cost the oldest one dearly. The
        // picture's own shade, in its own colour: the trailer takes the picture's place and
        // nothing else changes, the rows still sitting on the film instead of on a black band.
        // Made only while a trailer shows: moving across cards changes the picture far more often.
        if (shaded) {
            val tint = Stage.image?.let { ShadeTints[it] } ?: H.bg.toArgb()
            val shade = remember(tint) { trailerShade(tint) }
            Box(
                Modifier.fillMaxSize().drawBehind {
                    drawImage(shade, dstSize = androidx.compose.ui.unit.IntSize(size.width.toInt(), size.height.toInt()), alpha = trailerShade.value, filterQuality = androidx.compose.ui.graphics.FilterQuality.Low)
                },
            )
        }
        if (dimmed) Box(
            Modifier.fillMaxSize()
                .graphicsLayer { alpha = dim.value; compositingStrategy = CompositingStrategy.ModulateAlpha }
                .background(H.bg.copy(alpha = 0.86f)),
        )
    }
}

private fun stageRequest(context: android.content.Context, url: String, fx: Fx): ImageRequest {
    val ambient = url.startsWith(AMBIENT)
    return ImageRequest.Builder(context).data(url.removePrefix(AMBIENT))
        .size(if (ambient) 400 else if (fx.imageScale > 1f) 1920 else 1280, if (ambient) 600 else if (fx.imageScale > 1f) 1080 else 720)
        // The shade is painted into the picture once, as it loads: free on every frame after.
        .transformations(if (ambient) AmbientWash(url) else StageShade(url))
        // Kept by [StagePictures] instead.
        .memoryCachePolicy(coil.request.CachePolicy.DISABLED).build()
}

/**
 * The stage's picture once more, over something that is not ready to be seen: the player keeps
 * the title's artwork up, darkened, until its first frame is on screen, then lets it go. The
 * stage's own picture, so it is ready made; one quad, its darkening a colour filter.
 */
@Composable
internal fun StageCurtain(image: String?, visible: Boolean) {
    val fx = LocalFx.current
    val context = LocalContext.current
    val alpha by animateFloatAsState(if (visible) 1f else 0f, tween(if (visible) 0 else fx.stageFadeMs + 240, easing = LinearEasing), label = "curtain")
    if (image == null || alpha == 0f) return
    val picture by androidx.compose.runtime.produceState(StagePictures.ready(image), image) { if (value == null) value = StagePictures.make(context, image, fx) }
    val darker = remember { androidx.compose.ui.graphics.ColorFilter.colorMatrix(androidx.compose.ui.graphics.ColorMatrix().apply { setToScale(0.56f, 0.56f, 0.56f, 1f) }) }
    picture?.let { androidx.compose.foundation.Image(it, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop, alpha = alpha, colorFilter = darker) }
}

/** The trailer shade's stops as position, strength pairs: across the picture, and down it. */
private val ShadeAcross = floatArrayOf(0f, 0.86f, 0.36f, 0.6f, 0.72f, 0f)
private val ShadeDown = floatArrayOf(0f, 0.4f, 0.2f, 0f, 0.32f, 0f, 0.58f, 0.42f, 0.84f, 0.86f, 1f, 1f)

/** The strength at `t` of `stops` (position, strength pairs in order), straight between them. */
internal fun ramp(t: Float, stops: FloatArray): Float {
    if (t <= stops[0]) return stops[1]
    var i = 2
    while (i < stops.size) {
        val x1 = stops[i]
        if (t <= x1) {
            val x0 = stops[i - 2]; val a0 = stops[i - 1]
            return a0 + (stops[i + 1] - a0) * (t - x0) / (x1 - x0)
        }
        i += 2
    }
    return stops[stops.size - 1]
}

/**
 * The shade over a playing trailer: the stage picture's own ([StageShade]'s stops, in its
 * colour `tint`), so the film sits under the words and the rows exactly as its picture did.
 * Small, and smooth once stretched with filtering.
 */
private fun trailerShade(tint: Int): androidx.compose.ui.graphics.ImageBitmap {
    val w = 96; val h = 54
    val px = IntArray(w * h)
    val rgb = tint and 0xFFFFFF
    // One value a column and one a row. Nothing here may allocate per pixel: tens of thousands of
    // small objects on every card set this TV collecting garbage in the middle of each movement.
    val across = FloatArray(w) { ramp(it / (w - 1f), ShadeAcross) }
    val down = FloatArray(h) { ramp(it / (h - 1f), ShadeDown) }
    for (y in 0 until h) for (x in 0 until w) {
        val a = 1f - (1f - across[x]) * (1f - down[y])
        px[y * w + x] = ((a * 255).toInt().coerceIn(0, 255) shl 24) or rgb
    }
    return android.graphics.Bitmap.createBitmap(px, w, h, android.graphics.Bitmap.Config.ARGB_8888).asImageBitmap()
}

/** How long a picture must stay wanted before it is fetched: one move along a row is about 200 ms. */
private const val STAGE_SETTLE_MS = 260L
/** When after the focus moves its picture starts coming in. */
private const val STAGE_IN_MS = 300L

/** How much longer the focus must rest before the pictures of the rows above and below are made. */
private const val AHEAD_ACROSS_MS = 700L

/** How long the slow move takes: long enough that it is felt more than seen. */
private const val DRIFT_MS = 24_000

/**
 * The stage's shade, painted into the picture once as it loads, so it costs nothing per frame.
 * Words sit on the left and rows along the foot: there the picture is softened (a blurred copy
 * of itself, as tvOS lays a material under text) and darkened toward the page's colour, so type
 * reads on any artwork, however bright or busy; the top right stays whole. The same on every
 * tier: it is made on the CPU, and the screen only ever draws the finished picture.
 */
/** The colour each stage picture's shade fades into, by its stage url, for the trailer's shade to match. */
private val ShadeTints = java.util.concurrent.ConcurrentHashMap<String, Int>()

/** `url`: the stage's name for the picture, under which its shade's colour is kept. */
private class StageShade(private val url: String) : coil.transform.Transformation {
    override val cacheKey = "harbor.stageShade.v5"
    override suspend fun transform(input: android.graphics.Bitmap, size: coil.size.Size): android.graphics.Bitmap {
        val src = if (input.config == android.graphics.Bitmap.Config.HARDWARE) input.copy(android.graphics.Bitmap.Config.ARGB_8888, false) else input
        val out = src.copy(android.graphics.Bitmap.Config.ARGB_8888, true)
        val c = android.graphics.Canvas(out)
        val w = out.width.toFloat(); val h = out.height.toFloat()
        val all = android.graphics.RectF(0f, 0f, w, h)
        val soft = softened(src)
        val spread = android.graphics.BitmapShader(soft, android.graphics.Shader.TileMode.CLAMP, android.graphics.Shader.TileMode.CLAMP)
        spread.setLocalMatrix(android.graphics.Matrix().apply { setScale(w / soft.width, h / soft.height) })
        val masked = android.graphics.Paint(android.graphics.Paint.FILTER_BITMAP_FLAG)
        // The softened copy, kept where a mask says: fully at the start of the fade, gone at its end.
        fun softWhere(x0: Float, y0: Float, x1: Float, y1: Float, stops: FloatArray) {
            // The mask and the picture as one shader: a layer for each was two more full-size
            // bitmaps for every picture on the stage.
            val mask = android.graphics.LinearGradient(x0, y0, x1, y1, intArrayOf(-0x1000000, -0x1000000, 0), stops, android.graphics.Shader.TileMode.CLAMP)
            masked.shader = android.graphics.ComposeShader(spread, mask, android.graphics.PorterDuff.Mode.DST_IN)
            c.drawRect(all, masked)
        }
        softWhere(0f, 0f, w, 0f, floatArrayOf(0f, 0.2f, 0.5f))
        softWhere(0f, h, 0f, 0f, floatArrayOf(0f, 0.14f, 0.36f))
        // The page under the picture takes a little of the picture's own colour, as the Apple TV
        // app tints its pages from the artwork, instead of every title fading into the same black.
        val bg = tintOf(src)
        ShadeTints[url] = bg
        fun a(alpha: Float) = (((alpha * 255).toInt() shl 24) or bg)
        val p = android.graphics.Paint()
        p.shader = android.graphics.LinearGradient(0f, 0f, w, 0f, intArrayOf(a(0.86f), a(0.6f), a(0f)), floatArrayOf(0f, 0.36f, 0.72f), android.graphics.Shader.TileMode.CLAMP)
        c.drawRect(all, p)
        p.shader = android.graphics.LinearGradient(0f, 0f, 0f, h, intArrayOf(a(0.4f), a(0f), a(0f), a(0.42f), a(0.86f), a(1f)), floatArrayOf(0f, 0.2f, 0.32f, 0.58f, 0.84f, 1f), android.graphics.Shader.TileMode.CLAMP)
        c.drawRect(all, p)
        return out
    }
}

/**
 * A picture blurred: shrunk to an eighth, box-blurred three times there (near enough a Gaussian),
 * and left small. Drawn back up with filtering it is smooth; the whole of it takes a few
 * milliseconds, once per picture.
 */
private fun softened(src: android.graphics.Bitmap): android.graphics.Bitmap {
    val w = (src.width / 8).coerceAtLeast(8); val h = (src.height / 8).coerceAtLeast(8)
    val small = android.graphics.Bitmap.createScaledBitmap(src, w, h, true).copy(android.graphics.Bitmap.Config.ARGB_8888, true)
    val px = IntArray(w * h)
    small.getPixels(px, 0, w, 0, 0, w, h)
    val tmp = IntArray(w * h)
    repeat(3) { boxBlur(px, tmp, w, h, 5, true); boxBlur(tmp, px, w, h, 5, false) }
    small.setPixels(px, 0, w, 0, 0, w, h)
    return small
}

/** One pass of a box blur along a line, with the edges held, by a running sum. */
private fun boxBlur(src: IntArray, dst: IntArray, w: Int, h: Int, r: Int, horizontal: Boolean) {
    val lines = if (horizontal) h else w
    val len = if (horizontal) w else h
    val n = 2 * r + 1
    for (line in 0 until lines) {
        fun at(i: Int): Int { val k = i.coerceIn(0, len - 1); return if (horizontal) src[line * w + k] else src[k * w + line] }
        var sr = 0; var sg = 0; var sb = 0
        for (i in -r..r) { val c = at(i); sr += (c shr 16) and 255; sg += (c shr 8) and 255; sb += c and 255 }
        for (i in 0 until len) {
            val v = -0x1000000 or ((sr / n) shl 16) or ((sg / n) shl 8) or (sb / n)
            if (horizontal) dst[line * w + i] = v else dst[i * w + line] = v
            val out = at(i - r); val inn = at(i + r + 1)
            sr += ((inn shr 16) and 255) - ((out shr 16) and 255)
            sg += ((inn shr 8) and 255) - ((out shr 8) and 255)
            sb += (inn and 255) - (out and 255)
        }
    }
}

/** Marks a stage picture to be shown as a wash of its colours: a poster, where a title has no wide picture. */
private const val AMBIENT = "ambient:"

/** A poster as the stage shows it: never stretched across the screen, only its colours, softly. */
internal fun ambientOf(poster: String?): String? = poster?.takeIf { it.isNotBlank() }?.let { AMBIENT + it }

/**
 * A poster boiled down to its colours and smoothed back up: the soft glow the Apple TV app puts
 * behind a title it has no wide picture for. Shrunk by halves (so every pixel counts, not the
 * few a single big step samples), blurred hard while tiny, and grown back in two steps with a
 * blur between, so no ramp between samples shows as a block. Made once as it loads, at a small
 * size; the screen scales it up smoothly for free. Then the same shade as any picture.
 */
private class AmbientWash(private val url: String) : coil.transform.Transformation {
    override val cacheKey = "harbor.ambientWash.v4"
    override suspend fun transform(input: android.graphics.Bitmap, size: coil.size.Size): android.graphics.Bitmap {
        val src = if (input.config == android.graphics.Bitmap.Config.HARDWARE) input.copy(android.graphics.Bitmap.Config.ARGB_8888, false) else input
        // The poster's upper part, where its picture is, rather than the title printed at its foot.
        var b = android.graphics.Bitmap.createBitmap(src, 0, 0, src.width, (src.height * 0.6f).toInt().coerceAtLeast(1))
        while (b.width > 80 && b.height > 48) b = android.graphics.Bitmap.createScaledBitmap(b, b.width / 2, b.height / 2, true)
        val small = blurred(android.graphics.Bitmap.createScaledBitmap(b, 40, 24, true), radius = 6)
        val mid = blurred(android.graphics.Bitmap.createScaledBitmap(small, 160, 96, true), radius = 4)
        val out = android.graphics.Bitmap.createScaledBitmap(mid, 320, 180, true).copy(android.graphics.Bitmap.Config.ARGB_8888, true)
        // Darkened, so the wash reads as light falling on the page, never as a coloured panel.
        android.graphics.Canvas(out).drawColor(android.graphics.Color.argb(96, 0x0B, 0x0C, 0x0E))
        return StageShade(url).transform(out, size)
    }
}

/** A small picture box-blurred three times each way (near enough a Gaussian), in place on a copy. */
private fun blurred(b: android.graphics.Bitmap, radius: Int): android.graphics.Bitmap {
    val out = b.copy(android.graphics.Bitmap.Config.ARGB_8888, true)
    val w = out.width; val h = out.height
    val px = IntArray(w * h); val tmp = IntArray(w * h)
    out.getPixels(px, 0, w, 0, 0, w, h)
    repeat(3) { boxBlur(px, tmp, w, h, radius, true); boxBlur(tmp, px, w, h, radius, false) }
    out.setPixels(px, 0, w, 0, 0, w, h)
    return out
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
