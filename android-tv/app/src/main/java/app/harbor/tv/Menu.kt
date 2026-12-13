package app.harbor.tv

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.tween
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.layout.Row
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.lerp
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.focusGroup
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.Modifier
import androidx.compose.ui.composed
import androidx.compose.ui.focus.FocusDirection
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.tv.material3.ExperimentalTvMaterial3Api
import androidx.tv.material3.Text

/*
 * Holding OK on a card opens a short menu beside the page: the TV's form of the Mac's
 * right-click (Remove from Continue Watching, Mark as watched, the Watchlist).
 */

/** One line of the menu. `leaves`: the card goes away, so focus first steps to its neighbour. */
class MenuAction(val label: String, val leaves: Boolean = false, val run: () -> Unit)

class CardMenu(val title: String, val detail: String?, val actions: List<MenuAction>, val returnTo: FocusRequester)

private val SelectKeys = setOf(Key.DirectionCenter, Key.Enter, Key.NumPadEnter)

/**
 * Holding OK opens the card's menu; a press still opens the card. The hold is the remote's
 * key repeat, which starts about half a second in, and the release that ends it is kept from
 * the card.
 */
internal fun Modifier.holdMenu(model: AppModel, menu: (FocusRequester) -> CardMenu): Modifier = composed {
    val me = remember { FocusRequester() }
    val held = remember { BooleanArray(1) }
    focusRequester(me).onPreviewKeyEvent { e ->
        // A kid profile gets no hold menu: the Watchlist and watched marks stay with the grown-ups.
        if (e.key !in SelectKeys || model.kid) return@onPreviewKeyEvent false
        when (e.type) {
            KeyEventType.KeyDown -> when {
                e.nativeKeyEvent.repeatCount == 0 -> { held[0] = false; false }
                held[0] -> true
                else -> { held[0] = true; model.menu = menu(me); true }
            }
            KeyEventType.KeyUp -> if (held[0]) { held[0] = false; true } else false
            else -> false
        }
    }
}

/** "S2 · E8" from a video id ("tt…:2:8"; "kitsu:42:8" is season 1). */
internal fun seasonEpisode(id: String, videoId: String?): Pair<Int, Int>? {
    val rest = videoId?.removePrefix(id)?.removePrefix(":")?.split(':')?.mapNotNull { it.toIntOrNull() } ?: return null
    return when {
        rest.size >= 2 -> rest[rest.size - 2] to rest.last()
        rest.size == 1 -> 1 to rest[0]
        else -> null
    }
}

private fun watchlistAction(model: AppModel, m: Meta): MenuAction {
    val on = model.inWatchlist(m.id)
    return MenuAction(if (on) "Remove from Watchlist" else "Add to Watchlist") { model.setLibrary(m, !on) }
}

/** A Continue Watching card. Marking it watched also takes it off the row: it's finished. */
fun continueMenu(model: AppModel, item: LibItem, returnTo: FocusRequester): CardMenu {
    val ep = if (item.type == "movie") null else seasonEpisode(item._id, item.state?.video_id)
    return CardMenu(
        item.name, ep?.let { (s, e) -> "S$s · E$e" },
        listOf(
            // A press on the card resumes; this is the way to its page (episodes, sources, cast).
            MenuAction("Go to ${if (item.type == "movie") "film" else "show"}") { model.openDetail(Screen.Detail(item.type, item._id, item.name, item.poster, item.state?.video_id)) },
            MenuAction("Remove from Continue Watching", leaves = true) { model.removeFromContinue(item) },
            MenuAction("Mark as watched", leaves = true) {
                model.setWatched(item.type, item._id, item.name, item.poster, ep?.first, ep?.second, true)
            },
            watchlistAction(model, Meta(id = item._id, type = item.type, name = item.name, poster = item.poster)),
        ),
        returnTo,
    )
}

