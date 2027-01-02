package app.harbor.phone.pages.title

import app.harbor.phone.look.bigText
import androidx.compose.runtime.derivedStateOf
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.Orientation
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.gestures.draggable
import androidx.compose.foundation.gestures.rememberDraggableState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.systemBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.nestedscroll.NestedScrollConnection
import androidx.compose.ui.input.nestedscroll.NestedScrollSource
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.paneTitle
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Velocity
import androidx.compose.ui.unit.dp
import app.harbor.core.base.Words
import app.harbor.core.base.tr
import app.harbor.core.titles.TitleState
import app.harbor.phone.base.CardDeck
import app.harbor.phone.base.AsksAgain
import app.harbor.phone.base.CardDrag
import app.harbor.phone.look.HeldButton
import app.harbor.phone.base.LocalCardDesk
import app.harbor.phone.base.LocalWay
import app.harbor.phone.base.Page
import app.harbor.phone.look.Art
import app.harbor.phone.look.LocalPageWidth
import app.harbor.phone.look.LocalReduced
import app.harbor.phone.look.Motion
import app.harbor.phone.look.RoundButton
import app.harbor.phone.look.Symbol
import app.harbor.phone.look.Text
import app.harbor.phone.look.Theme
import app.harbor.phone.look.Type
import app.harbor.phone.look.bold
import app.harbor.phone.look.here
import app.harbor.phone.look.pill
import app.harbor.phone.look.press
import app.harbor.phone.look.semibold
import app.harbor.phone.pages.trailers.PlaysTrailer
import app.harbor.phone.pages.trailers.TrailerBehind
import app.harbor.phone.pages.trailers.TrailerSign
import app.harbor.phone.pages.trailers.TrailerSpot
import app.harbor.tv.Meta
import java.util.UUID
import kotlin.math.max
import kotlin.math.roundToInt
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

private val side = 24.dp
private val corner = RoundedCornerShape(30.dp)

/** A row's titles as cards over the page: swiped sideways for the next, pulled up for the whole page, down to close. */
@Composable
fun CardDeckPage(deck: CardDeck?) {
    // Kept as it was while it goes.
    val last = remember { mutableStateOf(deck) }
    if (deck != null) last.value = deck
    val spec = Motion.quick.here<Float>()
    val reduced = LocalReduced.current
    AnimatedVisibility(
        deck != null,
        enter = fadeIn(spec) + if (reduced) fadeIn(spec) else slideInVertically(Motion.quick.here()) { it / 3 },
        exit = fadeOut(spec) + if (reduced) fadeOut(spec) else slideOutVertically(Motion.quick.here()) { it / 3 },
    ) { last.value?.let { Cards(it) } }
}

