package app.harbor.phone.look

import android.view.accessibility.AccessibilityManager
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.collectIsDraggedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Outline
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.layout
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.currentStateAsState
import androidx.lifecycle.compose.LocalLifecycleOwner
import app.harbor.core.base.Words
import app.harbor.core.base.tr
import app.harbor.phone.base.DeckSource
import app.harbor.phone.base.LocalCardDesk
import app.harbor.phone.base.LocalWay
import app.harbor.phone.base.forViewer
import app.harbor.phone.base.Reach
import app.harbor.phone.pages.trailers.PlaysTrailer
import app.harbor.phone.pages.trailers.TrailerBehind
import app.harbor.phone.pages.trailers.TrailerSign
import app.harbor.phone.pages.trailers.TrailerSpot
import app.harbor.phone.pages.trailers.TrailerStage
import app.harbor.tv.Meta
import java.util.UUID
import kotlin.math.abs
import kotlin.math.roundToInt
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** How far the page was scrolled down and pulled below its top, in pixels. Read while drawing only. */
class PageMoves(val down: () -> Float = { 0f }, val pulled: () -> Float = { 0f })

val LocalPageMoves = staticCompositionLocalOf { PageMoves() }

/** The page is the one in sight: not under another, in another tab, or under a sheet or a film. */
val LocalInFront = compositionLocalOf { true }

/** The picture lies further back than the words on it: whichever way the page goes, it goes half as far. */
object Depth {
    fun held(moved: Float): Float = moved / 2
    fun light(up: Float, height: Float): Float = 1 - 0.8f * (up / height.coerceAtLeast(1f)).coerceIn(0f, 1f)
}

private fun bannerShade(foot: Color) = Brush.verticalGradient(0f to Color.Black.copy(alpha = 0.4f), 0.2f to Color.Transparent, 0.4f to Color.Transparent, 0.68f to Color.Black.copy(alpha = 0.55f), 1f to foot)

/** The longer side a banner's picture is drawn at. */
private fun bannerSide(tall: Boolean, height: Dp, width: Dp): Dp = if (tall) maxOf(height, width * 1.5f) else height * 16f / 9f

private val narrow = Regex("/t/p/w(\\d+)/")

/** The file it is drawn from: a lying picture is cut to a tall frame, so a card's file would be soft. */
fun bannerFile(url: String?, tall: Boolean, sidePx: Float): String? {
    val wide = url?.let { narrow.find(it) }?.groupValues?.get(1)?.toIntOrNull()
    if (tall || wide == null) return url
    // Posters come narrower, and stand in where a title has no other picture.
    return if (wide < 780) tmdbSize(url, "w1280") else sharpBackdrop(url, sidePx)
}

/**
 * Artwork to the page's top edge that melts into the page. What stands on it ([words]) lies at its lower
 * edge, and its glass shows the picture. [before]: the picture of the card the page grows out of. [tall]: a
 * standing picture, as wide as the page. [beside]: not in front yet. [aside]: how far it is swiped away, in pixels.
 * [foot]: what the picture ends in, the page's black or a lighter one where its edge is to be seen.
 * [still]: not at the page's top, so it neither reaches up with a pull nor lies further back.
 */
@Composable
fun Banner(
    url: String?, height: Dp, modifier: Modifier = Modifier, or: String? = null, before: String? = null, tall: Boolean = false, trailer: TrailerSpot? = null,
    beside: Boolean = false, aside: (() -> Float)? = null, foot: Color = Color.Black, still: Boolean = false, words: @Composable BoxScope.() -> Unit,
) {
    val page = LocalPageMoves.current
    val moves = remember(page, still) { if (still) PageMoves() else page }
    val shade = remember(foot) { bannerShade(foot) }
    val side = bannerSide(tall, height, LocalPageWidth.current)
    val px = with(LocalDensity.current) { side.toPx() }
    Behind(modifier.fillMaxWidth().height(height), {
        Box(Modifier.fillMaxWidth().height(height).graphicsLayer {
            val by = (size.height + moves.pulled()) / size.height
            scaleX = by; scaleY = by; transformOrigin = TransformOrigin(0.5f, 1f)
            // Wider than the page for as long as it is pulled, and its neighbours' would lie over it.
            alpha = if (beside && moves.pulled() > 0f) 0f else 1f
        }.clipToBounds()) {
            Box(Modifier.fillMaxSize().graphicsLayer {
                val up = moves.down().coerceAtMost(size.height)
                translationY = Depth.held(up)
                translationX = aside?.let { Depth.held(it()) } ?: 0f
                alpha = Depth.light(up, size.height)
            }) {
                Art(bannerFile(url, tall, px), side, Modifier.fillMaxSize(), or = or, first = url, before = before, waits = beside && !Reach.free, keeps = Alignment.TopCenter)
                if (trailer != null) TrailerBehind(trailer)
            }
            Box(Modifier.fillMaxSize().background(shade))
        }
    }) { Box(Modifier.align(Alignment.BottomCenter).fillMaxWidth(), Alignment.BottomCenter, content = words) }
}

