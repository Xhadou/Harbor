package app.harbor.tv

import androidx.activity.compose.BackHandler
import androidx.compose.animation.core.tween
import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.AccountCircle
import androidx.compose.material.icons.outlined.Extension
import androidx.compose.material.icons.outlined.Link
import androidx.compose.material.icons.outlined.PlayCircle
import androidx.compose.material.icons.outlined.Translate
import androidx.compose.material.icons.outlined.Tv
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onKeyEvent
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.tv.material3.ExperimentalTvMaterial3Api
import androidx.tv.material3.Text
import kotlinx.coroutines.launch

/*
 * Settings in layers, as Google TV's own: the topics stay in a column on the left, and the right
 * shows the focused topic's page faintly until Right or OK moves into it. A row with › opens a
 * page that takes the right side's place, with its path above it. Back goes up one layer, then to
 * the topics, then to the rail.
 */

private fun topicIcon(t: SettingsTopic): ImageVector = when (t) {
    SettingsTopic.Account -> Icons.Outlined.AccountCircle
    SettingsTopic.Playback -> Icons.Outlined.PlayCircle
    SettingsTopic.Languages -> Icons.Outlined.Translate
    SettingsTopic.Addons -> Icons.Outlined.Extension
    SettingsTopic.Connections -> Icons.Outlined.Link
    SettingsTopic.ThisTv -> Icons.Outlined.Tv
}

@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
internal fun SettingsPage(model: AppModel, first: FocusRequester) {
    StageOf(null)
    val nav = model.settingsNav
    val offstage = LocalOffstage.current
    val topicSpots = remember { HashMap<SettingsTopic, FocusRequester>() }
    // Every row's focus, by page and row key, in the order they were composed: the page's first row
    // takes the focus on the way in, and the row a page was opened from takes it on the way back.
    val pages = remember { HashMap<String, LinkedHashMap<String, FocusRequester>>() }
    val spots = LocalSpotRequesters.current
    // How far each page is scrolled: one opened anew starts at its top, those above it are found as they were left.
    val scrolls = remember { HashMap<String, ScrollState>() }
    LaunchedEffect(nav.pageId()) { val at = nav.pageId(); scrolls.keys.retainAll { at == it || at.startsWith("$it/") } }

    // When the layer or the side changes, the focus is placed once the page it belongs to is on
    // screen: until then the request has nothing to land on. Not on the way in to Settings, which
    // the page around it places (the topic, or the row left), and which mustn't take the rail's.
    var placed by remember { mutableStateOf(nav.pageId() to nav.inPage) }
    // Until then the system may put it on a topic, as the row that had it goes: nobody chose that one.
    var placing by remember { mutableStateOf(false) }
    LaunchedEffect(nav.pageId(), nav.inPage) {
        val now = nav.pageId() to nav.inPage
        if (now == placed) return@LaunchedEffect
        placed = now
        placing = true
        repeat(30) {
            val targets = if (!nav.inPage) listOfNotNull(topicSpots[nav.topic])
            else pages[nav.pageId()]?.let { rows -> listOfNotNull(nav.returnKey()?.let { rows[it] }) + rows.values }.orEmpty()
            // A row that has gone (shown only sometimes) leaves its requester behind: it refuses, and the next is tried.
            if (targets.any { runCatching { it.requestFocus() }.isSuccess }) { placing = false; return@LaunchedEffect }
            kotlinx.coroutines.delay(60)
        }
        placing = false
    }

    BackHandler(enabled = nav.inPage && !offstage) { nav.up() }

    // Only the topics this profile may see; a profile switch can hide the one that was open.
    val topics = SettingsTopic.entries.filter { model.accountEdits.topicShown(it) }
    LaunchedEffect(topics) { if (nav.topic !in topics) topics.firstOrNull()?.let { nav.choose(it) } }

    Row(Modifier.fillMaxSize()) {
        // The topics.
        Column(
            // The rail's pill already names the place; the first topic sits level with the page's first row.
            Modifier.weight(0.34f).fillMaxHeight().padding(start = PageEdge, top = 88.dp, end = 12.dp, bottom = 28.dp),
            verticalArrangement = Arrangement.spacedBy(4.dp),
        ) {
            topics.forEach { t ->
                val r = topicSpots.getOrPut(t) { FocusRequester() }
                TopicRow(
                    t, chosen = nav.inPage && nav.topic == t,
                    modifier = (if (t == nav.topic) Modifier.focusRequester(first) else Modifier)
                        .focusRequester(r).also { spots["topic:${t.name}"] = r },
                    onFocus = { if (!placing) { nav.choose(t); model.returnTo[Place.Settings] = "topic:${t.name}" } },
                ) { nav.choose(t); nav.enter() }
            }
        }
        // The page: the focused topic's, faint while the focus is in the topics, or one opened under it.
        val faint by androidx.compose.animation.core.animateFloatAsState(if (nav.inPage) 1f else 0.38f, tween(LocalFx.current.liftMs + 80), label = "settingsPage")
        val depth = if (nav.inPage) 1 + nav.path.size else 0
        LayerSwap(
            target = PageView(nav.topic, nav.path.toList()), depth = depth,
            modifier = Modifier.weight(0.66f).fillMaxHeight()
                .graphicsLayer { alpha = faint; compositingStrategy = CompositingStrategy.ModulateAlpha }
                // Left goes up a layer, as Back does, unless a row used it (a tile with one on its left does).
                .onKeyEvent {
                    if (it.key != Key.DirectionLeft || it.type != KeyEventType.KeyDown || !nav.inPage) return@onKeyEvent false
                    nav.up(); true
                },
        ) { view ->
            val pageId = view.id
            val rows = pages.getOrPut(pageId) { LinkedHashMap() }
            val at = view.path.lastOrNull()
            CompositionLocalProvider(
                LocalSettingsInert provides !nav.inPage,
                LocalSettingsLeaving provides (view.id != PageView(nav.topic, nav.path).id),
                LocalSettingsRows provides SettingsRows(pageId, rows, spots, model.returnTo),
            ) {
                SettingsScroll(remember(pageId) { scrolls.getOrPut(pageId) { ScrollState(0) } }) {
                    if (view.path.isNotEmpty()) Crumb(view)
                    else Text(view.topic.note, style = H.body.copy(color = H.faint), modifier = Modifier.padding(start = 20.dp, bottom = 10.dp))
                    when (view.topic) {
                        SettingsTopic.Account -> AccountPage(model, at, nav)
                        SettingsTopic.Playback -> PlaybackPage(model, at, nav)
                        SettingsTopic.Languages -> LanguagesPage(model, at, nav)
                        SettingsTopic.Addons -> AddonsPage(model, at, nav)
                        SettingsTopic.Connections -> ConnectionsPage(model, at, nav)
                        SettingsTopic.ThisTv -> ThisTvPage(model, at, nav)
                    }
                }
            }
        }
    }
}

