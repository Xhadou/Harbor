package app.harbor.tv

import androidx.compose.animation.core.tween
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.TextUnitType
import androidx.compose.ui.unit.dp
import androidx.tv.material3.ExperimentalTvMaterial3Api
import androidx.tv.material3.Text

/*
 * The rows a Settings page is made of, as tvOS lists them: the whole row is the control, its name
 * and a line about it on the left, its value (or what pressing does) on the right. Focus fills the
 * row white and lifts it. A row without an action is only read, and focus passes it by.
 */

/** True on the page shown beside the topics: its rows are only seen, never focused. */
internal val LocalSettingsInert = staticCompositionLocalOf { false }

/** True on a page that is fading out after Back or a change of layer: it must not act on what it finds. */
internal val LocalSettingsLeaving = staticCompositionLocalOf { false }

/** The page's row focus: by row key, in the order composed, and in the page's spots for coming back from another screen. */
internal class SettingsRows(
    val pageId: String,
    val byKey: LinkedHashMap<String, FocusRequester>,
    val spots: HashMap<String, FocusRequester>,
    val returns: MutableMap<Place, String>,
) {
    /** Moves the focus to the row called [key], if the page has one; a row about to go away hands its focus on this way. */
    fun focus(key: String) { byKey[key]?.let { runCatching { it.requestFocus() } } }
}

internal val LocalSettingsRows = staticCompositionLocalOf<SettingsRows?> { null }

/**
 * Makes this the row called [key] on its page: the focus comes back to it after a page it opened
 * closes, and after a screen it opened (a sign-in, a PIN) is left. Nothing on the preview.
 */
@Composable
fun Modifier.settingsSpot(key: String): Modifier {
    if (LocalSettingsInert.current) return this
    val rows = LocalSettingsRows.current ?: return this
    val r = rows.byKey.getOrPut(key) { FocusRequester() }
    val spot = "${rows.pageId}|$key"
    rows.spots[spot] = r
    return this.focusRequester(r).onFocusChanged { if (it.hasFocus) rows.returns[Place.Settings] = spot }
}