/** Most of the page: what comes after it is seen to be there. */
fun heroHeight(page: Dp): Dp = maxOf(500.dp, (page.value * 0.72f).roundToInt().dp)

/** Cuts a hanging picture's foot round and nothing else: grown by a pull, it reaches as far up as it likes. */
private object HangingFoot : Shape {
    override fun createOutline(size: Size, layoutDirection: LayoutDirection, density: Density): Outline {
        val round = CornerRadius(with(density) { 30.dp.toPx() })
        return Outline.Rounded(RoundRect(0f, -size.height, size.width, size.height, bottomRightCornerRadius = round, bottomLeftCornerRadius = round))
    }
}

/** Whether the big picture goes on by itself: only while it is seen, left alone, and nobody asked for less. */
data class HeroTurning(
    val count: Int = 0, val shown: Boolean = true, val covered: Boolean = false, val touched: Boolean = false,
    /** Animations are off. */
    val still: Boolean = false,
    /** The page is read out. */
    val spoken: Boolean = false,
    /** The app isn't in front. */
    val away: Boolean = false,
    /** Its title's trailer is seen in its place. */
    val plays: Boolean = false,
) { val goes: Boolean get() = count > 1 && shown && !covered && !touched && !still && !spoken && !away && !plays }

/** TalkBack reads the page and is touched to find things. */
@Composable
fun spoken(): Boolean = LocalContext.current.getSystemService(AccessibilityManager::class.java)?.isTouchExplorationEnabled == true

/**
 * The big picture of a page: a few titles, turned by hand and without an end, and by itself once it was left alone.
 * [hangs]: from the screen's top edge, as wide as the page, with a rounded foot.
 */
@Composable
fun HeroPager(titles: List<Meta>, height: Dp, modifier: Modifier = Modifier, trailers: Boolean = false, hangs: Boolean = false, still: Boolean = false) {
    if (titles.isEmpty()) return
    var front by rememberSaveable { mutableStateOf<String?>(null) }
    // Other titles are another picture, which begins where this one was, if that is still among them.
    key(titles.map { it.id }) { HeroSlides(titles, height, modifier, trailers, hangs, still, front) { front = it } }
}

/** How many slides on, or back, from one title to another: the shorter way round. */
internal fun turnsTo(at: Int, to: Int, count: Int): Int = (to - at).mod(count).let { if (it * 2 > count) it - count else it }

