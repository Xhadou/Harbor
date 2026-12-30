package app.harbor.phone.pages.settings

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import app.harbor.core.base.Words
import app.harbor.phone.look.*
import app.harbor.phone.usage.Sizes

/** The colours that tell the parts of a ring apart, also for eyes that see fewer. Each part has the same one wherever it is. */
internal object RingColours {
    val film = Color(0xFF5488CA)
    val download = Color(0xFFC66F43)
    val trailer = Color(0xFF8C6EBD)
    val pictures = Color(0xFF4CB091)
    val lists = Color(0xFFA85EA2)
    val temporary = Color(0xFFAC9F3C)
    /** What is only there, and can't be cleared here. */
    val others = Color(0xFF9A9A9D)
    val settings = Color(0xFF6A6A6E)
}

/** One part of a ring. All of a ring's parts are always given, in one order, so that each can grow and shrink. [on]: it stands out. */
internal class RingPart(val colour: Color, val amount: Long, val on: Boolean = true)

private const val GAP = 2.5f
private const val LEAST = 0.012f

/** What there is as a ring, with [total] and a word under it in the middle; below it where the text is set large. */
@Composable
internal fun Ring(parts: List<RingPart>, total: String, under: String?, modifier: Modifier = Modifier) {
    val all = parts.sumOf { it.amount }.toFloat()
    val reduced = LocalReduced.current
    val shares = parts.map { p -> animateFloatAsState(if (all > 0) p.amount / all else 0f, Motion.open.here(), label = "share") }
    val lit = parts.map { p -> animateFloatAsState(if (p.on) 1f else 0f, Motion.quick.here(), label = "lit") }
    val grown = remember { Animatable(0f) }
    val grows = Motion.screen.here<Float>()
    LaunchedEffect(Unit) { grown.animateTo(1f, grows) }
    // It is read the way the words are.
    val way = if (LocalLayoutDirection.current == LayoutDirection.Rtl) -1f else 1f
    val big = bigText
    val fades = Motion.quick.here<Float>()

    @Composable fun words() = Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(2.dp)) {
        AnimatedContent(total, transitionSpec = { fadeIn(fades) togetherWith fadeOut(fades) }, contentAlignment = Alignment.Center, label = "total") { Fit(it, Type.title.bold, align = TextAlign.Center) }
        if (under != null) Text(under, color = Theme.inkMuted, style = Type.footnote, textAlign = TextAlign.Center)
    }

    Column(
        modifier.fillMaxWidth().padding(horizontal = 16.dp).clearAndSetSemantics { contentDescription = listOfNotNull(total, under).joinToString(", ") },
        Arrangement.spacedBy(16.dp), Alignment.CenterHorizontally,
    ) {
        Box(Modifier.size(208.dp), Alignment.Center) {
            Canvas(Modifier.fillMaxSize().scale(way, 1f)) {
                val wide = 24.dp.toPx()
                fun arc(colour: Color, from: Float, sweep: Float, width: Float) =
                    drawArc(colour, from, sweep, false, Offset(wide / 2, wide / 2), Size(size.width - wide, size.height - wide), style = Stroke(width))
                arc(Color.White.copy(alpha = 0.07f), 0f, 360f, wide)
                // The smallest is still seen.
                val weights = shares.map { s -> s.value.coerceAtLeast(0f).let { if (it > 0) maxOf(it, minOf(LEAST, it * 1_000)) else 0f } }
                val sum = weights.sum()
                if (sum <= 0) return@Canvas
                val turn = if (reduced) 1f else grown.value.coerceIn(0f, 1f)
                val gap = if (weights.count { it > 0 } > 1) GAP else 0f
                var at = -90f
                weights.forEachIndexed { i, w ->
                    val sweep = w / sum * 360 * turn
                    val seen = lit[i].value.coerceIn(0f, 1f)
                    val alpha = (0.5f + 0.5f * seen) * if (reduced) grown.value.coerceIn(0f, 1f) else 1f
                    if (sweep > gap) arc(parts[i].colour.copy(alpha = alpha), at + gap / 2, sweep - gap, wide * (0.6f + 0.4f * seen))
                    at += sweep
                }
            }
            if (!big) Box(Modifier.padding(34.dp)) { words() }
        }
        if (big) words()
    }
}

/** A line of what the ring shows: its colour, its name and how much of it there is. [ticked] null: there is nothing to choose. */
@Composable
internal fun RingLine(colour: Color, title: String, size: String, ticked: Boolean? = null, ticks: Boolean = false, tick: (Boolean) -> Unit = {}) {
    Row(
        Modifier.fillMaxWidth().then(if (ticked != null) Modifier.toggleable(ticked, role = Role.Checkbox, onValueChange = tick) else Modifier.semantics(mergeDescendants = true) {})
            .heightIn(min = 50.dp).padding(horizontal = 16.dp, vertical = 10.dp),
        Arrangement.spacedBy(12.dp), Alignment.CenterVertically,
    ) {
        Box(Modifier.size(12.dp).background(colour, CircleShape))
        SetWords(title, if (bigText) size.ifEmpty { null } else null, Modifier.weight(1f))
        if (!bigText) Text(size, color = Theme.inkMuted, style = Type.body)
        if (ticked != null) SymbolSwap(if (ticked) "checkmark.circle.fill" else "checkmark.circle", 24.dp, if (ticked) Theme.ink else Theme.inkSubtle)
        else if (ticks) Spacer(Modifier.size(24.dp))
    }
}

/** A film or show with what it takes or cost. */
@Composable
internal fun ArtLine(poster: String?, title: String, under: String?, size: String, modifier: Modifier = Modifier, opens: Boolean = false) {
    Row(modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 8.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
        Art(poster, 60.dp, Modifier.size(40.dp, 60.dp).clip(RoundedCornerShape(6.dp)))
        SetWords(title, if (bigText) listOfNotNull(under, size).joinToString("\n") else under, Modifier.weight(1f))
        if (!bigText) Text(size, color = Theme.inkMuted, style = Type.body)
        if (opens) Symbol("chevron.forward", size = 18.dp, tint = Theme.inkSubtle)
    }
}

/** One of several, behind a line that says which. */
@Composable
internal fun <T> SetPicker(title: String, all: List<Pair<String, T>>, at: T, pick: (T) -> Unit) {
    MenuButton({ all.map { (words, value) -> MenuItem.Deed(words, on = value == at) { if (value != at) pick(value) } } }, null, Modifier.fillMaxWidth()) {
        SetLine(title, now = all.firstOrNull { it.second == at }?.first, symbol = "chevron.up.chevron.down")
    }
}

@Composable
internal fun sizes(): (Long) -> String {
    val context = LocalContext.current
    return remember(context, Words.current.language) { Sizes.of(context) }
}
