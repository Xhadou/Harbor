package app.harbor.phone.pages.title

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.animate
import androidx.compose.animation.expandHorizontally
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.shrinkHorizontally
import androidx.compose.foundation.MutatePriority
import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.FlingBehavior
import androidx.compose.foundation.gestures.Orientation
import androidx.compose.foundation.gestures.ScrollScope
import androidx.compose.foundation.gestures.ScrollableDefaults
import androidx.compose.foundation.gestures.ScrollableState
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.gestures.scrollable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.requiredWidth
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.Stable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.geometry.lerp
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Outline
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.layout.layout
import androidx.compose.ui.layout.onPlaced
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.ScrollAxisRange
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.paneTitle
import androidx.compose.ui.semantics.scrollBy
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.verticalScrollAxisRange
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.util.lerp
import androidx.compose.ui.zIndex
import app.harbor.core.base.Words
import app.harbor.core.base.tr
import app.harbor.core.titles.TitleState
import app.harbor.phone.base.AsksAgain
import app.harbor.phone.base.CardDeck
import app.harbor.phone.base.CardLift
import app.harbor.phone.base.CardOrigin
import app.harbor.phone.base.CardPicture
import app.harbor.phone.base.LocalCardDesk
import app.harbor.phone.base.LocalWay
import app.harbor.phone.base.rememberReminderMenu
import app.harbor.phone.look.Art
import app.harbor.phone.look.HeldButton
import app.harbor.phone.look.LocalPageWidth
import app.harbor.phone.look.LocalReduced
import app.harbor.phone.look.LocalRowsReach
import app.harbor.phone.look.MenuButton
import app.harbor.phone.look.Motion
import app.harbor.phone.look.PosterArt
import app.harbor.phone.look.RoundButton
import app.harbor.phone.look.Symbol
import app.harbor.phone.look.Text
import app.harbor.phone.look.Theme
import app.harbor.phone.look.Type
import app.harbor.phone.look.bigText
import app.harbor.phone.look.bold
import app.harbor.phone.look.glass
import app.harbor.phone.look.here
import app.harbor.phone.look.pill
import app.harbor.phone.look.press
import app.harbor.phone.look.semibold
import app.harbor.phone.look.wideArt
import app.harbor.phone.pages.library.LocalLibraryDesk
import app.harbor.phone.pages.trailers.PlaysTrailer
import app.harbor.phone.pages.trailers.TrailerBehind
import app.harbor.phone.pages.trailers.TrailerSign
import app.harbor.phone.pages.trailers.TrailerSpot
import app.harbor.phone.pages.trailers.TrailerStage
import app.harbor.tv.Meta
import java.util.UUID
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.launch

private val side = 24.dp
private val round = 30.dp

/** Where the cards stand on the screen, in pixels. */
private data class Room(val screen: Size, val card: Rect, val top: Float, val foot: Float)

/**
 * A row's titles as cards over the page: swiped sideways for the next, drawn up as far as one likes towards the full view, pulled down to close.
 * A card grows out of the poster it was opened from and goes back into the one of the title it then shows.
 */
@Composable
fun CardDeckPage(deck: CardDeck?) {
    // Kept as it was while it goes; another that is opened meanwhile is another.
    var last by remember { mutableStateOf<Pair<Int, CardDeck>?>(null) }
    var dealt by remember { mutableIntStateOf(0) }
    var there by remember { mutableStateOf(false) }
    if (deck != null && !there) { there = true; dealt++ } else if (deck == null && there) there = false
    if (deck != null && last != dealt to deck) last = dealt to deck
    last?.let { (n, d) -> key(n) { Cards(d, open = deck != null) { last = null } } }
}