@Composable
private fun HeroSlides(titles: List<Meta>, height: Dp, modifier: Modifier, trailers: Boolean, hangs: Boolean, still: Boolean, front: String?, onFront: (String) -> Unit) {
    val desk = LocalCardDesk.current
    val way = LocalWay.current
    val moves = LocalPageMoves.current
    val spoken = spoken()
    val reduced = LocalReduced.current
    val count = titles.size
    // Each title has many slides, so that the last is followed by the first.
    val rounds = if (count > 1 && !spoken) 60 else 1
    val middle = count * (rounds / 2)
    val state = rememberPagerState(middle + titles.indexOfFirst { it.id == front }.coerceAtLeast(0)) { count * rounds }
    val at = state.currentPage % count
    val place = remember { UUID.randomUUID().toString() }
    fun spot(slide: Int) = if (trailers) TrailerSpot(place, titles[slide % count].id, slide) else null
    val scope = rememberCoroutineScope()
    val dragged by state.interactionSource.collectIsDraggedAsState()
    val seen by with(LocalDensity.current) { remember(height) { derivedStateOf { moves.down() < height.toPx() * 0.7f } } }
    val pulled by remember { derivedStateOf { moves.pulled() > 1f } }
    val life by LocalLifecycleOwner.current.lifecycle.currentStateAsState()
    val here = LocalInFront.current
    val now = spot(state.currentPage)
    val turning = HeroTurning(count, seen, !here, dragged || pulled, reduced, spoken, !life.isAtLeast(Lifecycle.State.RESUMED), TrailerStage.shows(now))
    val gone = remember { Animatable(0f) }

    suspend fun step(by: Int) {
        if (by == 0) return
        val next = state.currentPage + by
        if (next !in 0 until count * rounds) state.scrollToPage(middle)
        else if (reduced) state.scrollToPage(next)
        else state.animateScrollToPage(next, animationSpec = Move(0.7f + 0.1f * abs(by)).spec())
    }

    // Pressed, it opens its titles' cards, and turns to the one that is shown. They come up from below: the big picture is
    // nearly a card's own size, and grown out of it the two lay across each other.
    val all by rememberUpdatedState(titles)
    val deck = remember(titles.first().id) { DeckSource("hero ${titles.first().id}", { all }) }
    val dealt = way.deck?.takeIf { it.row == deck.row }?.shown?.id
    LaunchedEffect(dealt) {
        val i = titles.indexOfFirst { it.id == dealt }.takeIf { it >= 0 && it != at } ?: return@LaunchedEffect
        val next = state.currentPage + if (rounds == 1) i - at else turnsTo(at, i, count)
        state.scrollToPage(if (next in 0 until count * rounds) next else middle + i)
    }

    LaunchedEffect(at) { onFront(titles[at].id) }
    LaunchedEffect(at, desk) {
        desk.learn(titles[at])
        desk.learn(titles[(at + 1) % count], next = true)
        desk.learn(titles[(at + count - 1) % count])
    }
    LaunchedEffect(at, turning.goes) {
        gone.snapTo(0f)
        if (!turning.goes) return@LaunchedEffect
        var time = 8_000
        if (now != null) {
            // One whose trailer was seen to the end has been looked at.
            if (now.title in TrailerStage.ended) time = 800
            // A trailer that is on its way is waited for, and only a picture that stays one has its time counted.
            for (i in 0 until 30) { delay(200); if (TrailerStage.awaited != now) break }
        }
        gone.animateTo(1f, tween(time, easing = LinearEasing))
        scope.launch { step(1) }
    }
    PlaysTrailer(titles[at], now, 1_500, here && seen && !dragged && !pulled, titles[(at + 1) % count].takeIf { count > 1 })

    Box(modifier.fillMaxWidth().layout { m, c ->
        // Pulled, it is drawn taller but takes no more room: what stands under it would follow on its spring, and late.
        val it = m.measure(Constraints.fixed(c.maxWidth, height.roundToPx() + if (still) 0 else moves.pulled().roundToInt()))
        layout(it.width, height.roundToPx()) { it.place(0, 0) }
    }.then(if (hangs) Modifier.clip(HangingFoot) else Modifier)) {
        HorizontalPager(state, Modifier.fillMaxSize(), beyondViewportPageCount = 1, key = { it }) { slide ->
            Box(Modifier.fillMaxSize(), Alignment.BottomCenter) { HeroSlide(titles[slide % count], height, slide, deck.forViewer(desk.kid), spot(slide), hangs, still, beside = slide != state.currentPage) { state.getOffsetDistanceInPages(slide) } }
        }
        if (count > 1) HeroDots(count, at, { if (TrailerStage.shows(now)) TrailerStage.done else if (now != null && now.title in TrailerStage.ended || reduced || spoken) 1f else gone.value }, Modifier.align(Alignment.BottomCenter).offset(y = if (hangs) 0.dp else 16.dp)) { i ->
            scope.launch { step(if (rounds == 1) i - at else turnsTo(at, i, count)) }
        }
        TrailerSign(now, Modifier.align(Alignment.BottomEnd).padding(end = 10.dp, bottom = if (hangs) 44.dp else 25.dp))
    }
}

@Composable
private fun HeroSlide(title: Meta, height: Dp, slide: Int, deck: DeckSource?, spot: TrailerSpot?, hangs: Boolean, still: Boolean, beside: Boolean, distance: () -> Float) {
    val desk = LocalCardDesk.current
    val way = LocalWay.current
    val feel = LocalHapticFeedback.current
    val source = "hero|$slide"
    val picture = desk.portrait(title)
    val width = with(LocalDensity.current) { LocalPageWidth.current.toPx() }
    // The next one comes from the other side where words run from the right.
    val hand = if (LocalLayoutDirection.current == LayoutDirection.Rtl) -1 else 1
    Banner(
        picture?.url, height,
        Modifier.growsPage(source, 0.dp)
            .clickable(remember { MutableInteractionSource() }, null, onClickLabel = tr("View details")) { if (deck == null || !way.deals(deck, title.id)) way.open(title, source) },
        or = title.backdrop.takeIf { picture != null }, tall = picture?.tall == true, trailer = spot, beside = beside, aside = { -distance() * width * hand }, foot = if (hangs) Theme.surface else Color.Black, still = still,
    ) {
        Column(Modifier.fillMaxWidth().padding(bottom = if (hangs) 40.dp else 24.dp).graphicsLayer { alpha = (1 - abs(distance()) * 1.6f).coerceIn(0f, 1f) }, Arrangement.spacedBy(14.dp), Alignment.CenterHorizontally) {
            TitleMark(title, width = 270.dp, height = 100.dp)
            HeroFacts(title)
            title.description?.takeIf { it.isNotEmpty() && !bigText }?.let { Text(it, Modifier.padding(horizontal = 34.dp), style = Type.subheadline, textAlign = TextAlign.Center, maxLines = 2, overflow = TextOverflow.Ellipsis) }
            FlowRow(horizontalArrangement = Arrangement.spacedBy(12.dp, Alignment.CenterHorizontally), verticalArrangement = Arrangement.spacedBy(10.dp), itemVerticalAlignment = Alignment.CenterVertically) {
                MainButton(desk.playWord(title), symbol = "play.fill", wide = false) { desk.play(title) }
                if (!desk.kid) {
                    val saved = desk.isSaved(title)
                    RoundButton(if (saved) "checkmark" else "plus", if (saved) tr("Remove from watchlist") else tr("Add to watchlist")) { feel.performHapticFeedback(HapticFeedbackType.TextHandleMove); desk.save(title, !saved) }
                }
            }
        }
    }
}

