package app.harbor.phone.pages.player

import android.content.Context
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Rect
import android.graphics.Typeface
import android.text.Layout
import android.text.SpannableStringBuilder
import android.text.Spanned
import android.text.style.LineHeightSpan
import android.view.Gravity
import android.view.SurfaceView
import android.view.ViewGroup.LayoutParams.MATCH_PARENT
import android.widget.FrameLayout
import androidx.annotation.OptIn
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.viewinterop.AndroidView
import androidx.core.content.res.ResourcesCompat
import androidx.media3.common.C
import androidx.media3.common.text.Cue
import androidx.media3.common.util.UnstableApi
import androidx.media3.ui.AspectRatioFrameLayout
import androidx.media3.ui.CaptionStyleCompat
import androidx.media3.ui.SubtitleView
import app.harbor.core.subtitles.SubtitleLook
import app.harbor.core.subtitles.withoutNotes
import app.harbor.phone.R
import app.harbor.phone.player.FilmModel
import kotlin.math.roundToInt

/** The Mac's measures are of so many lines, and small on a phone. */
private const val LINES = 720
private const val PHONE = 1.35

/**
 * Plain lines as the profile has them: at its side, with its room between them. Two that are said at once
 * would be written over each other, so they become one. Those with a place of their own stay there.
 */
@OptIn(UnstableApi::class)
/** The lines without their notes; one that was only a note goes. */
internal fun List<Cue>.bare(): List<Cue> = mapNotNull { c ->
    val said = c.text?.toString() ?: return@mapNotNull c
    val left = withoutNotes(said)
    if (left == said) c else left.takeIf { it.isNotEmpty() }?.let { c.buildUpon().setText(it).build() }
}

