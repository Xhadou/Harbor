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
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Bookmarks
import androidx.compose.material.icons.outlined.AutoAwesome
import androidx.compose.material.icons.outlined.Explore
import androidx.compose.material.icons.outlined.Home
import androidx.compose.material.icons.outlined.Movie
import androidx.compose.material.icons.outlined.Search
import androidx.compose.material.icons.outlined.Settings
import androidx.compose.material.icons.outlined.Tv
import androidx.compose.runtime.Composable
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
import androidx.tv.material3.ExperimentalTvMaterial3Api
import androidx.tv.material3.Text
import coil.compose.AsyncImage

/** The rail's width while it holds no focus; pages start right of it. */
internal val RailWidth = 84.dp
private val RailOpenWidth = 260.dp

private fun iconFor(p: Place): ImageVector = when (p) {
    Place.Search -> Icons.Outlined.Search
    Place.Home -> Icons.Outlined.Home
    Place.Movies -> Icons.Outlined.Movie
    Place.Shows -> Icons.Outlined.Tv
    Place.Discover -> Icons.Outlined.Explore
    Place.Anime -> Icons.Outlined.AutoAwesome
    Place.Library -> Icons.Outlined.Bookmarks
    Place.Settings -> Icons.Outlined.Settings
}

/**
 * The left rail: Search, the places, then the profile and Settings at the foot, as in the Mac sidebar. Icons only until it holds focus,
 * then a panel slides out over the page and the labels are uncovered with it. Only the panel's
 * position and a clip change while it moves, so nothing lays out again during the slide.
 * Entering it always lands on the open place.
 */
@OptIn(ExperimentalComposeUiApi::class)
@Composable
fun Rail(model: AppModel, entry: FocusRequester, onOpen: (Boolean) -> Unit, onLeave: () -> Unit, onPick: (Place) -> Unit) {
    var open by remember { mutableStateOf(false) }
    val fx = LocalFx.current
    val progress by animateFloatAsState(if (open) 1f else 0f, tween(fx.liftMs + 80), label = "rail")
    val reveal: () -> Float = { progress }
    Box(Modifier.fillMaxHeight().width(RailOpenWidth + 120.dp)) {
        Box(
            Modifier.fillMaxHeight().width(RailOpenWidth)
                .graphicsLayer { translationX = -(1f - progress) * size.width }
                .background(if (progress > 0f) H.bg else Color.Transparent),
        )
        // A short fade off the open panel's edge instead of a straight line; never over the whole page.
        if (fx.railEdge && progress > 0f) Box(
            Modifier.fillMaxHeight().width(120.dp).padding(start = 0.dp).align(Alignment.TopStart)
                .graphicsLayer {
                    translationX = RailOpenWidth.toPx() - (1f - progress) * RailOpenWidth.toPx()
                    alpha = progress
                    compositingStrategy = CompositingStrategy.ModulateAlpha
                }
                .background(Brush.horizontalGradient(0f to H.bg, 1f to Color.Transparent)),
        )
        Column(
            Modifier.fillMaxHeight().width(RailWidth)
                .drawWithContent {
                    // Closed, the clip ends where the labels start (item padding + icon box), so none of a label shows.
                    val closed = (14 + 56).dp.toPx()
                    val right = closed + reveal() * (RailOpenWidth.toPx() - closed)
                    clipRect(right = right) { this@drawWithContent.drawContent() }
                }
                .onFocusChanged { if (it.hasFocus != open) { open = it.hasFocus; onOpen(it.hasFocus) } }
                .focusProperties { enter = { entry } }
                // Right always goes back to the page. Left to focus search, it finds nothing: the
                // page's first control (the hero's Play) lies under the open rail, not beside it.
                .onPreviewKeyEvent {
                    if (it.key != Key.DirectionRight) return@onPreviewKeyEvent false
                    if (it.type == KeyEventType.KeyDown) onLeave()
                    true
                }
                .focusGroup()
                // Tight enough for every place, the profile and Settings on a 540 dp tall screen.
                .padding(vertical = 22.dp),
            verticalArrangement = Arrangement.spacedBy(3.dp),
        ) {
            // The Mac's sidebar order: Search on its own at the top, the places, then the profile and Settings at the foot.
            listOf(Place.Search, Place.Home, Place.Movies, Place.Shows, Place.Discover, Place.Anime, Place.Library).forEach { p ->
                RailItem(iconFor(p), p.label, reveal, selected = model.place == p, if (model.place == p) Modifier.focusRequester(entry) else Modifier) { onPick(p) }
                if (p == Place.Search) Spacer(Modifier.height(12.dp))
            }
            Spacer(Modifier.weight(1f))
            val profileFocus = remember { FocusRequester() }
            model.active?.let { p ->
                ProfileItem(p, Modifier.focusRequester(profileFocus)) {
                    if (model.profiles.size > 1) model.menu = profileMenu(model, profileFocus) else model.switchProfile()
                }
            }
            RailItem(iconFor(Place.Settings), Place.Settings.label, reveal, selected = model.place == Place.Settings,
                if (model.place == Place.Settings) Modifier.focusRequester(entry) else Modifier) { onPick(Place.Settings) }
        }
    }
}

