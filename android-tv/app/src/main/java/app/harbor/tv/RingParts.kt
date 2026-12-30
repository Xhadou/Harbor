package app.harbor.tv

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.clickable
import androidx.compose.foundation.focusGroup
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.focus.FocusDirection
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.toggleableState
import androidx.compose.ui.state.ToggleableState
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.tv.material3.ExperimentalTvMaterial3Api
import androidx.tv.material3.Text
import app.harbor.core.base.Words
import app.harbor.core.usage.PartRing
import app.harbor.core.usage.Sizes

/* What Storage and Data usage are both made of: a ring of parts, and a line for each part beside it. */

/** One part of a ring. All of a ring's parts are always given, in one order, so that each can grow and shrink. [on]: it stands out. */
internal class RingPart(val colour: Color, val amount: Long, val on: Boolean = true)

/** What there is as a ring, with [total] and a word under it in the middle. Every change is only drawn, nothing is laid out for it. */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
internal fun PartsRing(parts: List<RingPart>, total: String, under: String?, modifier: Modifier = Modifier) {
    val fx = LocalFx.current
    val all = parts.sumOf { it.amount }.toFloat()
    val shares = parts.map { p -> animateFloatAsState(if (all > 0) p.amount / all else 0f, tween(fx.liftMs + 420, easing = Settle), label = "share") }
    val lit = parts.map { p -> animateFloatAsState(if (p.on) 1f else 0f, tween(fx.liftMs + 80, easing = Settle), label = "lit") }
    val grown = remember { Animatable(0f) }
    LaunchedEffect(all > 0) { grown.animateTo(if (all > 0) 1f else 0f, tween(fx.liftMs + 640, easing = Settle)) }
    // It is read the way the words are.
    val way = if (LocalLayoutDirection.current == LayoutDirection.Rtl) -1f else 1f
    Box(
        modifier.size(RingSize)
            .clearAndSetSemantics { contentDescription = listOf(total, under).filterNot { it.isNullOrEmpty() }.joinToString(", ") }
            .drawBehind {
                val wide = 20.dp.toPx()
                fun arc(colour: Color, from: Float, sweep: Float, width: Float) =
                    drawArc(colour, from, sweep, false, Offset(wide / 2, wide / 2), Size(size.width - wide, size.height - wide), style = Stroke(width))
                arc(Color.White.copy(alpha = 0.07f), 0f, 360f, wide)
                scale(way, 1f) {
                    PartRing.arcs(shares.map { it.value }, grown.value).forEachIndexed { i, a ->
                        if (a == null) return@forEachIndexed
                        arc(parts[i].colour.copy(alpha = 0.5f + 0.5f * lit[i].value), a.from, a.sweep, wide * (0.6f + 0.4f * lit[i].value))
                    }
                }
            },
        contentAlignment = Alignment.Center,
    ) {
        Column(Modifier.width(RingSize - 58.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(2.dp)) {
            SoftSwap(total) { Text(it, style = H.headline.copy(fontSize = 25.sp_(), fontWeight = FontWeight.Bold), textAlign = TextAlign.Center, maxLines = 1, softWrap = false) }
            SoftSwap(under) { if (it != null) Text(it, style = H.caption, textAlign = TextAlign.Center) }
        }
    }
}

private val RingSize = 178.dp

/** The ring, and beside it what it is made of. */
@Composable
internal fun RingBeside(ring: @Composable () -> Unit, lines: @Composable ColumnScope.() -> Unit) =
    Row(Modifier.fillMaxWidth().padding(start = 20.dp, top = 6.dp, bottom = 6.dp), verticalAlignment = Alignment.CenterVertically) {
        ring()
        Spacer(Modifier.width(22.dp))
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp), content = lines)
    }

/**
 * A line of what the ring shows: its colour, its name and how much of it there is. With [ticked] it
 * is a control as every row is, and OK ticks it or takes the tick away; without, it is only read.
 */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
internal fun PartRow(colour: Color, title: String, size: String, key: String = title, ticked: Boolean? = null, room: Boolean = ticked != null, tick: () -> Unit = {}) {
    val fx = LocalFx.current
    var focused by remember { mutableStateOf(false) }
    val lift = animateFloatAsState(if (focused) 1.02f else 1f, tween(fx.liftMs), label = "partLift")
    val fill = androidx.compose.animation.animateColorAsState(if (focused) H.light else Color.Transparent, tween(fx.liftMs), label = "partFill")
    val on = animateFloatAsState(if (ticked == true) 1f else 0f, tween(fx.liftMs + 40, easing = Settle), label = "partTick")
    val ink = if (focused) H.onLight else H.text
    val paper = if (focused) H.light else H.bg
    Row(
        Modifier.fillMaxWidth()
            .then(
                if (ticked != null && !LocalSettingsInert.current) Modifier.settingsSpot(key)
                    .onFocusChanged { focused = it.isFocused }
                    .graphicsLayer { scaleX = lift.value; scaleY = lift.value }
                    .roundFill(fill, 14.dp)
                    .semantics { toggleableState = ToggleableState(ticked) }
                    .clickable(interactionSource = null, indication = null, role = Role.Checkbox, onClick = tick)
                else Modifier.semantics(mergeDescendants = true) {},
            )
            .padding(horizontal = 16.dp, vertical = 11.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(Modifier.size(11.dp).drawBehind { drawCircle(colour) })
        Spacer(Modifier.width(14.dp))
        Text(title, style = H.label.copy(color = ink, fontSize = 16.sp_()), modifier = Modifier.weight(1f))
        Spacer(Modifier.width(14.dp))
        SoftSwap(size) { Text(it, style = H.label.copy(color = if (focused) H.onLight.copy(alpha = 0.66f) else H.dim), maxLines = 1, softWrap = false) }
        if (room) {
            Spacer(Modifier.width(16.dp))
            Box(Modifier.size(20.dp).drawBehind { if (ticked != null) tick(on.value, ink, paper) })
        }
    }
}

/** An empty circle at 0, a filled one with its tick at 1. */
private fun DrawScope.tick(on: Float, ink: Color, paper: Color) {
    val thin = 1.6.dp.toPx()
    drawCircle(ink.copy(alpha = 0.45f), radius = (size.minDimension - thin) / 2, style = Stroke(thin))
    if (on <= 0f) return
    scale(0.6f + 0.4f * on) {
        drawCircle(ink.copy(alpha = on))
        val w = size.width
        val mark = Path().apply { moveTo(w * 0.28f, w * 0.52f); lineTo(w * 0.44f, w * 0.67f); lineTo(w * 0.73f, w * 0.35f) }
        drawPath(mark, paper.copy(alpha = on), style = Stroke(2.2.dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round))
    }
}

/** Up and Down end at the page's first and last control, instead of going on in the topics beside it. */
@OptIn(ExperimentalComposeUiApi::class)
internal fun Modifier.endsHere(): Modifier = this
    .focusProperties { exit = { if (it == FocusDirection.Up || it == FocusDirection.Down) FocusRequester.Cancel else FocusRequester.Default } }
    .focusGroup()

@Composable
internal fun sizes(): (Long) -> String {
    val context = LocalContext.current
    return remember(context, Words.current.language) { Sizes.of(context) }
}
