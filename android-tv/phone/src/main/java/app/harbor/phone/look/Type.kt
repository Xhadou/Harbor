package app.harbor.phone.look

import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.text.TextAutoSize
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.LocalTextStyle
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.takeOrElse
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.PlatformTextStyle
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.LineHeightStyle
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.em
import androidx.compose.ui.unit.sp
import app.harbor.core.base.Words
import app.harbor.phone.R

val Inter = FontFamily(
    Font(R.font.inter_regular, FontWeight.Normal),
    Font(R.font.inter_medium, FontWeight.Medium),
    Font(R.font.inter_semibold, FontWeight.SemiBold),
    Font(R.font.inter_bold, FontWeight.Bold),
    Font(R.font.inter_extrabold, FontWeight.ExtraBold),
    Font(R.font.inter_extrabold, FontWeight.Black),
)

/** `spaced`: with the space between letters that Inter wants. */
private class Styles(private val spaced: Boolean) {
    private fun style(size: Int, line: Int, weight: FontWeight = FontWeight.Normal, tight: Float = -0.011f) = TextStyle(
        fontFamily = Inter, fontWeight = weight, fontSize = size.sp, lineHeight = line.sp, letterSpacing = if (spaced) tight.em else 0.em,
        platformStyle = PlatformTextStyle(includeFontPadding = false),
        lineHeightStyle = LineHeightStyle(LineHeightStyle.Alignment.Center, LineHeightStyle.Trim.None),
    )

    val largeTitle = style(34, 41, FontWeight.Bold, -0.022f)
    val title = style(28, 34, tight = -0.02f)
    val title2 = style(22, 28, tight = -0.018f)
    val title3 = style(20, 25, tight = -0.017f)
    val headline = style(17, 22, FontWeight.SemiBold)
    val body = style(17, 22)
    val callout = style(16, 21)
    val subheadline = style(15, 20)
    val footnote = style(13, 18, tight = -0.003f)
    val caption = style(12, 16, tight = 0f)
    val caption2 = style(11, 13, tight = 0.005f)
}

/** The iPhone's text styles at its usual size, in Inter. They grow with the phone's own font size. */
object Type {
    private val apart = Styles(true)
    private val joined = Styles(false)
    /** Arabic and Hindi join their letters: Android measures them narrower with a space between than it draws them, and breaks the word. */
    private val joins get() = Words.current.language in setOf("ar", "hi")
    private val now get() = if (joins) joined else apart
    /** The space between letters, in the languages that bear one. */
    fun between(em: Float): TextUnit = if (joins) 0.em else em.em

    /** Bold, as every page's large name is. */
    val largeTitle get() = now.largeTitle
    val title get() = now.title
    val title2 get() = now.title2
    val title3 get() = now.title3
    val headline get() = now.headline
    val body get() = now.body
    val callout get() = now.callout
    val subheadline get() = now.subheadline
    val footnote get() = now.footnote
    val caption get() = now.caption
    val caption2 get() = now.caption2
}

val TextStyle.medium: TextStyle get() = copy(fontWeight = FontWeight.Medium)
val TextStyle.semibold: TextStyle get() = copy(fontWeight = FontWeight.SemiBold)
val TextStyle.bold: TextStyle get() = copy(fontWeight = FontWeight.Bold)

/** Smaller where the longest word of [text] is wider than [room], which would break it in two. */
@Composable
fun TextStyle.whole(text: String, room: Dp): TextStyle {
    val measure = rememberTextMeasurer()
    val px = with(LocalDensity.current) { room.toPx() }
    val fits = remember(text, this, px, measure) {
        val widest = text.split(' ', '\n').maxOfOrNull { measure.measure(it, this, softWrap = false).size.width } ?: 0
        if (widest > px) (px / widest * 0.98f).coerceAtLeast(0.5f) else 1f
    }
    return if (fits == 1f) this else copy(fontSize = fontSize * fits, lineHeight = lineHeight * fits)
}

/**
 * Words, as Material has them. Where they are cut they lose the space between letters: Android draws a cut line wider
 * than it measures it with that space, and the last dot of "…" was missing.
 */
@Composable
fun Text(
    text: AnnotatedString, modifier: Modifier = Modifier, color: Color = Color.Unspecified, style: TextStyle = LocalTextStyle.current,
    textAlign: TextAlign? = null, overflow: TextOverflow = TextOverflow.Clip, softWrap: Boolean = true, maxLines: Int = Int.MAX_VALUE,
    minLines: Int = 1, onTextLayout: ((TextLayoutResult) -> Unit)? = null,
) {
    var cut by remember(text, style, maxLines) { mutableStateOf(false) }
    androidx.compose.material3.Text(
        text, modifier, color, style = if (cut) style.copy(letterSpacing = 0.em) else style, textAlign = textAlign, overflow = overflow, softWrap = softWrap,
        maxLines = maxLines, minLines = minLines,
        onTextLayout = { if (overflow == TextOverflow.Ellipsis && it.hasVisualOverflow) cut = true; onTextLayout?.invoke(it) },
    )
}

@Composable
fun Text(
    text: String, modifier: Modifier = Modifier, color: Color = Color.Unspecified, style: TextStyle = LocalTextStyle.current,
    textAlign: TextAlign? = null, overflow: TextOverflow = TextOverflow.Clip, softWrap: Boolean = true, maxLines: Int = Int.MAX_VALUE,
    minLines: Int = 1, onTextLayout: ((TextLayoutResult) -> Unit)? = null,
) = Text(remember(text) { AnnotatedString(text) }, modifier, color, style, textAlign, overflow, softWrap, maxLines, minLines, onTextLayout)

/** Words that are set a little smaller before they are cut, down to `least` of their size. */
@Composable
fun Fit(
    text: String, style: TextStyle, modifier: Modifier = Modifier, color: Color = Color.Unspecified,
    lines: Int = 1, least: Float = 0.7f, align: TextAlign? = null,
) {
    val ink = color.takeOrElse { LocalContentColor.current }
    var cut by remember(text, style, lines) { mutableStateOf(false) }
    BasicText(
        text, modifier, style.copy(color = ink, letterSpacing = if (cut) 0.em else style.letterSpacing, textAlign = align ?: style.textAlign, lineHeight = (style.lineHeight.value / style.fontSize.value).em),
        maxLines = lines, overflow = TextOverflow.Ellipsis, onTextLayout = { if (it.hasVisualOverflow) cut = true },
        autoSize = TextAutoSize.StepBased(minFontSize = style.fontSize * least, maxFontSize = style.fontSize, stepSize = 0.5.sp),
    )
}