@Composable
private fun Cards(deck: CardDeck, open: Boolean, gone: () -> Unit) {
    val way = LocalWay.current
    val feel = LocalHapticFeedback.current
    val reduced = LocalReduced.current
    val scope = rememberCoroutineScope()
    val pager = rememberPagerState(deck.index) { way.deck?.titles?.size ?: deck.titles.size }
    /** Back from a page that was opened from a card drawn up, it is simply there, as far up as it was. */
    val returns = remember { deck.takeIf { it.lift > 0 } }
    /** 0: in the poster. 1: a card. */
    val grown = remember { Animatable(if (returns != null) 1f else 0f) }
    val seen = remember { Animatable(if (returns != null) 0f else 1f) }
    /** The picture it grows out of, or goes into. */
    var origin by remember { mutableStateOf<CardOrigin?>(null) }
    /** How far the middle card is pulled down. */
    val pulled = remember { mutableFloatStateOf(0f) }
    /** How far it was pulled down as it was let go of: from there it goes. */
    var dropped by remember { mutableFloatStateOf(0f) }
    /** The middle card is drawn up, and no longer swiped sideways. */
    var out by remember { mutableStateOf((returns?.lift ?: 0f) > CardLift.NUDGE) }
    var here by remember { mutableStateOf<LayoutCoordinates?>(null) }
    val shown by rememberUpdatedState(deck)

    val landed by remember { derivedStateOf { grown.value >= 1f } }
    val quick = Motion.quick.here<Float>(); val opens = Motion.open.here<Float>()
    LaunchedEffect(open) {
        if (open) {
            if (returns != null) { seen.animateTo(1f, quick); return@LaunchedEffect }
            origin = here?.let { way.posters.of(shown.row, shown.shown.id, it) }
            // Making the cards takes longer than a frame: they move once they are there.
            repeat(2) { withFrameNanos { } }
            grown.animateTo(1f, opens)
            return@LaunchedEffect
        }
        // A page was opened from it, or it is drawn up: it doesn't go back into a poster.
        if (out || way.front?.deck?.row == shown.row) seen.animateTo(0f, quick)
        else {
            origin = here?.let { way.posters.of(shown.row, shown.shown.id, it) }
            dropped = pulled.floatValue; pulled.floatValue = 0f
            grown.animateTo(0f, opens)
        }
        gone()
    }

    // The row goes on, or changes.
    val source = way.deckSource
    LaunchedEffect(source) {
        source?.latest()?.collect { latest ->
            val now = way.deck ?: return@collect
            val next = now.takes(latest)
            if (next != now) { way.deck = next; if (next.index != pager.currentPage) pager.scrollToPage(next.index) }
        }
    }
    LaunchedEffect(pager) {
        var first = true
        snapshotFlow { pager.currentPage }.collect { page ->
            val now = way.deck ?: return@collect
            if (!first) feel.performHapticFeedback(HapticFeedbackType.TextHandleMove)
            first = false
            if (page in now.titles.indices && page != now.index) { way.deck = now.copy(index = page, lift = 0f, full = false); out = false; pulled.floatValue = 0f }
            if (page >= now.titles.size - 3) way.deckSource?.goesOn?.invoke()
        }
    }

    val density = LocalDensity.current
    val head = WindowInsets.statusBars.getTop(density); val foot = WindowInsets.navigationBars.getBottom(density)
    BoxWithConstraints(
        Modifier.fillMaxSize().onPlaced { here = it }.semantics { paneTitle = shown.shown.name }
            .graphicsLayer { alpha = seen.value }
            // To the screen's very edges; it thins as they go.
            .drawBehind { drawRect(Color.Black.copy(alpha = 0.86f * grown.value.coerceIn(0f, 1f) * (1 - min(1f, (pulled.floatValue + dropped) / 300.dp.toPx())))) }
            .pointerInput(Unit) { detectTapGestures { way.closeDeck() } }
            .dragsPressNothing(),
    ) {
        val room = with(density) {
            val edge = side.toPx(); val top = head + 6.dp.toPx()
            val screen = Size(constraints.maxWidth.toFloat(), constraints.maxHeight.toFloat())
            remember(screen, head, foot, edge) { Room(screen, Rect(edge, top, screen.width - edge, screen.height - max(foot + 4.dp.toPx(), 10.dp.toPx())), head.toFloat(), foot.toFloat()) }
        }
        Box(Modifier.fillMaxSize().grows({ if (reduced) 1f else grown.value }, room.card, { dropped }) { origin }.graphicsLayer { if (reduced) alpha = grown.value }) {
            HorizontalPager(
                pager, Modifier.fillMaxSize(), PaddingValues(horizontal = side), pageSpacing = 10.dp, beyondViewportPageCount = 1, userScrollEnabled = open && !out,
                key = { shown.titles.getOrNull(it)?.id ?: it },
            ) { n ->
                val title = shown.titles.getOrNull(n) ?: return@HorizontalPager
                val middle = n == pager.currentPage
                // The ones beside it are ready before they are swiped to.
                val near = abs(n - pager.currentPage) <= 1
                fun step(by: Int): Boolean { scope.launch { pager.animateScrollToPage((n + by).coerceIn(0, pager.pageCount - 1)) }; return true }
                // What stands beside the middle one is only seen: a screen reader goes to it by the card's own actions.
                Box(Modifier.fillMaxSize().zIndex(if (middle) 1f else 0f).then(if (middle) Modifier else Modifier.clearAndSetSemantics { })) {
                    key(title.id) { DeckCard(title, middle, near, room, returns?.takeIf { it.shown.id == title.id }?.lift ?: 0f, landed, pulled, { out = it }, ::step) }
                }
            }
        }
        // That picture again, asked for as the page asks for it, over the card while it is small: the same file, so nothing changes as the cards go.
        val small by remember { derivedStateOf { !reduced && origin != null && grown.value < 0.7f } }
        if (small) origin?.let { from ->
            val title = shown.titles.getOrNull(pager.currentPage) ?: return@let
            val over = Modifier.layout { m, c ->
                val at = lerp(from.rect, room.card.translate(0f, dropped), grown.value)
                val p = m.measure(Constraints.fixed(at.width.roundToInt().coerceAtLeast(0), at.height.roundToInt().coerceAtLeast(0)))
                layout(c.maxWidth, c.maxHeight) { p.placeWithLayer(at.left.roundToInt(), at.top.roundToInt()) { alpha = CardLift.cover(grown.value); clip = true; shape = from.picture.corners(grown.value) } }
            }
            if (from.picture == CardPicture.Wide) Art(wideArt(title), with(density) { from.rect.width.toDp() }, over, or = title.background, without = title.name)
            else PosterArt(title, with(density) { from.rect.height.toDp() }, over)
        }
    }
}

