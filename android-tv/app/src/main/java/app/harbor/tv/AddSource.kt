package app.harbor.tv

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.tween
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.shrinkVertically
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.tv.material3.ExperimentalTvMaterial3Api
import androidx.tv.material3.Text
import coil.compose.AsyncImage
import kotlinx.coroutines.delay

private const val LINK = "link"
private const val BROWSE = "browse"

/**
 * In the sheet of sources when there is nobody to ask for one: the directory's best-starred addons that find
 * sources, an address of one's own, and the way to all of them. The last two are there from the start; the
 * addons come in over them once they are known, and stay away without a word when they can't be had.
 */
@OptIn(ExperimentalTvMaterial3Api::class, ExperimentalFoundationApi::class)
@Composable
internal fun SourceOffer(model: AppModel) {
    val fx = LocalFx.current
    val addons = model.addonCollection
    var offers by remember { mutableStateOf(emptyList<DirectoryAddon>()) }
    val rows = remember { HashMap<String, FocusRequester>() }
    val foot = remember { BringIntoViewRequester() }
    var focused by remember { mutableStateOf<String?>(null) }
    val opened = remember { android.os.SystemClock.uptimeMillis() }
    LaunchedEffect(Unit) {
        // Refused until the row is placed.
        repeat(20) {
            if (focused != null) return@LaunchedEffect
            runCatching { rows[LINK]?.requestFocus() }
            delay(50)
        }
    }
    LaunchedEffect(Unit) { offers = model.addonDirectory.sources(model.addonDesk.all.mapNotNull(AddonManager::idOf).toSet()) }
    LaunchedEffect(offers) {
        val first = offers.firstOrNull() ?: return@LaunchedEffect
        // To the first of them, unless someone has begun to look around: then what they are on stays in view.
        if (model.lastPressAt <= opened) repeat(20) {
            if (model.lastPressAt > opened || focused == first.url) return@LaunchedEffect
            runCatching { rows[first.url]?.requestFocus() }
            delay(50)
        }
        else {
            delay(fx.fadeInMs + 200L)
            if (focused == LINK || focused == BROWSE) foot.bringIntoView()
        }
    }

    // Room round the rows for the focused one's lift and shadow, inside the sheet's own edges.
    Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(start = 6.dp, end = 6.dp, bottom = 24.dp)) {
        @Composable
        fun offer(key: String, name: String, value: String, addon: DirectoryAddon? = null, onClick: () -> Unit) = OfferRow(
            name, value, addon,
            Modifier.focusRequester(rows.getOrPut(key) { FocusRequester() })
                .onFocusChanged { if (it.isFocused) focused = key else if (focused == key) focused = null },
            onClick,
        )
        Text("Harbor has no streaming source to ask yet. Add one to play this.", style = H.body.copy(color = H.dim), modifier = Modifier.arrive(Unit, 0))
        Spacer(Modifier.height(14.dp))
        AnimatedVisibility(
            offers.isNotEmpty(),
            enter = expandVertically(tween(fx.fadeInMs + 160, easing = Settle), clip = false) + fadeIn(tween(fx.fadeInMs + 160)),
            exit = shrinkVertically(tween(fx.fadeOutMs), clip = false) + fadeOut(tween(fx.fadeOutMs)),
        ) {
            Column(Modifier.padding(bottom = 22.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                offers.forEach { a ->
                    val options = AddonManager.configurable(a.descriptor)
                    val value = when {
                        addons.working == a.url -> "Adding…"
                        options -> "Set up  ›"
                        addons.failedAt == a.url -> "Try again"
                        else -> "Add"
                    }
                    offer(a.url, a.name, value, a) {
                        model.pastSettingsLock { if (options) model.push(Screen.AddSource(a.url, a.name)) else addons.install(a.url) }
                    }
                }
            }
        }
        Column(Modifier.bringIntoViewRequester(foot).arrive(Unit, 1), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            // One from its own page is added while this sheet is back on screen.
            val adding = addons.working != null && offers.none { it.url == addons.working }
            offer(LINK, if (offers.isEmpty()) "Paste an addon's link" else "Or paste an addon's link", if (adding) "Adding…" else "›") { if (!adding) model.pastSettingsLock { model.push(Screen.AddSource(null, "")) } }
            offer(BROWSE, "Browse addons", "›") { model.browseAddons() }
        }
        SoftSwap(addons.notice) { said -> if (said != null) Text(said, style = H.body.copy(color = H.dim), modifier = Modifier.padding(top = 14.dp)) }
    }
}