internal fun List<Cue>.laid(look: SubtitleLook, room: Float): List<Cue> {
    // WebVTT says of a line at the bottom that it is at the bottom.
    val (plain, placed) = partition { it.text != null && (it.line == Cue.DIMEN_UNSET || (it.lineType == Cue.LINE_TYPE_NUMBER && it.line == -1f)) && (it.position == Cue.DIMEN_UNSET || it.position == 0.5f) }
    if (plain.isEmpty()) return this
    val words = SpannableStringBuilder()
    plain.forEach { if (words.isNotEmpty()) words.append('\n'); words.append(it.text) }
    if (room != 0f) words.setSpan(Room(room.roundToInt()), 0, words.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
    val cue = Cue.Builder().setText(words)
    when (look.alignX) {
        "left" -> cue.setPosition(EDGE).setPositionAnchor(Cue.ANCHOR_TYPE_START).setTextAlignment(Layout.Alignment.ALIGN_NORMAL)
        "right" -> cue.setPosition(1 - EDGE).setPositionAnchor(Cue.ANCHOR_TYPE_END).setTextAlignment(Layout.Alignment.ALIGN_OPPOSITE)
    }
    return placed + cue.build()
}

/** How far the words stand over the lower edge, in shares of the height, where [covered] of it is under the controls. */
internal fun SubtitleLook.raise(covered: Float): Float {
    val own = (marginY / 100).toFloat()
    return if (liftsAboveControls && covered > 0) maxOf(own, covered + 0.02f).coerceAtMost(0.9f) else own
}

/** From the screen's side, past the camera. */
private const val EDGE = 0.06f

/** More room, or less, under every line but the last. */
private class Room(private val px: Int) : LineHeightSpan {
    override fun chooseHeight(text: CharSequence, start: Int, end: Int, from: Int, height: Int, metrics: Paint.FontMetricsInt) {
        if (end >= text.length) return
        metrics.descent += px; metrics.bottom += px
    }
}

/**
 * The picture on a surface of its own, so that HDR reaches the screen as it is; styled and drawn
 * subtitles in its frame, plain ones over the whole screen.
 */
@OptIn(UnstableApi::class)
internal class FilmScreen(context: Context, private val film: FilmModel) : FrameLayout(context) {
    private val frame = AspectRatioFrameLayout(context)
    private val surface = SurfaceView(context)
    private val drawn = SubtitleView(context)
    private val written = SubtitleView(context)
    /** Where the picture stands, for the small window to grow from. */
    var moved: ((Rect) -> Unit)? = null

    init {
        setBackgroundColor(Color.TRANSPARENT)
        frame.addView(surface, MATCH_PARENT, MATCH_PARENT)
        frame.addView(film.player.styled.view(), MATCH_PARENT, MATCH_PARENT)
        frame.addView(drawn, MATCH_PARENT, MATCH_PARENT)
        addView(frame, LayoutParams(MATCH_PARENT, MATCH_PARENT, Gravity.CENTER))
        addView(written, MATCH_PARENT, MATCH_PARENT)
        frame.addOnLayoutChangeListener { v, _, _, _, _, _, _, _, _ -> Rect().let { if (v.getGlobalVisibleRect(it) && !it.isEmpty) moved?.invoke(it) } }
        film.exo.setVideoSurfaceView(surface)
    }

    fun leave() { film.exo.clearVideoSurfaceView(surface) }

    fun shape(width: Int, height: Int, pixel: Float, fills: Boolean) {
        if (width > 0 && height > 0) frame.setAspectRatio(width * pixel / height)
        frame.resizeMode = if (fills) AspectRatioFrameLayout.RESIZE_MODE_ZOOM else AspectRatioFrameLayout.RESIZE_MODE_FIT
    }

    fun look(l: SubtitleLook) {
        val face = when (l.font) {
            "system" -> Typeface.create(Typeface.SANS_SERIF, if (l.bold) Typeface.BOLD else Typeface.NORMAL)
            "serif" -> Typeface.create(Typeface.SERIF, if (l.bold) Typeface.BOLD else Typeface.NORMAL)
            else -> runCatching { ResourcesCompat.getFont(context, if (l.bold) R.font.inter_bold else R.font.inter_semibold) }.getOrNull() ?: Typeface.DEFAULT
        }
        val box = l.style == "box"
        written.setStyle(CaptionStyleCompat(
            SubtitleLook.color(l.color, l.opacity), if (box) SubtitleLook.color(l.boxColor, l.boxOpacity) else Color.TRANSPARENT, Color.TRANSPARENT,
            when { l.borderSize > 0 -> CaptionStyleCompat.EDGE_TYPE_OUTLINE; l.style == "shadow" -> CaptionStyleCompat.EDGE_TYPE_DROP_SHADOW; else -> CaptionStyleCompat.EDGE_TYPE_NONE },
            SubtitleLook.color(l.borderColor, l.opacity), face,
        ))
        written.setApplyEmbeddedFontSizes(false)
        // The Mac's sizes are of 720 lines; on a phone that is small, so half as much again.
        written.setFractionalTextSize((l.scale(32.0) / LINES * PHONE).toFloat(), true)
        film.player.styled.scale(if (l.keepsOwnSize) 1f else l.scale(1.0).toFloat())
    }

    /** [raise]: how far the words stand over the lower edge, in shares of the height. */
    fun cues(list: List<Cue>, look: SubtitleLook, raise: Float, shown: Boolean, bare: Boolean = false, left: Int = 0, right: Int = 0) {
        val (pictures, texts) = list.partition { it.bitmap != null }
        drawn.setCues(if (shown) pictures else emptyList())
        written.setPadding(left, 0, right, 0)
        written.setBottomPaddingFraction(raise)
        written.setCues(if (shown) texts.let { if (bare) it.bare() else it }.laid(look, (look.spacing / LINES * PHONE * height).toFloat()) else emptyList())
    }
}

/**
 * [covered]: how many pixels at the foot are under the controls. [between]: the room among them, for a screen of that size,
 * where the words are clear of the buttons in the middle too; without it they stand over all of them.
 */
@OptIn(UnstableApi::class)
@Composable
internal fun FilmView(film: FilmModel, covered: Float, between: (IntSize) -> Between?, modifier: Modifier = Modifier, moved: (Rect) -> Unit) {
    val context = LocalContext.current
    val view = remember(film) { FilmScreen(context, film).also { it.moved = moved } }
    DisposableEffect(film) { onDispose { view.leave() } }
    val look = film.settings.look
    var place by remember { mutableStateOf(IntSize.Zero) }
    val beside = between(place).takeIf { look.liftsAboveControls }
    val raise by animateFloatAsState(look.raise(if (place.height > 0) (beside?.under ?: covered) / place.height else 0f), move(QUICK), label = "raise")
    // A film that is prepared anew has another renderer for its styled subtitles.
    val tracks = film.picker?.tracks
    val shown = !film.inWindow || film.settings.windowShowsSubtitles
    AndroidView({ view }, modifier.onSizeChanged { place = it }) {
        it.shape(film.size.width, film.size.height, film.size.pixelWidthHeightRatio, film.fills && !film.inWindow)
        if (tracks != null) it.look(look)
        // Notes for the hard of hearing go from the words of the track that is up, where they can be told apart.
        val track = film.picker?.text?.let { (g, i) -> g.getTrackFormat(i) }
        val bare = look.hidesNotes(track?.language, forced = track != null && track.selectionFlags and C.SELECTION_FLAG_FORCED != 0)
        it.cues(film.cues, look, raise, shown, bare, beside?.left ?: 0, beside?.right ?: 0)
    }
}
