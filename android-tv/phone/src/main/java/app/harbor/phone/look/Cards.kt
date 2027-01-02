package app.harbor.phone.look

import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.wrapContentHeight
import androidx.compose.foundation.text.BasicText
import androidx.compose.material3.LocalContentColor
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.layout.onPlaced
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.em
import app.harbor.core.base.tr
import app.harbor.phone.base.CardDesk
import app.harbor.phone.base.CardPicture
import app.harbor.phone.base.DeckSource
import app.harbor.phone.base.LocalCardDesk
import app.harbor.phone.base.LocalOpensDeck
import app.harbor.phone.base.forViewer
import app.harbor.phone.base.LocalWay
import app.harbor.tv.Meta
import kotlin.math.floor
import kotlin.math.roundToInt

/** How large cards are on a page of this width. */
object CardSize {
    private fun round(v: Float) = floor(v + 0.5f).dp
    fun poster(page: Dp): Dp = round((page - Theme.inset - Theme.gap * 3).value / 2.8f).coerceIn(104.dp, 150.dp)
    fun wide(page: Dp): Dp = round((page - Theme.inset - Theme.gap).value / 1.38f).coerceIn(230.dp, 340.dp)
    /** What goes on, and what came out: smaller than a wide card and a little higher, as its line of words stands in the picture. */
    fun continues(page: Dp): Dp = round(page.value * 0.6f).coerceIn(220.dp, 310.dp)
    /** Its height to its width. */
    const val CONTINUES_HEIGHT = 0.7f
    /** A grid across the page: how many stand beside each other. */
    fun across(page: Dp): Int = maxOf(3, ((page - Theme.inset * 2 + Theme.gap).value / (118 + Theme.gap.value)).toInt())
}

/** The poster in the language Settings ask artwork in, or the title's own. */
@Composable
fun PosterArt(title: Meta, side: Dp, modifier: Modifier = Modifier) {
    val desk = LocalCardDesk.current
    LaunchedEffect(title.id, desk) { desk.seekPoster(title) }
    Art(desk.poster(title) ?: title.poster, side, modifier, or = title.poster, without = title.name)
}

/**
 * A title's poster, which opens its page; held, it has what can be done with the title. [row]: the row it
 * stands in, as the page grows out of this very card. [width] null: the place around it says how wide.
 * [place]: its number in a row that counts. [note]: a line under it. [lined]: keeps room for that line
 * without one, as another card of its row has it.
 */
@Composable
fun PosterCard(title: Meta, row: String, modifier: Modifier = Modifier, width: Dp? = null, place: Int? = null, note: String? = null, lined: Boolean = false, more: () -> List<MenuItem> = { emptyList() }) {
    val desk = LocalCardDesk.current
    val way = LocalWay.current
    val from = "$row|${title.id}"
    val deck = LocalOpensDeck.current?.forViewer(desk.kid)
    val under = listOfNotNull(note, if (desk.tellsWatched && desk.isWatched(title)) tr("Watched") else null)
    val source = remember { MutableInteractionSource() }
    Column(modifier.then(if (width != null) Modifier.width(width) else Modifier.fillMaxWidth()).sinks(source), Arrangement.spacedBy(6.dp)) {
        PosterArt(
            title, (width ?: 130.dp) * 1.5f,
            Modifier.fillMaxWidth().aspectRatio(2f / 3f).semantics { contentDescription = if (place != null) "$place. ${title.name}" else title.name; if (under.isNotEmpty()) stateDescription = under.joinToString(", ") }
                .holdMenu(source, items = { titleMenu(title, desk) + more().ifEmpty { null }?.let { listOf(MenuItem.Line) + it }.orEmpty() }) { if (deck == null || !way.deals(deck, title.id)) way.open(title, from) }
                .growsPage(from).opensCard(title, deck).clip(Theme.posterShape),
        )
        if (place == null && (lined || under.isNotEmpty())) Fit(under.joinToString(" · ").ifEmpty { " " }, Type.caption, Modifier.clearAndSetSemantics { }, Theme.inkMuted, least = 0.75f)
    }
}

/** Says where on the screen this picture of a title is, for a card to grow out of it. [seen]: it is the one of its title that is to be seen. */
@Composable
fun Modifier.opensCard(title: Meta, deck: DeckSource?, picture: CardPicture = CardPicture.Poster, seen: Boolean = true): Modifier {
    if (deck == null) return this
    val posters = LocalWay.current.posters
    val at = remember { arrayOfNulls<LayoutCoordinates>(1) }
    DisposableEffect(posters, deck.row, title.id, seen) {
        at[0]?.takeIf { seen }?.let { posters.put(deck.row, title.id, it, picture) }
        onDispose { posters.drop(deck.row, title.id, at[0]) }
    }
    return onPlaced { at[0] = it; if (seen) posters.put(deck.row, title.id, it, picture) }
}