/** One to choose, drawn as a source is: its logo in a block on the left, what pressing does on the right. */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun OfferRow(name: String, value: String, addon: DirectoryAddon?, modifier: Modifier, onClick: () -> Unit) {
    val fx = LocalFx.current
    var focused by remember { mutableStateOf(false) }
    val fill = animateColorAsState(if (focused) H.light else Color.White.copy(alpha = 0.06f), tween(fx.liftMs), label = "offerFill")
    val ink = if (focused) H.onLight else H.text
    Row(
        modifier.fillMaxWidth()
            .controlLift(focused, by = 0.25f)
            .roundFill(fill, 14.dp)
            .onFocusChanged { focused = it.isFocused }
            .clickable(interactionSource = null, indication = null, onClick = onClick)
            .padding(horizontal = 14.dp, vertical = 9.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (addon != null) {
            Box(
                Modifier.size(36.dp).clip(RoundedCornerShape(9.dp)).background(if (focused) H.onLight.copy(alpha = 0.08f) else Color(0x14FFFFFF)),
                contentAlignment = Alignment.Center,
            ) {
                // Its letter, until the logo covers it or where there is none.
                var drawn by remember(addon.url) { mutableStateOf(false) }
                if (!drawn) Text(name.trim().take(1).uppercase(), style = H.label.copy(color = ink, fontWeight = FontWeight.Bold))
                AddonManager.logo(addon.descriptor)?.let { AsyncImage(it, null, Modifier.fillMaxSize(), onSuccess = { drawn = true }, contentScale = ContentScale.Fit) }
            }
            Spacer(Modifier.width(14.dp))
        }
        Text(name, style = H.label.copy(color = ink, fontSize = 16.sp_()), maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f).padding(vertical = if (addon == null) 6.dp else 0.dp))
        Spacer(Modifier.width(14.dp))
        Text(value, style = H.label.copy(color = if (focused) H.onLight else H.dim, fontSize = 15.sp_()), maxLines = 1)
    }
}

/** The options of an addon, or any addon's link, handed over from a phone; Back leads to the sheet it was opened from. */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
internal fun AddSourceScreen(model: AppModel, s: Screen.AddSource) {
    val rows = remember { SettingsRows("add-source", LinkedHashMap(), HashMap(), HashMap()) }
    val ask = remember(s) {
        s.url?.let { firstOptionsAsk(s.name, "Open its options page on your phone, choose them, then send the address it gives you.", it) } ?: addressAsk()
    }
    LaunchedEffect(Unit) {
        // Refused until the field is placed.
        repeat(20) {
            if (rows.returns[Place.Settings] != null) return@LaunchedEffect
            rows.focus("field:url")
            delay(50)
        }
    }
    CompositionLocalProvider(LocalSettingsRows provides rows) {
        Box(Modifier.fillMaxSize(), contentAlignment = Alignment.TopCenter) {
            Column(Modifier.widthIn(max = 640.dp).verticalScroll(rememberScrollState()).padding(top = 44.dp, bottom = 44.dp)) {
                Text(ask.title, style = H.headline, modifier = Modifier.padding(start = 20.dp, bottom = 10.dp).arrive(Unit, 0))
                Box(Modifier.arrive(Unit, 1)) {
                    AskPage(model, ask) { answer ->
                        model.addonCollection.install(answer["url"].orEmpty())
                        model.back()
                    }
                }
            }
        }
    }
}