/** Which one is in front, and how much of its time has gone by. Pressed, a dot leads to its title. */
@Composable
fun HeroDots(count: Int, now: Int, gone: () -> Float, modifier: Modifier = Modifier, go: (Int) -> Unit) {
    val side = if (LocalLayoutDirection.current == LayoutDirection.Rtl) -1 else 1
    // The dots are small, and what is pressed for them isn't: the nearest one is meant.
    Row(
        modifier.pointerInput(count, now, side) { detectTapGestures { go(HeroDot.nearest((if (side < 0) size.width - it.x else it.x).toDp(), count, now)) } }.height(40.dp).padding(horizontal = HeroDot.side).clearAndSetSemantics { },
        Arrangement.spacedBy(HeroDot.gap), Alignment.CenterVertically,
    ) {
        repeat(count) { i ->
            val w by animateDpAsState(if (i == now) HeroDot.long else HeroDot.dot, Motion.quick.here(), label = "dot")
            Box(Modifier.size(w, HeroDot.dot).background(Color.White.copy(alpha = 0.35f), pill)) {
                if (i == now) Box(Modifier.fillMaxSize().graphicsLayer { clip = true; shape = pill }.graphicsLayer {
                    translationX = (HeroDot.dot.toPx() + (size.width - HeroDot.dot.toPx()) * gone() - size.width) * side
                }.background(Color.White, pill))
            }
        }
    }
}

object HeroDot {
    val dot = 7.5.dp; val long = 25.dp; val gap = 9.5.dp; val side = 22.dp

    /** The dot nearest to where the row was pressed. */
    fun nearest(x: Dp, count: Int, now: Int): Int = (0 until count).minByOrNull { i ->
        val middle = side + (dot + gap) * i + (if (i > now) long - dot else 0.dp) + (if (i == now) long else dot) / 2
        abs((middle - x).value)
    } ?: now
}

/** What it is, when and how long, on one line. */
@Composable
fun HeroFacts(title: Meta, modifier: Modifier = Modifier) {
    val known = LocalCardDesk.current.known(title)
    val genres = title.genres.ifEmpty { known?.genres.orEmpty() }.take(2)
    val words = listOfNotNull(
        if (title.isMovie) tr("Movie") else tr("TV show"), (known?.years ?: title.releaseInfo)?.let(LineWords::years)?.ifEmpty { null },
        lengthShown(known?.length ?: title.runtime), genres.joinToString(", ") { Words.current.text(it) }.ifEmpty { null },
    )
    Fit(words.joinToString(" · "), Type.subheadline.medium, modifier.padding(horizontal = Theme.inset), Color.White.copy(alpha = 0.72f), if (bigText) 2 else 1, 0.8f, TextAlign.Center)
}

private val hoursSaid = Regex("(\\d+)\\s*h")
private val afterHours = Regex("^.*?h[a-z]*\\.?")
private val number = Regex("\\d+")

/** A running time in the app's own words: addons say "148 min", "2h 28min" or "148", in English. */
fun lengthShown(said: String?): String? {
    val s = said?.lowercase()?.ifEmpty { null } ?: return null
    val hours = hoursSaid.find(s)?.groupValues?.get(1)?.toIntOrNull() ?: 0
    val rest = if (hours > 0) s.replaceFirst(afterHours, "") else s
    val minutes = hours * 60 + (number.find(rest)?.value?.toIntOrNull() ?: 0)
    return if (minutes > 0) tr("{n} min", "n" to minutes) else null
}