/** One of the ten most watched, with its number before it. */
@Composable
fun RankedCard(title: Meta, place: Int, row: String, width: Dp, modifier: Modifier = Modifier) {
    // A picture of a number, not words: it stays as large as the card whatever the font size is.
    val digits = with(LocalDensity.current) { (width * 0.8f).toSp() }
    Row(modifier, Arrangement.spacedBy(-width * 0.13f), Alignment.Bottom) {
        Box(Modifier.height(width * 0.62f).clearAndSetSemantics { }, Alignment.BottomStart) {
            BasicText(
                "$place", Modifier.wrapContentHeight(unbounded = true),
                style = TextStyle(brush = Brush.verticalGradient(listOf(Color.White.copy(alpha = 0.8f), Color.White.copy(alpha = 0.16f))), fontFamily = Inter, fontWeight = FontWeight.Black, fontSize = digits, letterSpacing = (-0.0625f).em, fontFeatureSettings = "tnum"),
            )
        }
        PosterCard(title, row, width = width, place = place)
    }
}

private val wideShade = Brush.verticalGradient(0f to Color.Black.copy(alpha = 0.12f), 0.5f to Color.Black.copy(alpha = 0.2f), 1f to Color.Black.copy(alpha = 0.78f))

/** A lying picture with words on its lower edge, or under it where the words are set very large. Its place says what a press does (`press`, `holdMenu`). */
@Composable
fun WideCard(url: String?, width: Dp, source: String, modifier: Modifier = Modifier, or: String? = null, mark: (@Composable () -> Unit)? = null, words: @Composable () -> Unit) {
    val big = bigText
    Column(modifier.width(width), Arrangement.spacedBy(8.dp)) {
        Box(Modifier.size(width, (width.value * 9 / 16).roundToInt().dp).growsPage(source, Theme.card).clip(Theme.cardShape)) {
            Art(url, width, Modifier.fillMaxSize(), or = or)
            Box(Modifier.fillMaxSize().background(wideShade))
            if (mark != null) Box(Modifier.align(Alignment.Center)) { mark() }
            if (!big) Box(Modifier.align(Alignment.BottomStart).padding(12.dp)) { words() }
        }
        if (big) words()
    }
}

private val nameShade = Brush.verticalGradient(0f to Color.Black.copy(alpha = 0.1f), 0.45f to Color.Black.copy(alpha = 0.25f), 1f to Color.Black.copy(alpha = 0.78f))

/** Somewhere to go, as a picture with its name in type on it: a kind of title, a prize, a list, a film series. [names] false: the picture says it already. [width] null: as wide as its place. */
@Composable
fun NameTile(
    name: String, art: String?, source: String, modifier: Modifier = Modifier, note: String? = null, or: String? = null, width: Dp? = null, height: Dp? = null,
    names: Boolean = true, font: TextStyle = Type.headline, more: () -> List<MenuItem> = { emptyList() }, go: () -> Unit,
) {
    val by = if (bigText) 1.4f else 1f
    val press = remember { MutableInteractionSource() }
    val room = if (width != null) Modifier.size(width * by, (height ?: (width.value * 9 / 16).roundToInt().dp) * by) else if (height != null) Modifier.fillMaxWidth().height(height * by) else Modifier.fillMaxWidth().aspectRatio(16f / 9f)
    Box(
        modifier.then(room).sinks(press).semantics(mergeDescendants = true) { contentDescription = listOfNotNull(name, note).joinToString(", ") }
            .holdMenu(press, items = more, go = go).growsPage(source, Theme.card).clip(Theme.cardShape),
    ) {
        Art(art, width ?: 200.dp, Modifier.fillMaxSize(), or = or)
        if (names) {
            Box(Modifier.fillMaxSize().background(nameShade))
            Column(Modifier.align(Alignment.BottomStart).padding(12.dp).clearAndSetSemantics { }, Arrangement.spacedBy(2.dp)) {
                if (note != null && !bigText) Fit(note, Type.caption.medium, color = Color.White.copy(alpha = 0.75f))
                Fit(name, font, color = Color.White, lines = 2, least = 0.6f)
            }
        }
    }
}

/** What stands on a card that plays: a Continue Watching one, or an episode that came out. */
data class PlayShown(
    val title: Meta,
    /** "S2 E5 · 24 min left" */
    val line: String,
    /** Its very own picture; null for the title's. */
    val url: String?,
    val or: String? = null,
    val logo: String? = null,
    /** Null where nothing of it was seen. */
    val progress: Float? = null,
    /** "clock" for one that isn't out yet. */
    val symbol: String = "play.fill",
    val source: String,
    /** The line as it is read out, where that says more. */
    val said: String = line,
)

/**
 * A card that plays: the title's lettering on its picture, which goes over into a soft band of itself with
 * one line of words, and at the line's end what else can be done. Set very large, the line stands under the picture.
 */
