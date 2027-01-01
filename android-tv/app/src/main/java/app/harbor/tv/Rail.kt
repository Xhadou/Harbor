package app.harbor.tv

import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.focusGroup
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import kotlinx.coroutines.launch
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.Modifier
import androidx.compose.ui.input.key.type
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.layout.onPlaced
import androidx.compose.ui.layout.positionInParent
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.layout.layout
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.dp
import androidx.compose.foundation.Image
import androidx.compose.foundation.text.BasicText
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.contentDescription
import androidx.tv.material3.ExperimentalTvMaterial3Api
import androidx.tv.material3.Text
import coil.compose.AsyncImage

/**
 * The rail's width while it holds no focus. Closed it draws nothing, as the Apple TV app's
 * sidebar hides; this strip at the screen's left edge is only where Left from a page finds it.
 */
internal val RailWidth = 28.dp
private val RailOpenWidth = 296.dp

/**
 * The one highlight the rail draws: it slides from item to item as the focus moves, as tvOS's
 * focus moves along its sidebar, instead of one item going dark while the next lights.
 */
private class RailPill {
    val tops = androidx.compose.runtime.mutableStateMapOf<String, Pair<Float, Float>>()
    var focused by mutableStateOf<String?>(null)
}

private fun iconFor(p: Place): ImageVector = when (p) {
    Place.Search -> NavigationIcons.search
    Place.Home -> NavigationIcons.home
    Place.Movies -> NavigationIcons.movies
    Place.Shows -> NavigationIcons.shows
    Place.Discover -> NavigationIcons.discover
    Place.Anime -> NavigationIcons.anime
    Place.Library -> NavigationIcons.library
    Place.Settings -> NavigationIcons.general
}

/**
 * The sidebar, after tvOS 18's: out of sight until Left from a page's first card or Back asks
 * for it, then a panel slides in over the page, which dims behind it. The profile at its top,
 * Search, the places, Settings at its foot. Only positions and fades change while it moves, so
 * nothing lays out again. Entering it always lands on the open place.
 */