/**
 * The cards growing out of a picture: all of them shrunk to it and cut to its shape. Without one to go by they
 * come up from below.
 */
private fun Modifier.grows(grown: () -> Float, card: Rect, dropped: () -> Float, origin: () -> CardOrigin?): Modifier {
    fun window(by: Float) = lerp(origin()?.rect ?: card.translate(0f, card.height * 1.1f), card.translate(0f, dropped()), by)
    return graphicsLayer {
        val by = grown()
        // Once there, the middle card may widen to the whole screen: nothing is cut then.
        if (by >= 1f && dropped() == 0f) return@graphicsLayer
        // From below they come as they are, the ones beside it too.
        val from = origin() ?: return@graphicsLayer
        clip = true
        shape = Window(window(by), from.picture.corners(by))
    }.graphicsLayer {
        val by = grown()
        if (by >= 1f && dropped() == 0f) return@graphicsLayer
        val at = window(by); val scale = at.width / card.width
        transformOrigin = TransformOrigin(0f, 0f)
        scaleX = scale; scaleY = scale
        translationX = at.left - card.left * scale; translationY = at.top - card.top * scale
    }
}

/** Its own corners while the card is small, and the card's once it is one. */
private fun CardPicture.corners(grown: Float): RoundedCornerShape {
    val above = androidx.compose.ui.unit.lerp(top, round, grown).coerceAtLeast(0.dp); val below = androidx.compose.ui.unit.lerp(bottom, round, grown).coerceAtLeast(0.dp)
    return RoundedCornerShape(above, above, below, below)
}

private class Window(private val at: Rect, private val corners: RoundedCornerShape) : Shape {
    override fun createOutline(size: Size, layoutDirection: LayoutDirection, density: Density): Outline {
        val above = CornerRadius(corners.topStart.toPx(at.size, density)); val below = CornerRadius(corners.bottomStart.toPx(at.size, density))
        return Outline.Rounded(RoundRect(at, above, above, below, below))
    }
}

/** A finger that went further than a press does presses nothing, whichever way it went and whether or not something moved with it. */
private fun Modifier.dragsPressNothing() = pointerInput(Unit) {
    // Twice what the cards themselves wait for, so that it never comes before them.
    val far = viewConfiguration.touchSlop * 2
    awaitEachGesture {
        val down = awaitFirstDown(requireUnconsumed = false)
        var went = false
        do {
            val event = awaitPointerEvent()
            val at = event.changes.firstOrNull { it.id == down.id } ?: break
            if ((at.position - down.position).getDistance() > far) went = true
            if (went) event.changes.forEach { it.consume() }
        } while (event.changes.any { it.pressed })
    }
}