/** A card on the New episodes row. Either line takes it off the row. */
fun newEpisodeMenu(model: AppModel, ep: NewEpisode, returnTo: FocusRequester): CardMenu =
    CardMenu(
        ep.seriesName, "S${ep.season} · E${ep.episode}  ${ep.title}",
        listOf(
            MenuAction("Dismiss", leaves = true) { model.dismissNewEpisode(ep) },
            MenuAction("Mark as watched", leaves = true) {
                model.setWatched("series", ep.seriesId, ep.seriesName, ep.poster, ep.season, ep.episode, true)
                model.dismissNewEpisode(ep)
            },
        ),
        returnTo,
    )

/**
 * The rail's profile: the other profiles, one press away, as Netflix's rail switches profile
 * without leaving the page. One with a PIN asks for it first; "Who's watching?" is the full screen.
 */
fun profileMenu(model: AppModel, returnTo: FocusRequester): CardMenu {
    val me = model.active
    val others = model.profiles.filter { it.syncId != me?.syncId }
    return CardMenu(
        "Switch profile", me?.let { "Watching as ${it.name}" },
        others.map { p ->
            MenuAction(p.name + if (model.pins.has(p.syncId)) "  · PIN" else "") { model.choose(p) }
        } + MenuAction("Who's watching?") { model.switchProfile() },
        returnTo,
    )
}

/** A poster: the Watchlist, and for a film its watched mark. */
fun posterMenu(model: AppModel, m: Meta, returnTo: FocusRequester): CardMenu {
    val actions = mutableListOf<MenuAction>()
    // Taken out on My Library, the poster leaves the page.
    actions += watchlistAction(model, m).let { a -> if (model.inWatchlist(m.id)) MenuAction(a.label, leaves = model.place == Place.Library, a.run) else a }
    if (m.type == "movie") {
        val watched = model.filmWatched(m.id)
        actions += MenuAction(if (watched) "Mark as unwatched" else "Mark as watched") {
            model.setWatched("movie", m.id, m.name, m.poster, null, null, !watched)
        }
    }
    return CardMenu(m.name, null, actions, returnTo)
}

/** An episode on the title page. */
fun episodeMenu(model: AppModel, meta: Meta, v: Video, watched: Boolean, returnTo: FocusRequester): CardMenu =
    CardMenu(
        meta.name, "S${v.season} · E${v.episode}  ${v.label}",
        listOf(
            MenuAction(if (watched) "Mark as unwatched" else "Mark as watched") {
                model.setWatched(meta.type, meta.id, meta.name, meta.poster, v.season, v.episode, !watched)
            },
        ),
        returnTo,
    )

/**
 * The open menu: a small sheet resting off the right edge over a dimmed page, as tall as its
 * choices, as tvOS shows what can be done with a thing. Back closes it and
 * focus goes back to the card; a choice that takes the card away hands focus to its neighbour
 * first, so the page never loses it.
 */