@Composable
private fun Cards(deck: CardDeck) {
    val way = LocalWay.current
    val feel = LocalHapticFeedback.current
    val reduced = LocalReduced.current
    val scope = rememberCoroutineScope()
    val pager = rememberPagerState(deck.index) { way.deck?.titles?.size ?: deck.titles.size }
    var drag by remember { mutableFloatStateOf(0f) }
    /** On its way up into the full page. */
    val grows = remember { Animatable(0f) }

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
            if (page in now.titles.indices) way.deck = now.copy(index = page)
            if (page >= now.titles.size - 3) way.deckSource?.goesOn?.invoke()
        }
    }

    BoxWithConstraints(
        Modifier.fillMaxSize().semantics { paneTitle = way.deck?.shown?.name.orEmpty() }
            .drawBehind { drawRect(Color.Black.copy(alpha = 0.86f * (1 - (max(0f, drag) / (size.height * 0.6f)).coerceIn(0f, 1f)))) }
            .pointerInput(Unit) { detectTapGestures { way.closeDeck() } },
    ) {
        val page = maxWidth
        val height = with(LocalDensity.current) { constraints.maxHeight.toFloat() }
        // Read apart, so that a drag doesn't draw the cards anew at every step.
        val armed by remember(height) { derivedStateOf { CardDrag.end(0f, drag, drag, height) != CardDrag.End.Stay } }
        LaunchedEffect(armed) { if (armed) feel.performHapticFeedback(HapticFeedbackType.LongPress) }
        val pull = rememberDraggableState { by -> drag += by }
        fun open(title: Meta) {
            scope.launch {
                if (!reduced) grows.animateTo(1f, tween(220))
                way.open(Page.Title(title))
            }
        }
        HorizontalPager(
            pager, Modifier.fillMaxSize().systemBarsPadding().padding(top = 6.dp, bottom = 4.dp), PaddingValues(horizontal = side), pageSpacing = 10.dp, beyondViewportPageCount = 1,
            key = { way.deck?.titles?.getOrNull(it)?.id ?: deck.titles.getOrNull(it)?.id ?: it },
        ) { n ->
            val title = (way.deck ?: deck).titles.getOrNull(n) ?: return@HorizontalPager
            val middle = n == pager.currentPage
            fun step(by: Int): Boolean { scope.launch { pager.animateScrollToPage((n + by).coerceIn(0, pager.pageCount - 1)) }; return true }
            Box(
                Modifier.fillMaxSize()
                    .graphicsLayer {
                        if (!middle) return@graphicsLayer
                        translationY = if (drag < 0) drag * 0.35f else drag
                        val by = 1 + grows.value * ((page / (page - side * 2)) - 1)
                        scaleX = by; scaleY = by
                    }
                    .draggable(pull, Orientation.Vertical, onDragStopped = { speed ->
                        when (CardDrag.end(0f, drag, drag + speed * 0.15f, height)) {
                            CardDrag.End.Open -> { drag = 0f; open(title) }
                            CardDrag.End.Close -> way.closeDeck()
                            CardDrag.End.Stay -> Animatable(drag).animateTo(0f) { drag = value }
                        }
                    })
                    .pointerInput(Unit) { detectTapGestures { } }
                    .semantics {
                        customActions = listOf(CustomAccessibilityAction(tr("Next title")) { step(1) }, CustomAccessibilityAction(tr("Previous title")) { step(-1) }, CustomAccessibilityAction(tr("View details")) { open(title); true })
                    },
            ) {
                key(title.id) { DeckCard(title, middle, rests = middle && drag == 0f) { way.closeDeck() } }
            }
        }
    }
}