/** How far a card is drawn up: one scroll for all of it, whatever of the card the finger lies on. */
@Stable
private class Lift(val scroll: ScrollState, private val pulled: androidx.compose.runtime.MutableFloatState) : ScrollableState {
    var rise = 1f
    var usual: FlingBehavior? = null
    var density = 1f
    var close: () -> Unit = {}
    var rests: (Float) -> Unit = {}
    /** Where the last drag began. */
    var began = 0f
    private var thrown = false

    val now: Float get() = scroll.value.toFloat()
    /** 0: the card. 1: the full view. */
    val far: Float get() = (now / rise).coerceIn(0f, 1f)

    /** `by`: up is more. */
    private fun move(by: Float): Float {
        var left = by
        if (left > 0 && pulled.floatValue > 0) { val t = min(left, pulled.floatValue); pulled.floatValue -= t; left -= t }
        left -= scroll.dispatchRawDelta(left)
        // One that was drawn up gives a little; the card itself goes with the finger. Thrown, it stops in its place.
        if (left < 0 && !thrown) { pulled.floatValue -= left * if (began <= CardLift.NUDGE * density) 1f else 0.35f; left = 0f }
        return by - left
    }

    private val state = ScrollableState(::move)
    override val isScrollInProgress get() = state.isScrollInProgress
    override fun dispatchRawDelta(delta: Float) = state.dispatchRawDelta(delta)
    override suspend fun scroll(scrollPriority: MutatePriority, block: suspend ScrollScope.() -> Unit) = state.scroll(scrollPriority, block)

    /** To the card (0) or the full view. */
    suspend fun goes(to: Float, spec: androidx.compose.animation.core.AnimationSpec<Float>) = scroll(MutatePriority.Default) {
        animate(now, to, 0f, spec) { v, _ -> scroll.dispatchRawDelta(v - now) }
        scroll.dispatchRawDelta(to - now)
        rests(to)
    }

    /** What a card does when it is let go: drawn up, it stays there, or goes on as far as it was thrown. */
    fun letsGo(spec: androidx.compose.animation.core.AnimationSpec<Float>) = object : FlingBehavior {
        override suspend fun ScrollScope.performFling(initialVelocity: Float): Float {
            if (pulled.floatValue > 0) {
                if (CardLift.closes(pulled.floatValue / density, -initialVelocity / density, began / density)) { close(); return 0f }
                animate(pulled.floatValue, 0f, -initialVelocity, spec) { v, _ -> pulled.floatValue = max(0f, v) }
                rests(now)
                return 0f
            }
            thrown = true
            try { usual?.run { performFling(initialVelocity) } } finally { thrown = false }
            rests(now)
            return 0f
        }
    }
}

/**
 * One title as a card: its picture, and a panel over its foot that is drawn up over it. Drawn up, the card is the whole screen.
 * [near]: in the middle or beside it. [rested]: how far it was drawn up when it was last left, in dp.
 */