@OptIn(ExperimentalTvMaterial3Api::class, ExperimentalComposeUiApi::class)
@Composable
fun CardMenuPanel(model: AppModel) {
    val fx = LocalFx.current
    val menu = model.menu
    // Kept while it slides away.
    var shown by remember { mutableStateOf<CardMenu?>(null) }
    if (menu != null) shown = menu
    val open = remember { BooleanArray(1) }
    open[0] = menu != null
    // The hold that opened the menu ends in a release here; only a fresh press chooses.
    val armed = remember { BooleanArray(1) }
    val first = remember { FocusRequester() }
    val focus = LocalFocusManager.current

    fun close(action: MenuAction?) {
        val m = model.menu ?: return
        open[0] = false
        model.menu = null
        runCatching { m.returnTo.requestFocus() }
        if (action?.leaves == true && !focus.moveFocus(FocusDirection.Right)) focus.moveFocus(FocusDirection.Left)
        action?.run?.invoke()
    }

    LaunchedEffect(menu) {
        if (menu == null) return@LaunchedEffect
        armed[0] = false
        runCatching { first.requestFocus() }
    }
    Box(Modifier.fillMaxSize(), contentAlignment = Alignment.CenterEnd) {
        // The page dims behind the menu, so the choice in front reads as the only thing to do. One
        // flat colour: every tier affords it.
        val dim = animateFloatAsState(if (menu != null) 1f else 0f, tween(if (menu != null) fx.fadeInMs + 120 else fx.fadeOutMs + 120), label = "menuDim")
        val dimmed by remember { androidx.compose.runtime.derivedStateOf { dim.value > 0f } }
        if (dimmed) Box(Modifier.fillMaxSize().drawBehind { drawRect(Color.Black, alpha = 0.58f * dim.value) })
        AnimatedVisibility(
            menu != null,
            // Slid only, never faded: a fade would cut the sheet's shadow at its layer's edge.
            enter = slideInHorizontally(tween(fx.fadeInMs + 160, easing = Settle)) { it },
            exit = slideOutHorizontally(tween(fx.fadeOutMs + 140, easing = Leave)) { it },
        ) {
            val m = shown ?: return@AnimatedVisibility
            Column(
                Modifier.padding(start = 40.dp, end = 32.dp).width(372.dp)
                    .focusShadow { 1f }
                    .background(Color(0xFF15171A), RoundedCornerShape(24.dp))
                    .focusGroup()
                    .focusProperties { exit = { if (open[0]) FocusRequester.Cancel else FocusRequester.Default } }
                    .onPreviewKeyEvent { e ->
                        when {
                            // Back as a key, as in the player: Compose turns it into a focus exit,
                            // which the panel holds. Closed on the release, so the app's own Back
                            // handler never sees it.
                            e.key == Key.Back -> { if (e.type == KeyEventType.KeyUp) close(null); true }
                            e.key in SelectKeys -> {
                                if (e.type == KeyEventType.KeyDown && e.nativeKeyEvent.repeatCount == 0) armed[0] = true
                                !armed[0]
                            }
                            else -> open[0] && (e.key == Key.DirectionLeft || e.key == Key.DirectionRight)
                        }
                    }
                    .padding(start = 14.dp, end = 14.dp, top = 22.dp, bottom = 14.dp),
            ) {
                Text(
                    m.title, Modifier.padding(horizontal = 12.dp).arrive(m, 0),
                    style = H.label.copy(fontSize = 22.sp_(), fontWeight = FontWeight.SemiBold), maxLines = 2, overflow = TextOverflow.Ellipsis,
                )
                m.detail?.let {
                    Spacer(Modifier.height(4.dp))
                    Text(it, Modifier.padding(horizontal = 12.dp).arrive(m, 1), style = H.body.copy(color = H.text.copy(alpha = 0.62f), fontSize = 14.sp_()), maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
                Spacer(Modifier.height(16.dp))
                m.actions.forEachIndexed { i, a ->
                    MenuRow(a.label, Modifier.arrive(m, 2 + i).then(if (i == 0) Modifier.focusRequester(first) else Modifier)) { close(a) }
                    if (i < m.actions.lastIndex) Spacer(Modifier.height(4.dp))
                }
            }
        }
    }
}

/** One of the menu's choices: plain words on the sheet, filled light and lifted with the focus. */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun MenuRow(label: String, modifier: Modifier, onClick: () -> Unit) {
    val fx = LocalFx.current
    var focused by remember { mutableStateOf(false) }
    val lift = animateFloatAsState(if (focused) 1f else 0f, tween(fx.liftMs), label = "menuRow")
    Row(
        modifier.fillMaxWidth()
            .controlLift(focused, by = 0.3f)
            .drawBehind { drawRoundRect(lerp(Color.Transparent, H.light, lift.value), cornerRadius = androidx.compose.ui.geometry.CornerRadius(12.dp.toPx())) }
            .onFocusChanged { focused = it.isFocused }
            .clickable(interactionSource = null, indication = null, onClick = onClick)
            .padding(horizontal = 12.dp, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        androidx.compose.foundation.text.BasicText(
            label, Modifier.weight(1f),
            style = H.label.copy(fontSize = 17.sp_(), fontWeight = FontWeight.Medium),
            maxLines = 1, overflow = TextOverflow.Ellipsis, color = { lerp(H.text.copy(alpha = 0.86f), H.onLight, lift.value) },
        )
    }
}