@Composable
private fun DeckCard(title: Meta, middle: Boolean, rests: Boolean, close: () -> Unit) {
    val desk = LocalTitles.current
    val cards = LocalCardDesk.current
    val scope = rememberCoroutineScope()
    var asked by remember { mutableStateOf(false) }
    // Cards that are only passed ask for nothing.
    LaunchedEffect(middle) { if (middle && !asked) { delay(250); asked = true } }
    val model = remember(title.id, desk, asked) { if (asked) desk.title(scope, title, null) else null }
    val state = model?.state?.collectAsState()?.value ?: TitleState(title)
    val way = LocalWay.current
    val covered = way.sources != null || way.film != null
    LaunchedEffect(model, covered) {
        if (model == null || covered) return@LaunchedEffect
        if (model.state.value.loaded) model.refresh() else model.load()
    }
    AsksAgain(state.failed) { model?.start() }
    val episodes = remember(model) { model?.takeIf { title.type != "movie" }?.let { desk.episodes(scope, it) } }
    LaunchedEffect(episodes) { episodes?.open() }
    LaunchedEffect(title.id) { cards.learn(title) }

    val shown = state.meta
    val place = remember { UUID.randomUUID().toString() }
    val spot = TrailerSpot(place, shown.id)
    PlaysTrailer(shown.takeIf { middle && model != null }, spot.takeIf { middle }, 1_000, rests)

    BoxWithConstraints(Modifier.fillMaxSize().clip(corner).background(Theme.surface)) {
        val width = maxWidth
        // Very large words get more of the card.
        val tall = maxHeight * if (bigText) 0.3f else 0.5f
        CompositionLocalProvider(LocalPageWidth provides width) {
            Column {
                Box(Modifier.fillMaxWidth().height(tall)) {
                    val picture = cards.portrait(title)
                    Art(picture?.url ?: shown.background ?: title.background, tall, Modifier.fillMaxSize(), or = shown.background ?: title.background, without = shown.name)
                    if (middle) TrailerBehind(spot)
                    Row(Modifier.fillMaxWidth().padding(12.dp), Arrangement.SpaceBetween) {
                        RoundButton("chevron.down", tr("Close"), size = 44.dp, go = close)
                        if (!desk.kid) RoundButton("square.and.arrow.up", tr("Share"), size = 44.dp) { cards.share(shown) }
                    }
                    Row(Modifier.align(Alignment.BottomStart).fillMaxWidth().padding(12.dp), Arrangement.SpaceBetween, Alignment.Bottom) {
                        // Holds its corner while no trailer plays, so the button keeps to the other one.
                        Box { TrailerSign(spot) }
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
                Box(Modifier.align(Alignment.CenterHorizontally).padding(top = 8.dp).size(38.dp, 4.dp).background(Theme.inkSubtle, pill))
                Column(Modifier.weight(1f).fillMaxWidth().padding(top = 10.dp), Arrangement.spacedBy(10.dp)) {
                    Column(Modifier.padding(horizontal = Theme.inset), Arrangement.spacedBy(3.dp)) {
                        Text(shown.name, style = Type.title2.bold, maxLines = 2, overflow = TextOverflow.Ellipsis)
                        Text(if (model != null) facts(state) else listOfNotNull(if (title.type == "movie") tr("Movie") else tr("TV show"), title.genres.firstOrNull()?.let { Words.current.text(it) }, title.releaseInfo).joinToString(" · "),
                            color = Theme.inkMuted, style = Type.footnote, maxLines = 2, overflow = TextOverflow.Ellipsis)
                    }
                    Buttons(state, model, episodes, trailer = false)
                    Text(shown.description ?: title.description.orEmpty(), Modifier.weight(1f, fill = false).padding(horizontal = Theme.inset), Theme.ink.copy(alpha = 0.75f), Type.subheadline, overflow = TextOverflow.Ellipsis)
                }
                Box(Modifier.fillMaxWidth().padding(horizontal = Theme.inset).padding(top = 8.dp, bottom = 14.dp)) {
                    // A show whose details couldn't be had has no episode to play: it is asked for again.
                    if (title.type != "movie" && state.failed && !state.arrived) HeldButton(tr("Try again"), "arrow.clockwise", { emptyList() }) { model?.start() }
                    else PlayButton(state, model)
                }
            }
        }
    }
}

/** Whether a drag down on such a page goes back: only one that scrolled nothing on its way, having begun at the top. */
class PullBack(private val far: Float) {
    private var moved = false
    private var pulled = 0f
    private var gone = false

    /** One step of a drag: how far the page went, and how far the finger went on past its top. True once. */
    fun scrolled(consumed: Float, left: Float): Boolean {
        if (consumed != 0f) moved = true
        if (moved || gone || left <= 0) return false
        pulled += left
        gone = pulled > far
        return gone
    }

    fun ended() { moved = false; pulled = 0f }
}

/** A page pulled up from a card: pulled down at its top, it goes back to it. */
@Composable
fun PullsBack(back: () -> Unit, page: @Composable () -> Unit) {
    val feel = LocalHapticFeedback.current
    val far = with(LocalDensity.current) { 110.dp.toPx() }
    val pulls = remember(back) {
        object : NestedScrollConnection {
            val pull = PullBack(far)
            override fun onPostScroll(consumed: Offset, available: Offset, source: NestedScrollSource): Offset {
                if (source == NestedScrollSource.UserInput && pull.scrolled(consumed.y, available.y)) { feel.performHapticFeedback(HapticFeedbackType.LongPress); back() }
                return Offset.Zero
            }
            override suspend fun onPreFling(available: Velocity): Velocity { pull.ended(); return Velocity.Zero }
        }
    }
    Box(Modifier.fillMaxSize().nestedScroll(pulls)) { page() }
}
