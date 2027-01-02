package app.harbor.phone.look

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.FiniteAnimationSpec
import androidx.compose.animation.core.VisibilityThreshold
import androidx.compose.foundation.gestures.FlingBehavior
import androidx.compose.foundation.gestures.ScrollableDefaults
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.lazy.LazyColumn as AnyColumn
import androidx.compose.foundation.lazy.LazyItemScope
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.LazyRow as AnyRow
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.layout.ParentDataModifier
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp

/**
 * Compose ends the app where two rows of a list have one key, and what the lists hold comes from addons,
 * trackers and people's own names. Here a key that was given already becomes another one, so the row stands
 * twice instead. Every list of the phone goes through this ([LazyColumn] and [LazyRow] below).
 */
internal class Once(private val under: LazyListScope) : LazyListScope by under {
    private val given = HashSet<Any>()

    private fun own(key: Any): Any {
        if (given.add(key)) return key
        var n = 2
        while (!given.add("$key again $n")) n++
        return "$key again $n"
    }

    override fun item(key: Any?, contentType: Any?, content: @Composable LazyItemScope.() -> Unit) =
        under.item(key?.let(::own), contentType, content)

    override fun items(count: Int, key: ((Int) -> Any)?, contentType: (Int) -> Any?, itemContent: @Composable LazyItemScope.(Int) -> Unit) {
        val keys = key?.let { of -> List(count) { own(of(it)) } }
        under.items(count, keys?.let { it::get }, contentType, itemContent)
    }

    override fun stickyHeader(key: Any?, contentType: Any?, content: @Composable LazyItemScope.(Int) -> Unit) =
        under.stickyHeader(key?.let(::own), contentType, content)
}

/** Compose's own, for whose rows a key may come twice. */
@Composable
fun LazyColumn(
    modifier: Modifier = Modifier, state: LazyListState = rememberLazyListState(), contentPadding: PaddingValues = PaddingValues(0.dp),
    verticalArrangement: Arrangement.Vertical = Arrangement.Top, horizontalAlignment: Alignment.Horizontal = Alignment.Start,
    flingBehavior: FlingBehavior = ScrollableDefaults.flingBehavior(), userScrollEnabled: Boolean = true, content: LazyListScope.() -> Unit,
) = AnyColumn(modifier, state, contentPadding, false, verticalArrangement, horizontalAlignment, flingBehavior, userScrollEnabled) { Once(this).content() }

/** Compose's own, for whose cards a key may come twice. */
@Composable
fun LazyRow(
    modifier: Modifier = Modifier, state: LazyListState = rememberLazyListState(), contentPadding: PaddingValues = PaddingValues(0.dp),
    horizontalArrangement: Arrangement.Horizontal = Arrangement.Start, verticalAlignment: Alignment.Vertical = Alignment.Top,
    flingBehavior: FlingBehavior = ScrollableDefaults.flingBehavior(), userScrollEnabled: Boolean = true, content: LazyListScope.() -> Unit,
) = AnyRow(modifier, state, contentPadding, false, horizontalArrangement, verticalAlignment, flingBehavior, userScrollEnabled) { Once(this).content() }

/** How what is on a page comes, goes ([out]) and moves over. */
class SoftMoves(val fade: FiniteAnimationSpec<Float>, val move: FiniteAnimationSpec<IntOffset>?, val out: FiniteAnimationSpec<Float> = fade)

@Composable
fun softMoves() = SoftMoves(Motion.quick.here(), if (LocalReduced.current) null else Motion.open.spec(IntOffset.VisibilityThreshold))

/**
 * What a list gets later fades in, what it loses fades out, and the rest moves over; what it begins with simply
 * stands there. [gap]: the room under each, unless it says so itself ([follows]); what is empty takes none.
 * [across]: a row's cards stand beside each other. [down]: how far all of it is pushed down just now, in pixels.
 */
fun LazyListScope.softly(moves: SoftMoves, gap: Dp = 0.dp, across: Boolean = false, down: (() -> Float)? = null, content: LazyListScope.() -> Unit) = Soft(this, moves, gap, across, down).content()

private class Soft(private val under: LazyListScope, val moves: SoftMoves, val gap: Dp, val across: Boolean, val down: (() -> Float)?) : LazyListScope by under {
    override fun item(key: Any?, contentType: Any?, content: @Composable LazyItemScope.() -> Unit) =
        under.item(key, contentType) { val scope = this; Moves(this@Soft, scope) { scope.content() } }

    override fun items(count: Int, key: ((Int) -> Any)?, contentType: (Int) -> Any?, itemContent: @Composable LazyItemScope.(Int) -> Unit) =
        under.items(count, key, contentType) { i -> val scope = this; Moves(this@Soft, scope) { scope.itemContent(i) } }
}

@Composable
private fun Moves(list: Soft, on: LazyItemScope, content: @Composable () -> Unit) {
    val soft = with(on) { Modifier.animateItem(list.moves.fade, list.moves.move, list.moves.out) }.then(if (list.down != null) Modifier.graphicsLayer { translationY = list.down() } else Modifier)
    if (list.across) Row(soft) { content() } else Under(list.gap, soft, content)
}

private data class Follows(val gap: Dp) : ParentDataModifier {
    override fun Density.modifyParentData(parentData: Any?): Any = this@Follows
}

/** On the outermost part of a page's item: the next one stands this far under it, not as far as the page's others. */
fun Modifier.follows(gap: Dp): Modifier = then(Follows(gap))

@Composable
private fun Under(gap: Dp, modifier: Modifier, content: @Composable () -> Unit) = Layout(content, modifier) { parts, room ->
    val all = parts.map { it.measure(room.copy(minHeight = 0)) }
    val high = all.sumOf { it.height }
    val after = if (high == 0) 0 else ((parts.last().parentData as? Follows)?.gap ?: gap).roundToPx()
    layout(all.maxOfOrNull { it.width } ?: 0, high + after) {
        var y = 0
        all.forEach { it.placeRelative(0, y); y += it.height }
    }
}

/** For a part of an item that comes later than the item: it fades in, once. */
@Composable
fun Modifier.arrives(): Modifier {
    var stands by rememberSaveable { mutableStateOf(false) }
    val seen = remember { Animatable(if (stands) 1f else 0f) }
    val fade = Motion.quick.here<Float>()
    LaunchedEffect(Unit) { seen.animateTo(1f, fade); stands = true }
    return graphicsLayer { alpha = seen.value }
}
