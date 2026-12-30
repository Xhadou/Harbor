package app.harbor.phone.pages.player

import androidx.compose.ui.geometry.Rect
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.animation.core.FiniteAnimationSpec
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.PlatformTextStyle
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import app.harbor.phone.look.Text
import app.harbor.phone.look.Type
import app.harbor.phone.look.Inter
import app.harbor.phone.look.Motion
import app.harbor.phone.look.Move
import kotlin.math.roundToInt

/*
 * The player's own surfaces. The film lies on a surface of its own, which no blur can see: glass over
 * it is always a dark, see-through fill.
 */

internal val Muted = Color.White.copy(alpha = 0.64f)
internal val GlassFill = Color(0.13f, 0.13f, 0.14f, 0.72f)
internal val Pill = RoundedCornerShape(50)

internal fun words(size: Int, weight: FontWeight = FontWeight.Normal) = TextStyle(
    color = Color.White, fontFamily = Inter, fontWeight = weight, fontSize = size.sp, lineHeight = (size * 1.3f).sp, letterSpacing = Type.between(-0.011f),
    platformStyle = PlatformTextStyle(includeFontPadding = false),
)

/** The iPhone's springs by their length; a short fade where the phone's animations are off. */
@Composable
internal fun <T> move(seconds: Float): FiniteAnimationSpec<T> {
    val context = LocalContext.current
    return Motion.pick(remember(seconds) { Move(seconds) }, remember { Motion.reduced(context) })
}
internal const val QUICK = 0.26f
internal const val FILM = 0.36f

@Composable
internal fun Modifier.pressed(label: String? = null, enabled: Boolean = true, to: Float = 0.94f, go: () -> Unit): Modifier {
    val source = remember { MutableInteractionSource() }
    val down by source.collectIsPressedAsState()
    val by by animateFloatAsState(if (down) to else 1f, move(0.22f), label = "press")
    return graphicsLayer { scaleX = by; scaleY = by }.clickable(source, null, enabled, label, Role.Button, go)
}

/** A symbol to press; [size] is what the finger has, never under 48. */
@Composable
internal fun Tool(icon: ImageVector, label: String, modifier: Modifier = Modifier, size: Dp = 50.dp, drawn: Dp = 24.dp, glass: Boolean = false, enabled: Boolean = true, go: () -> Unit) = Box(
    modifier.pressed(enabled = enabled, to = 0.92f, go = go).size(size).then(if (glass) Modifier.clip(Pill).background(GlassFill) else Modifier).semantics { contentDescription = label },
    Alignment.Center,
) { Icon(icon, null, Modifier.size(drawn), Color.White) }

@Composable
internal fun Turning(size: Dp = 24.dp) = CircularProgressIndicator(Modifier.size(size), Color.White, strokeWidth = 2.dp, trackColor = Color.White.copy(alpha = 0.2f))

/** A button of words: white for the one that is meant, glass for the others. */
@Composable
internal fun WordsButton(text: String, modifier: Modifier = Modifier, white: Boolean = false, icon: ImageVector? = null, go: () -> Unit) = Row(
    modifier.pressed(go = go).heightIn(min = 48.dp).clip(Pill).background(if (white) Color.White else Color.White.copy(alpha = 0.16f)).padding(horizontal = 22.dp, vertical = 8.dp),
    Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally), Alignment.CenterVertically,
) {
    val ink = if (white) Color.Black else Color.White
    if (icon != null) Icon(icon, null, Modifier.size(20.dp), ink)
    Text(text, style = words(16, FontWeight.SemiBold), color = ink, textAlign = TextAlign.Center)
}

/** Where the controls at the foot stand, for what makes room for them: the subtitles, and the button that skips. In pixels. */
internal class BarsFoot {
    /** The buttons beside the film's name. */
    var tools by mutableStateOf(Rect.Zero)
    /** From the row's upper edge to the screen's lower one. */
    var height by mutableFloatStateOf(0f)
    /** The same from the row's lower edge, over the timeline. */
    var low by mutableFloatStateOf(0f)
    /** How wide the skip button in the row is; 0 without one. */
    var skip by mutableIntStateOf(0)
    /** Where the film's name and its marks end; the player runs from left to right in every language. */
    var name by mutableFloatStateOf(0f)

    /**
     * Room for the words on a screen that lies on its side, clear of the buttons in its middle: between the name and the
     * buttons, down to the timeline. Where the skip button or a long name leaves too little, over the buttons beside the name.
     */
    fun between(gap: Float, screen: IntSize): Between? {
        val wide = screen.width
        if (wide <= screen.height) return null
        fun room(a: Float, b: Float, share: Float, under: Float) = if (b - a < wide * share) null else Between(a.roundToInt(), (wide - b).roundToInt(), under)
        return room(name + gap, tools.left - skip - gap, 0.3f, low) ?: room(name + gap, tools.right, 0.45f, low + tools.height)
    }
}

/** Room for words: what is kept free at its [left], at its [right] and under it, in pixels. */
internal data class Between(val left: Int, val right: Int, val under: Float)

@Composable
internal fun Glass(modifier: Modifier = Modifier, shape: RoundedCornerShape = Pill, content: @Composable BoxScope.() -> Unit) =
    Box(modifier.clip(shape).background(GlassFill), content = content)