@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
fun SettingRow(title: String, detail: String = "", value: String? = null, key: String = title, mark: ImageVector? = null, onClick: (() -> Unit)?) {
    val inert = LocalSettingsInert.current
    val fx = LocalFx.current
    var focused by remember { mutableStateOf(false) }
    val lift by androidx.compose.animation.core.animateFloatAsState(if (focused) 1.02f else 1f, tween(fx.liftMs), label = "settingLift")
    val fill = androidx.compose.animation.animateColorAsState(if (focused) H.light else Color.Transparent, tween(fx.liftMs), label = "settingFill")
    val focusable = onClick != null && !inert
    Row(
        Modifier.fillMaxWidth()
            .then(
                if (focusable) Modifier.settingsSpot(key)
                    .onFocusChanged { focused = it.isFocused }
                    .graphicsLayer { scaleX = lift; scaleY = lift }
                    .roundFill(fill, 14.dp)
                    .clickable(interactionSource = null, indication = null) { onClick() }
                else Modifier,
            )
            .drawBehind {
                if (!focused) drawRect(
                    Color.White.copy(alpha = 0.08f),
                    topLeft = androidx.compose.ui.geometry.Offset(20.dp.toPx(), size.height - 1f),
                    size = androidx.compose.ui.geometry.Size((size.width - 40.dp.toPx()).coerceAtLeast(0f), 1f),
                )
            }
            .padding(horizontal = 20.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        val ink = if (focused) H.onLight else H.text
        if (mark != null) {
            androidx.compose.foundation.Image(mark, null, Modifier.size(22.dp), colorFilter = ColorFilter.tint(ink))
            Spacer(Modifier.width(14.dp))
        }
        Column(Modifier.weight(1f)) {
            if (title.isNotEmpty()) Text(title, style = H.label.copy(color = ink, fontSize = 17.sp_()))
            if (detail.isNotEmpty()) Text(detail, style = H.body.copy(color = if (focused) H.onLight.copy(alpha = 0.66f) else H.dim))
        }
        if (value != null) {
            Spacer(Modifier.width(24.dp))
            Text(value, style = H.label.copy(color = ink, fontSize = 16.sp_()), maxLines = 1)
        }
        if (mark != null) {
            Spacer(Modifier.width(10.dp))
            androidx.compose.foundation.Image(NavigationIcons.forward, null, Modifier.size(18.dp), colorFilter = ColorFilter.tint(ink))
        }
    }
}

/** On or off; OK turns it over. */
@Composable
fun ToggleRow(title: String, detail: String, on: Boolean, key: String = title, onChange: (Boolean) -> Unit) =
    SettingRow(title, detail, if (on) "On" else "Off", key) { onChange(!on) }

/** One of a few; OK moves to the next, round to the first after the last. */
@Composable
fun <T> ChoiceRow(title: String, detail: String, options: List<T>, current: T, label: (T) -> String, key: String = title, onPick: (T) -> Unit) =
    SettingRow(title, detail, label(current), key) {
        val i = options.indexOf(current)
        onPick(options[(i + 1).mod(options.size)])
    }

private fun SettingsStep.mark(): ImageVector = when (key.substringBefore(':')) {
    "profile" -> NavigationIcons.account
    "profiles" -> NavigationIcons.profiles
    "add-profile" -> NavigationIcons.addProfile
    "permissions", "age", "ratings" -> NavigationIcons.shield
    "limit" -> NavigationIcons.timer
    "name" -> NavigationIcons.edit
    "look" -> if (':' in key) NavigationIcons.photo else NavigationIcons.textStyle
    "harbor-delete" -> NavigationIcons.trash
    "key", "keys" -> NavigationIcons.metadata
    "skipping" -> NavigationIcons.skip
    "watched" -> NavigationIcons.checked
    "watched-titles" -> NavigationIcons.movies
    "watched-anime", "anime" -> NavigationIcons.anime
    "sound" -> NavigationIcons.waves
    "audio" -> NavigationIcons.audio
    "subs" -> NavigationIcons.subtitles
    "lang" -> NavigationIcons.languages
    "installed", "addon" -> NavigationIcons.addons
    "add" -> NavigationIcons.addCircle
    "by-address" -> NavigationIcons.link
    "sources" -> NavigationIcons.sources
    "configure", "setup" -> NavigationIcons.general
    "catalogue" -> NavigationIcons.catalogs
    "signin" -> NavigationIcons.login
    "storage" -> NavigationIcons.storage
    "usage" -> NavigationIcons.usage
    "usage-reset" -> NavigationIcons.reset
    "usage-titles" -> NavigationIcons.titles
    else -> NavigationIcons.guide
}

/** Opens a page under this one; [value] is its summary, shown before the ›. [on] is the row the page starts on, if not its first. */
@Composable
fun PageRow(title: String, detail: String, value: String?, nav: SettingsNav, step: SettingsStep, key: String = title, on: String? = null) =
    SettingRow(title, detail, value, key, step.mark()) { nav.open(step, from = key, on = on) }

/** A heading over a few rows of a page. */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
fun SettingsHeading(text: String) {
    Text(
        text.uppercase(),
        style = H.caption.copy(color = H.faint, fontSize = 12.sp_(), fontWeight = FontWeight.SemiBold, letterSpacing = TextUnit(1.4f, TextUnitType.Sp)),
        modifier = Modifier.padding(start = 20.dp, top = 22.dp, bottom = 2.dp),
    )
}

/** A few words on a page, read rather than pressed. */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
fun SettingsNote(text: String) {
    Text(text, style = H.body.copy(color = H.dim), modifier = Modifier.padding(horizontal = 20.dp, vertical = 8.dp))
}

/**
 * Signing out, disconnecting and removing ask for a second press: one stray press on a remote
 * shouldn't undo what only a phone or computer can redo. The first press arms the row for 4 s.
 */
class Twice internal constructor() {
    internal var armed by mutableStateOf<String?>(null)

    fun label(id: String, label: String): String = if (armed == id) "Press again to ${label.replaceFirstChar { it.lowercase() }}" else label

    fun press(id: String, act: () -> Unit) {
        if (armed == id) { armed = null; act() } else armed = id
    }
}

@Composable
fun rememberTwice(): Twice {
    val t = remember { Twice() }
    LaunchedEffect(t.armed) { if (t.armed != null) { kotlinx.coroutines.delay(4_000); t.armed = null } }
    return t
}

/**
 * A page that no longer exists (a profile removed elsewhere, say): back up to the one above. A page
 * that is already leaving (removed by its own row, say) is gone by design, and must not pop a second layer.
 */
@Composable
internal fun GonePage(nav: SettingsNav) {
    val leaving = LocalSettingsLeaving.current
    LaunchedEffect(leaving) { if (!leaving) nav.up() }
}
