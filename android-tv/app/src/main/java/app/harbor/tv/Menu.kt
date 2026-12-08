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
        if (e.key !in SelectKeys) return@onPreviewKeyEvent false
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
                model.removeFromContinue(item)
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
 * The open menu, sliding in over the right of the screen like the sources. Back closes it and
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
        // The page dims behind the menu, so the choice in front reads as the only thing to do.
        AnimatedVisibility(menu != null, enter = fadeIn(tween(fx.fadeInMs + 120)), exit = fadeOut(tween(fx.fadeOutMs + 120))) {
            Box(Modifier.fillMaxSize().background(Brush.horizontalGradient(0f to Color(0x33000000), 1f to Color(0xB3000000))))
        }
        AnimatedVisibility(
            menu != null,
            enter = slideInHorizontally(tween(fx.fadeInMs + 120)) { it },
            exit = slideOutHorizontally(tween(fx.fadeOutMs + 120)) { it },
        ) {
            val m = shown ?: return@AnimatedVisibility
            Column(
                Modifier.fillMaxHeight().fillMaxWidth(0.4f)
                    .background(Brush.horizontalGradient(0f to Color(0xE6101214), 0.25f to Color(0xFA101214), 1f to Color(0xFF0C0E10)))
                    .drawBehind { drawRect(Color.White.copy(alpha = 0.08f), size = Size(1.dp.toPx(), size.height)) }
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
                    .padding(horizontal = 36.dp, vertical = 40.dp),
                verticalArrangement = Arrangement.Center,
            ) {
                Eyebrow("Options", Modifier.arrive(m, 0))
                Spacer(Modifier.height(8.dp))
                Text(
                    m.title, Modifier.arrive(m, 0),
                    style = H.label.copy(fontSize = 28.sp_(), fontWeight = FontWeight.SemiBold), maxLines = 2, overflow = TextOverflow.Ellipsis,
                )
                m.detail?.let {
                    Spacer(Modifier.height(6.dp))
                    Text(it, Modifier.arrive(m, 1), style = H.body.copy(color = H.text.copy(alpha = 0.62f)), maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
                Spacer(Modifier.height(28.dp))
                m.actions.forEachIndexed { i, a ->
                    MenuRow(a.label, Modifier.arrive(m, 2 + i).then(if (i == 0) Modifier.focusRequester(first) else Modifier)) { close(a) }
                    Spacer(Modifier.height(6.dp))
                }
            }
        }
    }
}

@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun MenuRow(label: String, modifier: Modifier, onClick: () -> Unit) {
    val fx = LocalFx.current
    var focused by remember { mutableStateOf(false) }
    val lift by animateFloatAsState(if (focused) 1f else 0f, tween(fx.fadeInMs), label = "menuRow")
    val squish = pressSquish(focused)
    Row(
        modifier.fillMaxWidth()
            .graphicsLayer { val k = (1f + 0.025f * lift) * squish.value; scaleX = k; scaleY = k }
            .background(lerp(Color.White.copy(alpha = 0.06f), H.light, lift), RoundedCornerShape(14.dp))
            .onFocusChanged { focused = it.isFocused }
            .then(squish.keys)
            .clickable(interactionSource = null, indication = null, onClick = onClick)
            .padding(horizontal = 20.dp, vertical = 15.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(
            label, Modifier.weight(1f),
            style = H.label.copy(color = lerp(H.text.copy(alpha = 0.86f), H.onLight, lift), fontWeight = FontWeight.Medium),
            maxLines = 1, overflow = TextOverflow.Ellipsis,
        )
        Text("›", Modifier.graphicsLayer { alpha = lift; translationX = (1f - lift) * -8.dp.toPx() }, style = H.label.copy(color = H.onLight, fontSize = 22.sp_()))
    }
}