@Composable
private fun DeckCard(title: Meta, middle: Boolean, near: Boolean, room: Room, rested: Float, landed: Boolean, pulled: androidx.compose.runtime.MutableFloatState, outs: (Boolean) -> Unit, step: (Int) -> Boolean) {
    val desk = LocalTitles.current
    val cards = LocalCardDesk.current
    val way = LocalWay.current
    val feel = LocalHapticFeedback.current
    val scope = rememberCoroutineScope()
    val density = LocalDensity.current
    val remind = LocalLibraryDesk.current?.let { rememberReminderMenu(it.reminders) }
    var asked by remember { mutableStateOf(rested > 0) }
    // Cards that are only passed ask for nothing.
    LaunchedEffect(near, middle) { if (near && !asked) { delay(250); asked = true } }
    // The rest of its page is made once it stands still.
    var still by remember { mutableStateOf(rested > 0) }
    LaunchedEffect(landed) { if (landed) still = true }
    val model = remember(title.id, desk, asked) { if (asked) desk.title(scope, title, null) else null }
    val state = model?.state?.collectAsState()?.value ?: TitleState(title)
    val covered = way.sources != null || way.film != null
    LaunchedEffect(model, covered) {
        if (model == null || covered) return@LaunchedEffect
        if (model.state.value.loaded) model.refresh() else model.load()
    }
    AsksAgain(state.failed) { model?.start() }
    val episodes = remember(model) { model?.takeIf { title.type != "movie" }?.let { desk.episodes(scope, it) } }
    LaunchedEffect(episodes) { episodes?.open() }
    val unmarked = episodes?.state?.collectAsState()?.value?.unsaved == true
    LaunchedEffect(unmarked) { if (unmarked) unsaved() }
    LaunchedEffect(title.id) { cards.learn(title) }

    // Very large words get more of the card.
    val art = (room.card.height * if (bigText) 0.3f else 0.5f).roundToInt().toFloat()
    // The panel stops below the two buttons at the top.
    val head = room.top + with(density) { 68.dp.toPx() }
    val rise = max(1f, room.card.top + art - head)
    val scroll = remember { ScrollState((rested * density.density).roundToInt()) }
    val lift = remember { Lift(scroll, pulled) }
    val spec = Motion.open.here<Float>()
    lift.rise = rise.roundToInt().toFloat(); lift.density = density.density; lift.usual = ScrollableDefaults.flingBehavior()
    lift.close = way::closeDeck
    lift.rests = { at -> way.deck?.let { if (it.shown.id == title.id) way.deck = it.copy(lift = min(at, lift.rise) / density.density, full = at >= lift.rise) } }
    val opened = middle && way.deck?.full == true
    LooksAhead(state, desk, covered || !opened)
    fun goes(up: Boolean) { scope.launch { lift.goes(if (up) lift.rise else 0f, spec) } }

    LaunchedEffect(middle) {
        // A card that is swiped away is a card again when it is come back to.
        if (!middle) { scroll.scrollTo(0); return@LaunchedEffect }
        launch { snapshotFlow { lift.now > CardLift.NUDGE * density.density }.collect { outs(it) } }
        launch { snapshotFlow { lift.far >= 1 }.drop(1).collect { if (it) feel.performHapticFeedback(HapticFeedbackType.TextHandleMove) } }
        launch { snapshotFlow { CardLift.closes(pulled.floatValue / density.density, 0f, lift.began / density.density) }.drop(1).collect { if (it) feel.performHapticFeedback(HapticFeedbackType.LongPress) } }
        // Back was pressed: the way it came.
        snapshotFlow { way.deck?.lift }.drop(1).collectLatest { if (it == 0f && lift.now > 2) lift.goes(0f, spec) }
    }

    val shown = state.meta
    val failed = state.failed && !state.arrived
    val place = remember { UUID.randomUUID().toString() }
    // By the id it was asked for with: its details often come with another one, and would start its trailer over.
    val spot = TrailerSpot(place, title.id)
    val isOut by remember { derivedStateOf { lift.far >= 1 } }
    val rests by remember { derivedStateOf { pulled.floatValue == 0f && lift.far < 1 } }
    PlaysTrailer(shown.takeIf { middle && model != null }, spot.takeIf { middle }, 1_000, middle && rests && shown.id !in TrailerStage.ended)
    val surface = Theme.surface

    Box(
        Modifier.layout { m, c ->
            // What the card covers now: its place in the row of cards, widening to the screen.
            val p = lift.far
            val w = lerp(room.card.width, room.screen.width, p).roundToInt(); val top = lerp(room.card.top, 0f, p).roundToInt()
            val it = m.measure(Constraints.fixed(w, lerp(room.card.bottom, room.screen.height, p).roundToInt() - top))
            layout(c.maxWidth, c.maxHeight) { it.place((c.maxWidth - w) / 2, top) }
        }
            .graphicsLayer {
                if (middle) translationY = pulled.floatValue
                clip = true; shape = RoundedCornerShape(round * (1 - lift.far))
            }
            .background(surface)
            .pointerInput(lift) { awaitEachGesture { awaitFirstDown(false, PointerEventPass.Initial); lift.began = lift.now } }
            .semantics {
                verticalScrollAxisRange = ScrollAxisRange({ lift.now }, { scroll.maxValue.toFloat() })
                scrollBy { _, y -> scope.launch { scroll.scrollTo((lift.now + y).roundToInt()); lift.rests(lift.now) }; true }
                customActions = listOf(
                    CustomAccessibilityAction(tr("Next title")) { step(1) }, CustomAccessibilityAction(tr("Previous title")) { step(-1) },
                    CustomAccessibilityAction(tr("View details")) { goes(true); true },
                )
            }
            .scrollable(lift, Orientation.Vertical, enabled = middle, reverseDirection = true, flingBehavior = remember(spec) { lift.letsGo(spec) })
            // A press on it isn't one beside it.
            .pointerInput(Unit) { detectTapGestures { } },
    ) {
        // As large as it is in the full view, and never another size: the card opens around it.
        Box(Modifier.layout { m, c ->
            val it = m.measure(Constraints.fixed(room.screen.width.roundToInt(), (art + room.card.top).roundToInt()))
            layout(c.maxWidth, c.maxHeight) { it.place((c.maxWidth - it.width) / 2, 0) }
        }) {
            val picture = cards.portrait(title)
            Art(picture?.url ?: shown.background ?: title.background, with(density) { (art + room.card.top).toDp() }, Modifier.fillMaxSize(), or = shown.background ?: title.background, without = shown.name)
            if (middle) TrailerBehind(spot)
            Spacer(Modifier.fillMaxSize().drawBehind { drawRect(Color.Black.copy(alpha = 0.6f * lift.far)) })
        }
        // As high as the screen and at its top, wherever the card's is: the panel goes as far as the finger does.
        Box(Modifier.layout { m, c ->
            val it = m.measure(Constraints.fixed(c.maxWidth, room.screen.height.roundToInt()))
            layout(c.maxWidth, c.maxHeight) { it.place(0, -lerp(room.card.top, 0f, lift.far).roundToInt()) }
        }) {
            Column(Modifier.fillMaxSize().verticalScroll(scroll, enabled = false)) {
                // The picture shows through here, and what is pressed on it lies on the panel's edge.
                Box(Modifier.fillMaxWidth().height(with(density) { (room.card.top + art).toDp() })) {
                    if (!isOut) Row(Modifier.align(Alignment.BottomStart).fillMaxWidth().graphicsLayer { alpha = (1 - lift.far * 2).coerceIn(0f, 1f) }.padding(12.dp), Arrangement.SpaceBetween, Alignment.Bottom) {
                        // Holds its corner while no trailer plays, so the button keeps to the other one.
                        Box { TrailerSign(spot.takeIf { middle }) }
                        val trailers = cards.trailers(shown)
                        if (trailers?.isEmpty() != true && trailers != null) Row(
                            Modifier.press { cards.playTrailer(shown) }.background(Color.Black.copy(alpha = 0.5f), pill).padding(horizontal = 14.dp, vertical = 9.dp),
                            Arrangement.spacedBy(6.dp), Alignment.CenterVertically,
                        ) {
                            Symbol("play.fill", size = 14.dp)
                            Text(tr("Full trailer"), style = Type.footnote.semibold, maxLines = 1)
                        }
                    }
                }
                // Its words keep the width they have on the card, so that no line breaks anew as it widens.
                val words = with(density) { room.card.width.toDp() } + 16.dp; val whole = with(density) { room.screen.width.toDp() }
                CompositionLocalProvider(LocalPageWidth provides whole, LocalRowsReach provides (whole - words) / 2) {
                    Panel(
                        title, state, model, episodes, whole = near && still && model != null && !failed,
                        Modifier.fillMaxWidth().heightIn(min = with(density) { (room.screen.height - head).toDp() })
                            .drawBehind { val r = 22.dp.toPx() * lift.far; drawRoundRect(surface, size = Size(size.width, size.height + r), cornerRadius = CornerRadius(r)) }
                            .fillMaxWidth().requiredWidth(words).padding(bottom = with(density) { room.foot.toDp() } + 110.dp),
                    )
                }
            }
        }
        Box(
            Modifier.align(Alignment.BottomCenter).fillMaxWidth().background(Brush.verticalGradient(0f to surface.copy(alpha = 0f), 0.25f to surface))
                .layout { m, c ->
                    val under = (room.foot * lift.far).roundToInt()
                    val it = m.measure(c)
                    layout(it.width, it.height + under) { it.place(0, 0) }
                }.padding(horizontal = Theme.inset).padding(top = 14.dp, bottom = 14.dp),
        ) {
            // A show whose details couldn't be had has no episode to play: it is asked for again.
            if (title.type != "movie" && failed) HeldButton(tr("Try again"), "arrow.clockwise", { emptyList() }) { model?.start() }
            else PlayButton(state, model)
        }
        // Scrolled on past the full view, the words go under the buttons.
        Spacer(Modifier.fillMaxWidth().height(with(density) { head.toDp() }).graphicsLayer { alpha = ((lift.now - rise) / 30.dp.toPx()).coerceIn(0f, 1f) }.background(Brush.verticalGradient(0.7f to surface, 1f to surface.copy(alpha = 0f))))
        Row(
            Modifier.fillMaxWidth().layout { m, c ->
                val it = m.measure(c)
                val down = (room.top * lift.far).roundToInt()
                layout(it.width, it.height + down) { it.place(0, down) }
            }.padding(12.dp),
            Arrangement.spacedBy(8.dp), Alignment.CenterVertically,
        ) {
            // Opened out, it goes back to the card the way it came; on the card, it closes.
            RoundButton("chevron.down", tr("Close"), size = 44.dp) { if (lift.now > CardLift.NUDGE * density.density) goes(false) else way.closeDeck() }
            Spacer(Modifier.weight(1f))
            if (!desk.kid) RoundButton("square.and.arrow.up", tr("Share"), size = 44.dp) { cards.share(shown) }
            AnimatedVisibility(
                opened && model != null && !failed && !desk.kid,
                enter = fadeIn(Motion.quick.here()) + expandHorizontally(Motion.quick.here(), Alignment.Start), exit = fadeOut(Motion.quick.here()) + shrinkHorizontally(Motion.quick.here(), Alignment.Start),
            ) {
                MenuButton({ model?.let { moreItems(state, it, episodes, desk, cards, way, scope, remind) }.orEmpty() }, tr("More"), Modifier.size(44.dp).glass(pill)) { Symbol("ellipsis", size = 21.dp) }
            }
        }
    }
}

