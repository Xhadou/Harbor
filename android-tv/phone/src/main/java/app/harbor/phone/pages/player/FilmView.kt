package app.harbor.phone.pages.player

import android.content.Context
import android.graphics.Color
import android.graphics.Rect
import android.graphics.Typeface
import android.view.Gravity
import android.view.SurfaceView
import android.view.ViewGroup.LayoutParams.MATCH_PARENT
import android.widget.FrameLayout
import androidx.annotation.OptIn
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.viewinterop.AndroidView
import androidx.core.content.res.ResourcesCompat
import androidx.media3.common.text.Cue
import androidx.media3.common.util.UnstableApi
import androidx.media3.ui.AspectRatioFrameLayout
import androidx.media3.ui.CaptionStyleCompat
import androidx.media3.ui.SubtitleView
import app.harbor.core.subtitles.SubtitleLook
import app.harbor.phone.R
import app.harbor.phone.player.FilmModel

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
        val face = runCatching { ResourcesCompat.getFont(context, if (l.bold) R.font.inter_bold else R.font.inter_semibold) }.getOrNull() ?: Typeface.DEFAULT
        val box = l.style == "box"
        written.setStyle(CaptionStyleCompat(
            SubtitleLook.color(l.color, l.opacity), if (box) SubtitleLook.color(l.boxColor, l.boxOpacity) else Color.TRANSPARENT, Color.TRANSPARENT,
            when { l.borderSize > 0 -> CaptionStyleCompat.EDGE_TYPE_OUTLINE; l.style == "shadow" -> CaptionStyleCompat.EDGE_TYPE_DROP_SHADOW; else -> CaptionStyleCompat.EDGE_TYPE_NONE },
            SubtitleLook.color(l.borderColor, l.opacity), face,
        ))
        written.setApplyEmbeddedFontSizes(false)
        // The Mac's sizes are of 720 lines; on a phone that is small, so half as much again.
        written.setFractionalTextSize((l.scale(32.0) / 720 * 1.35).toFloat(), true)
    }

    /** [raise]: how far the words stand over the lower edge, in shares of the height. */
    fun cues(list: List<Cue>, raise: Float, shown: Boolean) {
        val (pictures, texts) = list.partition { it.bitmap != null }
        drawn.setCues(if (shown) pictures else emptyList())
        written.setBottomPaddingFraction(raise)
        written.setCues(if (shown) texts else emptyList())
    }
}

@OptIn(UnstableApi::class)
@Composable
internal fun FilmView(film: FilmModel, lifted: Boolean, modifier: Modifier = Modifier, moved: (Rect) -> Unit) {
    val context = LocalContext.current
    val view = remember(film) { FilmScreen(context, film).also { it.moved = moved } }
    DisposableEffect(film) { onDispose { view.leave() } }
    val look = film.settings.look
    val raise by animateFloatAsState((1 - look.position(if (lifted) 0.3 else 0.0, null, styled = false) / 100).toFloat(), move(QUICK), label = "raise")
    val shown = !film.inWindow || film.settings.windowShowsSubtitles
    AndroidView({ view }, modifier) {
        it.shape(film.size.width, film.size.height, film.size.pixelWidthHeightRatio, film.fills && !film.inWindow)
        it.look(look)
        it.cues(film.cues, raise, shown)
    }
}