/**
 * Lays its content out at the open rail's width but reports the closed rail's, so the focus
 * system sees each item as rail-wide (Left from a card finds it) while the label can still be drawn.
 */
private fun Modifier.openWidth(): Modifier = layout { measurable, constraints ->
    val p = measurable.measure(Constraints.fixed(RailOpenWidth.roundToPx(), constraints.maxHeight))
    layout(constraints.maxWidth, p.height) { p.place(0, 0) }
}

@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun RailItem(icon: ImageVector, label: String, reveal: () -> Float, selected: Boolean, modifier: Modifier, onClick: () -> Unit) {
    var focused by remember { mutableStateOf(false) }
    val fx = LocalFx.current
    val fill by animateColorAsState(if (focused) H.light else Color.Transparent, tween(fx.liftMs), label = "railFill")
    val ink = when {
        focused -> H.onLight
        selected -> H.text
        else -> H.dim
    }
    Row(
        modifier.height(48.dp).width(RailWidth)
            .onFocusChanged { focused = it.isFocused }
            .clickable(interactionSource = null, indication = null, onClick = onClick)
            .openWidth()
            .padding(horizontal = 14.dp)
            .clip(RoundedCornerShape(24.dp)).background(fill),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(Modifier.width(56.dp).fillMaxHeight(), contentAlignment = Alignment.Center) {
            Image(icon, label, Modifier.size(26.dp), colorFilter = ColorFilter.tint(ink))
            // The open place, marked while the rail is closed; it fades as the labels come out.
            if (selected) Box(
                Modifier.align(Alignment.BottomCenter).padding(bottom = 4.dp).size(4.dp)
                    .graphicsLayer { alpha = 1f - reveal(); compositingStrategy = CompositingStrategy.ModulateAlpha }
                    .background(H.text, CircleShape),
            )
        }
        Text(label, style = H.label.copy(color = ink, fontSize = 17.sp_()), maxLines = 1)
    }
}

@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun ProfileItem(p: TvProfile, modifier: Modifier, onClick: () -> Unit) {
    var focused by remember { mutableStateOf(false) }
    val fx = LocalFx.current
    val fill by animateColorAsState(if (focused) H.light else Color.Transparent, tween(fx.liftMs), label = "profFill")
    val ink = if (focused) H.onLight else H.text
    val context = LocalContext.current
    val px = with(LocalDensity.current) { 40.dp.toPx().toInt() }
    val request = remember(p.avatarUri, px) {
        coil.request.ImageRequest.Builder(context).data(p.avatarUri).size(px, px)
            .transformations(coil.transform.CircleCropTransformation()).allowHardware(true).build()
    }
    Row(
        modifier.height(56.dp).width(RailWidth)
            .onFocusChanged { focused = it.isFocused }
            .clickable(interactionSource = null, indication = null, onClick = onClick)
            .openWidth()
            .padding(horizontal = 14.dp)
            .clip(RoundedCornerShape(28.dp)).background(fill),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(Modifier.width(56.dp), contentAlignment = Alignment.Center) {
            if (p.avatarUri != null) AsyncImage(request, p.name, Modifier.size(40.dp), contentScale = ContentScale.Crop)
            else Box(Modifier.size(40.dp).background(parseColor(p.color), CircleShape), contentAlignment = Alignment.Center) {
                Text(p.name.take(1).uppercase(), style = H.label)
            }
        }
        Column {
            Text(p.name, style = H.label.copy(color = ink, fontSize = 17.sp_()), maxLines = 1)
            Text("Switch profile", style = H.body.copy(color = ink.copy(alpha = 0.7f), fontSize = 13.sp_()), maxLines = 1)
        }
    }
}