/** What lies over the picture's foot: what the title is, what can be done with it, and, once it is asked for ([whole]), the rest of its page. */
@Composable
private fun Panel(title: Meta, state: TitleState, model: app.harbor.core.titles.TitleModel?, episodes: app.harbor.core.titles.EpisodesModel?, whole: Boolean, modifier: Modifier) {
    val desk = LocalTitles.current
    val way = LocalWay.current
    val shown = state.meta
    Column(modifier.padding(top = 8.dp), Arrangement.spacedBy(10.dp)) {
        Box(Modifier.align(Alignment.CenterHorizontally).size(38.dp, 4.dp).background(Theme.inkSubtle, pill))
        Column(Modifier.padding(horizontal = Theme.inset), Arrangement.spacedBy(3.dp)) {
            Text(shown.name, style = Type.title2.bold, maxLines = 2, overflow = TextOverflow.Ellipsis)
            Text(if (model != null) facts(state) else listOfNotNull(if (title.type == "movie") tr("Movie") else tr("TV show"), title.genres.firstOrNull()?.let { Words.current.text(it) }, title.releaseInfo).joinToString(" · "),
                color = Theme.inkMuted, style = Type.footnote, maxLines = 2, overflow = TextOverflow.Ellipsis)
        }
        Buttons(state, model, episodes, trailer = false)
        if (!whole) {
            // As it stands on the page that follows, so that nothing moves as that comes.
            (shown.description ?: title.description)?.takeIf { it.isNotBlank() }?.let { StoryPart(it) }
            return@Column
        }
        val parts = titleParts(state, model, episodes, rememberAnime(state), desk, way)
        // One after another: all in one frame, the card would stand still for a moment.
        var ready by remember { mutableIntStateOf(1) }
        LaunchedEffect(parts.size) { while (ready < parts.size) { withFrameNanos { }; ready++ } }
        Column(verticalArrangement = Arrangement.spacedBy(Theme.rows)) { parts.take(ready).forEach { (id, part) -> key(id) { part() } } }
    }
}