@OptIn(ExperimentalComposeUiApi::class)
@Composable
fun Rail(
    model: AppModel, entry: FocusRequester, onOpen: (Boolean) -> Unit, onLeave: () -> Unit,
    /** Whether the focus may come in: only when somebody asked for the sidebar. */
    mayEnter: () -> Boolean,
    onPick: (Place) -> Unit,
) {
    var open by remember { mutableStateOf(false) }
    val fx = LocalFx.current
    val progress = animateFloatAsState(if (open) 1f else 0f, tween(fx.liftMs + 140, easing = androidx.compose.animation.core.FastOutSlowInEasing), label = "rail")
    // Read while drawing: read here, it rebuilt the whole menu on every frame of the slide.
    val showing by remember { androidx.compose.runtime.derivedStateOf { progress.value > 0f } }
    val pill = remember { RailPill() }
    val target = pill.focused?.let { pill.tops[it] }
    val y = remember { androidx.compose.animation.core.Animatable(0f) }
    val hgt = remember { androidx.compose.animation.core.Animatable(0f) }
    val pillA by animateFloatAsState(if (target != null) 1f else 0f, tween(fx.liftMs), label = "pillA")
    androidx.compose.runtime.LaunchedEffect(target) {
        val t = target ?: return@LaunchedEffect
        // Appearing, it starts where the focus is; after that it slides.
        if (pillA == 0f) { y.snapTo(t.first); hgt.snapTo(t.second); return@LaunchedEffect }
        kotlinx.coroutines.coroutineScope {
            launch { y.animateTo(t.first, tween(fx.liftMs + 60, easing = androidx.compose.animation.core.FastOutSlowInEasing)) }
            launch { hgt.animateTo(t.second, tween(fx.liftMs + 60)) }
        }
    }
    Box(Modifier.fillMaxSize()) {
        Hint(model) { progress.value }
        // The page dims behind the open panel: one flat translucent rectangle, on every tier.
        if (showing) Box(
            Modifier.fillMaxSize()
                .graphicsLayer { alpha = progress.value; compositingStrategy = CompositingStrategy.ModulateAlpha }
                .background(Color(0x8C000000)),
        )
        if (showing) Box(
            Modifier.fillMaxHeight().width(RailOpenWidth + 140.dp)
                .graphicsLayer { translationX = -(1f - progress.value) * (RailOpenWidth + 140.dp).toPx() },
        ) {
            Box(Modifier.fillMaxHeight().width(RailOpenWidth).background(Color(0xFF111215)))
            // The panel's edge fades into the page instead of ending in a line.
            Box(
                Modifier.fillMaxHeight().width(140.dp).padding(start = 0.dp).graphicsLayer { translationX = RailOpenWidth.toPx() }
                    .background(Brush.horizontalGradient(0f to Color(0xFF111215), 1f to Color.Transparent)),
            )
        }
        Column(
            Modifier.fillMaxHeight().width(RailWidth)
                .graphicsLayer {
                    alpha = progress.value
                    translationX = -(1f - progress.value) * 48.dp.toPx()
                    compositingStrategy = CompositingStrategy.ModulateAlpha
                }
                .onFocusChanged { if (it.hasFocus != open) { open = it.hasFocus; onOpen(it.hasFocus) } }
                .focusProperties { enter = { if (mayEnter()) entry else FocusRequester.Cancel } }
                // Right always goes back to the page.
                .onPreviewKeyEvent {
                    if (it.key != Key.DirectionRight) return@onPreviewKeyEvent false
                    if (it.type == KeyEventType.KeyDown) onLeave()
                    true
                }
                .focusGroup()
                .padding(top = 30.dp, bottom = 26.dp)
                .drawBehind {
                    if (pillA > 0f) drawRoundRect(
                        H.light.copy(alpha = pillA), topLeft = androidx.compose.ui.geometry.Offset(20.dp.toPx(), y.value),
                        size = androidx.compose.ui.geometry.Size((RailOpenWidth - 44.dp).toPx(), hgt.value),
                        cornerRadius = androidx.compose.ui.geometry.CornerRadius(hgt.value / 2),
                    )
                },
            verticalArrangement = Arrangement.spacedBy(4.dp),
        ) {
            val profileFocus = remember { FocusRequester() }
            model.active?.let { p ->
                ProfileItem(p, Modifier.focusRequester(profileFocus).railSpot(pill, "profile")) {
                    if (model.profiles.size > 1) model.menu = profileMenu(model, profileFocus) else model.switchProfile()
                }
                Spacer(Modifier.height(14.dp))
            }
            // A kid profile has its one page and the way to ask for another profile.
            val places = if (model.kid) listOf(Place.Home) else listOf(Place.Search, Place.Home, Place.Movies, Place.Shows, Place.Discover, Place.Anime, Place.Library).filter(model::shown)
            places.forEach { p ->
                RailItem(iconFor(p), model.nameOf(p), selected = model.place == p, (if (model.place == p) Modifier.focusRequester(entry) else Modifier).railSpot(pill, p.name)) { onPick(p) }
            }
            Spacer(Modifier.weight(1f))
            if (!model.kid) RailItem(iconFor(Place.Settings), Place.Settings.label, selected = model.place == Place.Settings,
                (if (model.place == Place.Settings) Modifier.focusRequester(entry) else Modifier).railSpot(pill, Place.Settings.name)) { onPick(Place.Settings) }
        }
    }
}

/** Tells the pill where this item is and when it has the focus. */
private fun Modifier.railSpot(pill: RailPill, key: String): Modifier = this
    .onPlaced { pill.tops[key] = it.positionInParent().y to it.size.height.toFloat() }
    .onFocusChanged { if (it.isFocused) pill.focused = key else if (pill.focused == key) pill.focused = null }

/**
 * Lays its content out at the open rail's width but reports the closed rail's, so the focus
 * system sees each item as a strip at the screen's edge (Left from a card finds it) while the
 * whole item can still be drawn.
 */
private fun Modifier.openWidth(): Modifier = layout { measurable, constraints ->
    val p = measurable.measure(Constraints.fixed((RailOpenWidth - 24.dp).roundToPx(), constraints.maxHeight))
    layout(constraints.maxWidth, p.height) { p.place(0, 0) }
}