/** One topic in the column: its icon and name; focus fills it white, the open one is marked. */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun TopicRow(t: SettingsTopic, chosen: Boolean, modifier: Modifier, onFocus: () -> Unit, onClick: () -> Unit) {
    val fx = LocalFx.current
    var focused by remember { mutableStateOf(false) }
    val lift by androidx.compose.animation.core.animateFloatAsState(if (focused) 1.03f else 1f, tween(fx.liftMs), label = "topicLift")
    val fill = androidx.compose.animation.animateColorAsState(
        when { focused -> H.light; chosen -> H.surfaceHi; else -> androidx.compose.ui.graphics.Color.Transparent },
        tween(fx.liftMs), label = "topicFill",
    )
    Row(
        modifier.fillMaxWidth()
            .onFocusChanged { focused = it.isFocused; if (it.isFocused) onFocus() }
            .onPreviewKeyEvent {
                // Right moves into the page, as OK does.
                if (it.key == Key.DirectionRight && it.type == KeyEventType.KeyDown) { onClick(); true } else false
            }
            .graphicsLayer { scaleX = lift; scaleY = lift }
            .roundFill(fill, 14.dp)
            .clickable(interactionSource = null, indication = null, onClick = onClick)
            .padding(horizontal = 16.dp, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        val ink = if (focused) H.onLight else H.text
        androidx.compose.foundation.Image(topicIcon(t), null, Modifier.size(22.dp), colorFilter = ColorFilter.tint(ink))
        Spacer(Modifier.width(14.dp))
        Text(t.label, style = H.label.copy(color = ink, fontSize = 17.sp_()), maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

/**
 * The page on the right as it is drawn: its topic and the pages opened under it. The page that is
 * leaving keeps its own, so it doesn't redraw as the page arriving while it fades.
 */
private data class PageView(val topic: SettingsTopic, val path: List<SettingsStep>) {
    val id: String get() = (listOf(topic.name) + path.map { it.key }).joinToString("/")
}

/** Where a page is: the topic, then each page above it, the last brightest. */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun Crumb(view: PageView) {
    val parts = listOf(view.topic.label) + view.path.map { it.title }
    Text(
        androidx.compose.ui.text.buildAnnotatedString {
            parts.forEachIndexed { i, p ->
                if (i > 0) append("  ›  ")
                val last = i == parts.lastIndex
                pushStyle(androidx.compose.ui.text.SpanStyle(color = if (last) H.text else H.faint))
                append(p)
                pop()
            }
        },
        style = H.label.copy(fontSize = 15.sp_()), maxLines = 1, overflow = TextOverflow.Ellipsis,
        modifier = Modifier.padding(start = 20.dp, bottom = 10.dp),
    )
}

/**
 * The page's rows, scrolling. The page behind is one flat colour, so a row running off the top or
 * the foot is faded into it by two narrow strips of that colour drawn over the list: no layer, and
 * nothing is ever cut by the edge.
 */
@Composable
private fun SettingsScroll(scroll: ScrollState, content: @Composable () -> Unit) {
    Column(
        Modifier.fillMaxSize()
            .drawWithContent {
                drawContent()
                val band = 40.dp.toPx()
                drawRect(Brush.verticalGradient(listOf(H.bg, H.bg.copy(alpha = 0f)), endY = band), size = androidx.compose.ui.geometry.Size(size.width, band))
                drawRect(
                    Brush.verticalGradient(listOf(H.bg.copy(alpha = 0f), H.bg), startY = size.height - band, endY = size.height),
                    topLeft = androidx.compose.ui.geometry.Offset(0f, size.height - band), size = androidx.compose.ui.geometry.Size(size.width, band),
                )
            }
            .verticalScroll(scroll)
            .padding(top = 58.dp, end = Gutter, bottom = 56.dp),
        verticalArrangement = Arrangement.spacedBy(4.dp),
    ) { content() }
}

/**
 * Swaps the page: the old fades out, then the new fades in. Going deeper it leaves to the left and
 * the new one comes from the right; coming back, the other way; across topics it only rises, as
 * the faint preview follows the focus down the column. While a layer changes, keys wait, so a
 * second press can't act on the page that is leaving; a preview never holds them.
 */
@Composable
private fun LayerSwap(target: PageView, depth: Int, modifier: Modifier, content: @Composable (PageView) -> Unit) {
    val fx = LocalFx.current
    var shown by remember { mutableStateOf(target) }
    var shownDepth by remember { mutableStateOf(depth) }
    val alpha = remember { androidx.compose.animation.core.Animatable(1f) }
    val shift = remember { androidx.compose.animation.core.Animatable(0f) }
    var sideways by remember { mutableStateOf(false) }
    LaunchedEffect(target.id, depth) {
        if (target.id == shown.id) {
            shown = target
            shownDepth = depth
            alpha.animateTo(1f, tween(fx.fadeInMs)); shift.animateTo(0f, tween(fx.fadeInMs)); return@LaunchedEffect
        }
        val dir = when { depth > shownDepth && shownDepth > 0 -> 1f; depth < shownDepth && depth > 0 -> -1f; else -> 0f }
        sideways = dir != 0f
        kotlinx.coroutines.coroutineScope {
            launch { alpha.animateTo(0f, tween(fx.fadeOutMs, easing = androidx.compose.animation.core.FastOutLinearInEasing)) }
            launch { shift.animateTo(if (sideways) -dir else -1f, tween(fx.fadeOutMs)) }
        }
        shown = target; shownDepth = depth
        shift.snapTo(if (sideways) dir else 1f)
        kotlinx.coroutines.coroutineScope {
            launch { alpha.animateTo(1f, tween(fx.fadeInMs + 60, easing = androidx.compose.animation.core.LinearOutSlowInEasing)) }
            launch { shift.animateTo(0f, tween(fx.fadeInMs + 120, easing = androidx.compose.animation.core.LinearOutSlowInEasing)) }
        }
        sideways = false
    }
    Box(
        modifier
            .graphicsLayer {
                this.alpha = alpha.value
                if (sideways) translationX = shift.value * 28.dp.toPx() else translationY = shift.value * 8.dp.toPx()
                compositingStrategy = CompositingStrategy.ModulateAlpha
            }
            .onPreviewKeyEvent { shown.id != target.id && depth > 0 },
        // The same page, retitled, is still the same page: drawn as it is now.
    ) { content(if (shown.id == target.id) target else shown) }
}