@Composable
fun ContinueCard(item: PlayShown, width: Dp, modifier: Modifier = Modifier, ratio: Float = CardSize.CONTINUES_HEIGHT, menu: () -> List<MenuItem>, go: () -> Unit) {
    val big = bigText
    val press = remember { MutableInteractionSource() }
    val shape = Theme.posterShape
    Column(modifier.width(width).sinks(press), Arrangement.spacedBy(4.dp)) {
        Box {
            Box(
                Modifier.size(width, (width.value * ratio).roundToInt().dp).semantics(mergeDescendants = true) { contentDescription = item.title.name; stateDescription = item.said }
                    .holdMenu(press, items = menu, go = go).growsPage(item.source).clip(shape).border(0.5.dp, Color.White.copy(alpha = 0.15f), shape),
            ) {
                Art(item.url ?: wideArt(item.title), width, Modifier.fillMaxSize(), or = item.or, melts = true)
                TitleMark(item.title, Modifier.align(Alignment.BottomCenter).padding(bottom = width * 0.17f).clearAndSetSemantics { }, item.logo, width * 0.62f, width * 0.24f, Type.title3.bold)
                if (!big) Box(Modifier.align(Alignment.BottomStart).heightIn(min = 36.dp).padding(start = 13.dp, end = 44.dp).clearAndSetSemantics { }, Alignment.CenterStart) { BandLine(item.symbol, item.line, item.progress) }
            }
            // Beside the card's own button and not in it: this one never plays.
            if (!big) More(item.title.name, menu, Modifier.align(Alignment.BottomEnd))
        }
        if (big) Row(verticalAlignment = Alignment.Top) { Box(Modifier.weight(1f).clearAndSetSemantics { }) { BandLine(item.symbol, item.line, item.progress) }; More(item.title.name, menu) }
    }
}

@Composable
private fun More(name: String, menu: () -> List<MenuItem>, modifier: Modifier = Modifier) = MenuButton(menu, "${tr("More")}, $name", modifier.size(52.dp, 48.dp)) {
    Box(Modifier.align(Alignment.BottomEnd).padding(end = 12.dp).height(36.dp), Alignment.Center) { Symbol("ellipsis", size = 20.dp, tint = Color.White.copy(alpha = 0.8f)) }
}

/** The line in a card's band: a sign, how far, and the words. */
@Composable
private fun BandLine(symbol: String, words: String, progress: Float?) = CompositionLocalProvider(LocalContentColor provides Color.White.copy(alpha = 0.82f)) {
    Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = if (bigText) Alignment.Top else Alignment.CenterVertically) {
        Symbol(symbol, size = 16.dp)
        if (progress != null) ProgressPill(progress, 26.dp, Modifier.padding(top = if (bigText) 8.dp else 0.dp), 0.28f)
        if (bigText) Text(words, style = Type.footnote, maxLines = 3) else Fit(words, Type.footnote, least = 0.85f)
    }
}

/** How far something was watched. */
@Composable
fun ProgressPill(progress: Float, width: Dp, modifier: Modifier = Modifier, back: Float = 0.22f) = Box(modifier.size(width, 4.dp).background(Color.White.copy(alpha = back), pill)) {
    Box(Modifier.size((width * progress.coerceIn(0f, 1f)).coerceAtLeast(4.dp), 4.dp).background(Color.White, pill))
}

/** What can be done with a title, wherever its card stands. */
fun titleMenu(title: Meta, desk: CardDesk, plays: Boolean = true): List<MenuItem> = buildList {
    if (plays) add(MenuItem.Deed(desk.playWord(title), "play") { desk.play(title) })
    val trailers = desk.trailers(title)
    if (trailers == null || trailers.isNotEmpty()) add(MenuItem.Deed(tr("Trailer"), "film", enabled = trailers != null) { desk.playTrailer(title) })
    if (desk.kid) return@buildList
    val saved = desk.isSaved(title)
    add(MenuItem.Deed(if (saved) tr("Remove from watchlist") else tr("Add to watchlist"), if (saved) "bookmark.slash" else "bookmark") { desk.save(title, !saved) })
    val seen = if (title.isMovie) desk.isWatched(title) else desk.isShowSeen(title)
    val mark = if (title.isMovie) { if (seen) tr("Mark as unwatched") else tr("Mark as watched") } else if (seen) tr("Mark released episodes as unwatched") else tr("Mark released episodes as watched")
    add(MenuItem.Deed(mark, if (seen) "eye.slash" else "eye") { desk.mark(title, !seen) })
    add(MenuItem.Sub(tr("Add to collection"), "rectangle.stack.badge.plus", listOf(MenuItem.Deed(tr("New collection"), "plus") { desk.newCollection(title) }) + desk.collections(title).map { c -> MenuItem.Deed(c.name, on = c.has) { desk.put(title, c.id, !c.has) } }))
    add(MenuItem.Deed(tr("Share"), "square.and.arrow.up") { desk.share(title) })
}