@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun RailItem(icon: ImageVector, label: String, selected: Boolean, modifier: Modifier, onClick: () -> Unit) {
    var focused by remember { mutableStateOf(false) }
    val fx = LocalFx.current
    val fill = animateColorAsState(
        when {
            focused -> Color.Transparent
            selected -> Color(0x1FFFFFFF)
            else -> Color.Transparent
        },
        tween(fx.liftMs), label = "railFill",
    )
    val ink = animateColorAsState(
        when {
            focused -> H.onLight
            selected -> H.text
            else -> H.dim
        },
        tween(fx.liftMs), label = "railInk",
    )
    // The icon grows a little with the focus, as tvOS's tab icons do.
    val iconScale by animateFloatAsState(if (focused) 1.12f else 1f, tween(fx.liftMs), label = "railIcon")
    Row(
        modifier.height(46.dp).width(RailWidth)
            .onFocusChanged { focused = it.isFocused }
            .clickable(interactionSource = null, indication = null, onClick = onClick)
            .openWidth()
            .padding(start = 20.dp)
            .roundFill(fill, 23.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(Modifier.width(52.dp).fillMaxHeight(), contentAlignment = Alignment.Center) {
            val painter = androidx.compose.ui.graphics.vector.rememberVectorPainter(icon)
            Box(Modifier.size(22.dp).graphicsLayer { scaleX = iconScale; scaleY = iconScale }.drawBehind { with(painter) { draw(size, colorFilter = ColorFilter.tint(ink.value)) } }.semantics { contentDescription = label })
        }
        BasicText(label, style = H.label.copy(fontSize = 17.sp_()), maxLines = 1, color = { ink.value })
    }
}

@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun ProfileItem(p: TvProfile, modifier: Modifier, onClick: () -> Unit) {
    var focused by remember { mutableStateOf(false) }
    val fx = LocalFx.current
    val ink = animateColorAsState(if (focused) H.onLight else H.text, tween(fx.liftMs), label = "profInk")
    val context = LocalContext.current
    val px = with(LocalDensity.current) { 40.dp.toPx().toInt() }
    val request = remember(p.avatarUri, px) {
        coil.request.ImageRequest.Builder(context).data(p.avatarUri).size(px, px)
            .transformations(coil.transform.CircleCropTransformation()).allowHardware(true).build()
    }
    Row(
        modifier.height(58.dp).width(RailWidth)
            .onFocusChanged { focused = it.isFocused }
            .clickable(interactionSource = null, indication = null, onClick = onClick)
            .openWidth()
            .padding(start = 20.dp)
            .clip(RoundedCornerShape(29.dp)),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(Modifier.width(56.dp), contentAlignment = Alignment.Center) {
            if (p.avatarUri != null) AsyncImage(request, p.name, Modifier.size(40.dp), contentScale = ContentScale.Crop)
            else Box(Modifier.size(40.dp).background(parseColor(p.color), CircleShape), contentAlignment = Alignment.Center) {
                Text(p.name.take(1).uppercase(), style = H.label)
            }
        }
        Column {
            BasicText(p.name, style = H.label.copy(fontSize = 17.sp_()), maxLines = 1, color = { ink.value })
            BasicText("Switch profile", style = H.caption, maxLines = 1, color = { ink.value.copy(alpha = 0.7f) })
        }
    }
}

/** Where the closed sidebar's pill ends, so a page's own top line (its filters) can start after it. */
internal object RailHint { var end by mutableStateOf(0.dp) }

/**
 * The closed sidebar's mark at the top left, as the Apple TV app leaves one: whose profile is
 * on and which place is open. It says the sidebar is there (Left or Back brings it out) and
 * names the page under it; as the sidebar opens it gives way to it.
 */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun Hint(model: AppModel, open: () -> Float) {
    val p = model.active
    val context = LocalContext.current
    val density = LocalDensity.current
    val px = with(density) { 26.dp.toPx().toInt() }
    val request = remember(p?.avatarUri, px) {
        coil.request.ImageRequest.Builder(context).data(p?.avatarUri).size(px, px)
            .transformations(coil.transform.CircleCropTransformation()).allowHardware(true).build()
    }
    Row(
        Modifier.padding(start = PageEdge - 6.dp, top = 16.dp).height(36.dp)
            .onPlaced { RailHint.end = with(density) { (it.positionInParent().x + it.size.width).toDp() } }
            .graphicsLayer {
                alpha = 1f - open(); translationX = -open() * 30.dp.toPx()
                compositingStrategy = CompositingStrategy.ModulateAlpha
            }
            .background(Color.White.copy(alpha = 0.13f), RoundedCornerShape(50))
            .padding(start = 5.dp, end = 15.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (p?.avatarUri != null) AsyncImage(request, null, Modifier.size(26.dp), contentScale = ContentScale.Crop)
        else Box(Modifier.size(26.dp).background(p?.let { parseColor(it.color) } ?: H.surfaceHi, CircleShape), contentAlignment = Alignment.Center) {
            Text(p?.name?.take(1)?.uppercase() ?: "H", style = H.label.copy(fontSize = 12.sp_()))
        }
        Spacer(Modifier.width(9.dp))
        SoftSwap(model.nameOf(model.place)) { Text(it, style = H.label.copy(fontSize = 14.sp_(), color = H.text.copy(alpha = 0.92f)), maxLines = 1) }
    }
}
