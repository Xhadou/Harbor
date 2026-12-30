package app.harbor.phone.look

import android.util.LruCache
import androidx.compose.foundation.layout.Spacer
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Album
import androidx.compose.material.icons.rounded.Public
import androidx.compose.material.icons.rounded.SettingsInputAntenna
import androidx.compose.material.icons.rounded.Videocam
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.Paint
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.VectorPainter
import androidx.compose.ui.graphics.vector.rememberVectorPainter
import androidx.compose.ui.layout.layout
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.TextMeasurer
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.sp
import app.harbor.core.streams.QualityMark
import kotlin.math.min
import kotlin.math.roundToInt

// Harbor's own marks for picture, sound and release, drawn and not pictures: sharp at any size. No maker's logo.

/** A capital's height in Inter against the size of the type. */
private const val CAPITAL = 0.727f
private const val INK = 0.92f

/** Letters and where their line stands. */
private class Letters(val text: TextLayoutResult, val x: Float, val line: Float, val ink: Float = INK) {
    fun draw(on: DrawScope, blend: BlendMode = BlendMode.SrcOver) = with(on) { drawText(text, Color.White, Offset(x, line - text.firstBaseline), if (blend == BlendMode.DstOut) 1f else ink, blendMode = blend) }
}

private class Drawn(val width: Float, val letters: List<Letters>, val plate: Boolean = false, val sign: QualityMark.From? = null)

/** They are the same in every row: each is set once. */
private val sets = LruCache<Pair<QualityMark, Float>, Drawn>(96)
private val plain = Density(1f, 1f)

private fun TextMeasurer.set(text: String, size: Float, weight: FontWeight, apart: Float = 0f): TextLayoutResult =
    measure(text, TextStyle(fontFamily = Inter, fontSize = size.sp, fontWeight = weight, letterSpacing = apart.sp), softWrap = false, maxLines = 1, layoutDirection = LayoutDirection.Ltr, density = plain)

/** All of one height, so that a line of them reads as one thing. */
private fun TextMeasurer.set(mark: QualityMark, height: Float): Drawn {
    fun middle(size: Float) = (height + size * CAPITAL) / 2
    fun word(text: String, x: Float = 0f): Letters { val s = height * 0.72f; return Letters(set(text, s, FontWeight.SemiBold), x, middle(s)) }
    fun alone(l: Letters) = Drawn(l.text.size.width.toFloat(), listOf(l))
    /** The name, and under it, smaller and spaced out to the same width, what it is. */
    fun pair(name: String, kind: String): Drawn {
        val upper = height * 0.66f
        val top = set(name, upper, FontWeight.SemiBold)
        val wide = top.size.width.toFloat()
        val lower = min(height * 0.4f, wide / set(kind, 100f, FontWeight.SemiBold).size.width * 100 * 0.94f)
        val apart = ((wide - set(kind, lower, FontWeight.SemiBold).size.width) / (kind.length - 1).coerceAtLeast(1)).coerceAtLeast(0f)
        val gap = height * 0.16f
        val from = (height - (upper + lower) * CAPITAL - gap) / 2
        return Drawn(wide, listOf(Letters(top, 0f, from + upper * CAPITAL), Letters(set(kind, lower, FontWeight.SemiBold, apart), 0f, from + (upper + lower) * CAPITAL + gap, INK * 0.85f)))
    }
    return when (mark) {
        is QualityMark.Picture -> {
            val s = height * 0.7f; val side = height * 0.32f
            val l = Letters(set(mark.label, s, FontWeight.ExtraBold), side, middle(s))
            Drawn(l.text.size.width + side * 2, listOf(l), plate = true)
        }
        is QualityMark.Release -> word(mark.label, height * 1.06f).let { Drawn(it.x + it.text.size.width, listOf(it), sign = mark.from) }
        is QualityMark.Range -> if (mark.light == QualityMark.Light.DolbyVision) pair("DOLBY", "VISION") else alone(word(mark.label))
        is QualityMark.Sound -> when (mark.heard) {
            QualityMark.Heard.Atmos -> pair("DOLBY", "ATMOS")
            QualityMark.Heard.TrueHd -> pair("DOLBY", "TRUEHD")
            QualityMark.Heard.DigitalPlus -> pair("DOLBY", "DIGITAL+")
            QualityMark.Heard.Digital -> pair("DOLBY", "DIGITAL")
            QualityMark.Heard.DtsHdMa -> pair("DTS-HD", "MASTER AUDIO")
            QualityMark.Heard.Dts -> alone(word(mark.label))
        }
        QualityMark.Imax, is QualityMark.Channels -> alone(word(mark.label))
    }
}

private fun signOf(f: QualityMark.From): ImageVector = when (f) {
    QualityMark.From.Disc -> Icons.Rounded.Album
    QualityMark.From.Web -> Icons.Rounded.Public
    QualityMark.From.Broadcast -> Icons.Rounded.SettingsInputAntenna
    QualityMark.From.Camera -> Icons.Rounded.Videocam
}

/** A line of them, set smaller where it would not fit. Names of formats: no language turns them round. */
@Composable
fun QualityMarks(marks: List<QualityMark>, height: Dp, modifier: Modifier = Modifier) {
    if (marks.isEmpty()) return
    val tall = with(LocalDensity.current) { height.toPx() }
    val measure = rememberTextMeasurer(0)
    val all = remember(marks, tall) { marks.map { m -> sets.get(m to tall) ?: measure.set(m, tall).also { sets.put(m to tall, it) } } }
    val from = marks.firstNotNullOfOrNull { (it as? QualityMark.Release)?.from }
    val sign: VectorPainter? = from?.let { rememberVectorPainter(signOf(it)) }
    val gap = tall * 0.72f
    val wide = all.sumOf { it.width.toDouble() }.toFloat() + gap * (all.size - 1)
    val said = remember(marks) { marks.joinToString(", ") { it.label } }
    Spacer(
        modifier.semantics { contentDescription = said }.layout { m, c ->
            val by = STEPS.firstOrNull { wide * it <= c.maxWidth } ?: (c.maxWidth / wide)
            val p = m.measure(Constraints.fixed((wide * by).roundToInt().coerceAtMost(c.maxWidth), (tall * by).roundToInt()))
            layout(p.width, p.height) { p.place(0, 0) }
        }.drawBehind {
            scale(size.height / tall, Offset.Zero) {
                var x = 0f
                for (d in all) {
                    translate(x) { draw(d, tall, sign) }
                    x += d.width + gap
                }
            }
        },
    )
}

private val STEPS = listOf(1f, 0.88f, 0.76f, 0.64f)

private fun DrawScope.draw(d: Drawn, tall: Float, sign: VectorPainter?) {
    if (d.plate) {
        // Cut out of a white plate.
        val whole = Rect(0f, 0f, d.width, tall)
        drawContext.canvas.saveLayer(whole, Paint())
        drawRoundRect(Color.White.copy(alpha = INK), Offset.Zero, whole.size, CornerRadius(tall * 0.24f))
        d.letters.forEach { it.draw(this, BlendMode.DstOut) }
        drawContext.canvas.restore()
        return
    }
    if (d.sign != null && sign != null) translate(0f, tall * 0.07f) { with(sign) { draw(Size(tall * 0.86f, tall * 0.86f), INK, ColorFilter.tint(Color.White)) } }
    d.letters.forEach { it.draw(this) }
}
