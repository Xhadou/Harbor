package app.harbor.phone.look

import androidx.compose.ui.unit.Dp
import android.content.Intent
import android.net.Uri
import androidx.activity.compose.BackHandler
import androidx.compose.animation.animateContentSize
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.autofill.ContentType
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.layout.layout
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.contentType
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.compose.ui.window.SecureFlagPolicy
import app.harbor.core.base.tr
import app.harbor.phone.base.lastingScope
import kotlinx.coroutines.launch

// The lines pages of settings are made of: groups of them, what each can be, and one thing to type.

/** A page of groups under its name, with the way back at its start. */
@Composable
fun LinesPage(title: String, back: (() -> Unit)?, modifier: Modifier = Modifier, symbol: String = "chevron.backward", end: @Composable RowScope.() -> Unit = {}, content: @Composable ColumnScope.() -> Unit) {
    if (back != null) BackHandler(onBack = back)
    Column(modifier.fillMaxSize()) {
        SheetHead(title, back, symbol = symbol, end = end)
        Column(
            Modifier.fillMaxSize().imePadding().verticalScroll(rememberScrollState()).padding(start = 16.dp, end = 16.dp, top = 12.dp, bottom = 16.dp + LocalBarRoom.current),
            Arrangement.spacedBy(24.dp), content = content,
        )
    }
}

/** Lines that belong together, with a word over them and one under them. */
@Composable
fun Lines(modifier: Modifier = Modifier, head: String? = null, about: String? = null, foot: String? = null, wrong: String? = null, content: @Composable () -> Unit) {
    Column(modifier.fillMaxWidth(), Arrangement.spacedBy(8.dp)) {
        if (head != null) Text(head, Modifier.padding(horizontal = 16.dp).semantics { heading() }, Theme.inkMuted, style = Type.footnote.semibold)
        if (about != null) Text(about, Modifier.padding(start = 16.dp, end = 16.dp, bottom = 2.dp), Theme.inkMuted, style = Type.footnote)
        Parted(content)
        val said = wrong ?: foot
        if (!said.isNullOrEmpty()) Text(
            said, Modifier.padding(horizontal = 16.dp).then(if (wrong != null) Modifier.semantics { liveRegion = LiveRegionMode.Assertive } else Modifier),
            if (wrong != null) Theme.danger else Theme.inkMuted, style = Type.footnote,
        )
    }
}

/** One under the other on a surface, a hair's line between two of them. */
@Composable
private fun Parted(content: @Composable () -> Unit) {
    val ends = remember { mutableStateOf(emptyList<Int>()) }
    Layout(
        content,
        Modifier.fillMaxWidth().animateContentSize(Motion.quick.here()).clip(Theme.cardShape).background(Theme.surface).drawBehind {
            val from = 16.dp.toPx(); val rtl = layoutDirection == LayoutDirection.Rtl
            for (y in ends.value) drawLine(Color.White.copy(alpha = 0.09f), Offset(if (rtl) 0f else from, y.toFloat()), Offset(if (rtl) size.width - from else size.width, y.toFloat()), 1f)
        },
    ) { parts, room ->
        val laid = parts.map { it.measure(room.copy(minHeight = 0)) }.filter { it.height > 0 }
        var y = 0
        val at = laid.map { p -> y.also { y += p.height } }
        val next = at.drop(1)
        if (ends.value != next) ends.value = next
        layout(room.maxWidth, y) { laid.forEachIndexed { i, p -> p.placeRelative(0, at[i]) } }
    }
}

/** A line's name, and quiet words under it. */
@Composable
fun LineWords(title: String, text: String? = null, modifier: Modifier = Modifier, danger: Boolean = false, lines: Int = Int.MAX_VALUE) = Column(modifier, Arrangement.spacedBy(2.dp)) {
    Text(title, color = if (danger) Theme.danger else Theme.ink, style = Type.body, maxLines = lines, overflow = TextOverflow.Ellipsis)
    if (!text.isNullOrEmpty()) Text(text, color = Theme.inkMuted, style = Type.footnote, maxLines = lines, overflow = TextOverflow.Ellipsis)
}

/** One line; `go` null: it only says something. `start` and `end` stand beside its words. */
@Composable
fun Line(
    title: String, text: String? = null, modifier: Modifier = Modifier, danger: Boolean = false, enabled: Boolean = true, busy: Boolean = false, lines: Int = Int.MAX_VALUE,
    start: (@Composable () -> Unit)? = null, end: (@Composable () -> Unit)? = null, role: Role = Role.Button, go: (() -> Unit)? = null,
) {
    Row(
        modifier.fillMaxWidth().then(if (go != null) Modifier.clickable(enabled && !busy, role = role, onClick = go) else Modifier).heightIn(min = 52.dp).alpha(if (enabled) 1f else 0.45f)
            .padding(horizontal = 16.dp, vertical = 11.dp),
        Arrangement.spacedBy(14.dp), Alignment.CenterVertically,
    ) {
        start?.invoke()
        LineWords(title, text, Modifier.weight(1f), danger, lines)
        if (busy) Working() else end?.invoke()
    }
}

/** A line that leads on to a page of its own, with what it stands at; under its name where there is no room beside it. */
@Composable
fun LeadsOn(title: String, now: String? = null, modifier: Modifier = Modifier, text: String? = null, start: (@Composable () -> Unit)? = null, go: () -> Unit) {
    val big = bigText
    Line(title, if (big) listOfNotNull(text, now).joinToString("\n") else text, modifier, start = start, end = {
        Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
            if (!big && now != null) Text(now, Modifier.weight(1f, fill = false), Theme.inkMuted, style = Type.body, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Symbol("chevron.forward", size = 20.dp, tint = Theme.inkSubtle)
        }
    }, go = go)
}

@Composable
fun SwitchLine(title: String, on: Boolean, modifier: Modifier = Modifier, text: String? = null, enabled: Boolean = true, change: (Boolean) -> Unit) {
    Row(
        modifier.fillMaxWidth().toggleable(on, enabled = enabled, role = Role.Switch, onValueChange = change).heightIn(min = 52.dp).alpha(if (enabled) 1f else 0.45f).padding(horizontal = 16.dp, vertical = 6.dp),
        Arrangement.spacedBy(14.dp), Alignment.CenterVertically,
    ) {
        LineWords(title, text, Modifier.weight(1f))
        InkSwitch(on, change = null)
    }
}

/** One of a few, chosen from a menu; what it is stands beside its name, or under it in large type. */
@Composable
fun <T> PickLine(title: String, picks: List<Pair<T, String>>, now: T, modifier: Modifier = Modifier, enabled: Boolean = true, pick: (T) -> Unit) {
    val said = picks.firstOrNull { it.first == now }?.second.orEmpty()
    MenuButton({ picks.map { (v, words) -> MenuItem.Deed(words, on = v == now) { if (v != now) pick(v) } } }, "$title: $said", modifier.fillMaxWidth(), enabled) {
        val big = bigText
        Line(title, said.takeIf { big }, enabled = enabled, end = {
            Row(horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically) {
                if (!big) Text(said, color = Theme.inkMuted, style = Type.body, maxLines = 1, overflow = TextOverflow.Ellipsis)
                Symbol("chevron.up.chevron.down", size = 18.dp, tint = Theme.inkSubtle)
            }
        })
    }
}

/** A line whose deed takes a while; it can't be pressed again meanwhile, and goes on when the page is left. */
@Composable
fun WorkLine(title: String, text: String? = null, danger: Boolean = false, enabled: Boolean = true, go: suspend () -> Unit) {
    var busy by remember { mutableStateOf(false) }
    val scope = lastingScope()
    Line(title, text, danger = danger, enabled = enabled, busy = busy) { busy = true; scope.launch { try { go() } finally { busy = false } } }
}

/** A page on the web, outside Harbor. */
@Composable
fun WebLine(title: String, text: String? = null, page: String) {
    val open = webOpener()
    Line(title, text, end = { Symbol("arrow.up.forward", size = 18.dp, tint = Theme.inkSubtle) }) { open(page) }
}

/** Opens a page in the phone's browser; false where there is none. */
@Composable
fun webOpener(): (String) -> Boolean {
    val context = LocalContext.current
    return remember(context) {
        { page -> page.startsWith("http", ignoreCase = true) && runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(page)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }.isSuccess }
    }
}

// ------------------------------------------------------------ one thing to type

/** A field in a group of lines. What is typed is kept by whoever draws it, and nowhere else. */
@Composable
fun FieldLine(
    value: String, hint: String, modifier: Modifier = Modifier, secret: Boolean = false, code: Boolean = false, address: Boolean = false, kind: ContentType? = null, enabled: Boolean = true,
    focus: FocusRequester? = null, next: ImeAction = ImeAction.Done, enter: () -> Unit = {}, change: (String) -> Unit,
) {
    val own = focus ?: remember { FocusRequester() }
    // Addresses, codes and passwords run from the left in every language.
    CompositionLocalProvider(LocalLayoutDirection provides if (secret || code || address) LayoutDirection.Ltr else LocalLayoutDirection.current) {
        BasicTextField(
            value, change, modifier.fillMaxWidth().focusRequester(own).semantics { contentDescription = hint; if (kind != null) contentType = kind }, enabled,
            textStyle = Type.body.copy(color = Theme.ink), singleLine = true, cursorBrush = SolidColor(Theme.ink),
            keyboardOptions = KeyboardOptions(
                if (code) KeyboardCapitalization.Characters else KeyboardCapitalization.None, autoCorrectEnabled = false, imeAction = next,
                keyboardType = if (secret) KeyboardType.Password else if (address) KeyboardType.Uri else KeyboardType.Text,
            ),
            keyboardActions = KeyboardActions { enter() }, visualTransformation = if (secret) PasswordVisualTransformation() else VisualTransformation.None,
            decorationBox = { field ->
                Box(Modifier.fillMaxWidth().heightIn(min = 52.dp).padding(horizontal = 16.dp, vertical = 8.dp), Alignment.CenterStart) {
                    if (value.isEmpty()) Text(hint, color = Theme.inkSubtle, style = Type.body, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    field()
                }
            },
        )
    }
}

/** One thing to type: a name, a code, a password. `go` answers with what is wrong with it, or null. `blank`: an empty one is an answer too. */
class Ask(
    val title: String, val text: String?, val hint: String, val start: String = "", val secret: Boolean = false, val code: Boolean = false, val blank: Boolean = false,
    val action: String = tr("common.save"), val danger: Boolean = false, val go: suspend (String) -> String?,
) {
    var typed by mutableStateOf(start)
    var busy by mutableStateOf(false)
        private set
    var wrong by mutableStateOf<String?>(null)
        private set
    val ready: Boolean get() = !busy && (blank || typed.isNotBlank())

    fun type(new: String) { typed = new; wrong = null }

    /** True once it is through; what was typed is then forgotten. */
    suspend fun send(): Boolean {
        if (!ready) return false
        busy = true; wrong = null
        try { wrong = go(typed) } finally { busy = false }
        if (wrong == null) typed = ""
        return wrong == null
    }
}

@Composable
fun AskSheet(ask: Ask?, close: () -> Unit) = HarborSheet(ask, { if (ask?.busy != true) close() }, Detents.Fits) { a ->
    HoldsSheet(a.busy) {}
    val scope = lastingScope()
    val field = remember(a) { FocusRequester() }
    LaunchedEffect(a) { field.requestFocus() }
    fun send() { scope.launch { if (a.send()) close() } }
    Column(Modifier.imePadding()) {
        SheetHead(a.title, { if (!a.busy) close() })
        Column(Modifier.verticalScroll(rememberScrollState()).padding(horizontal = 16.dp, vertical = 12.dp), Arrangement.spacedBy(18.dp)) {
            Lines(foot = a.text, wrong = a.wrong) {
                FieldLine(a.typed, a.hint, secret = a.secret, code = a.code, kind = if (a.secret) ContentType.Password else null, enabled = !a.busy, focus = field, enter = ::send, change = a::type)
            }
            // What was wrong takes the words' place; a warning stays there to be read.
            if (a.danger && a.wrong != null && a.text != null) Text(a.text, Modifier.padding(horizontal = 16.dp), Theme.inkMuted, style = Type.footnote)
            if (a.danger) GlassButton(a.action, Modifier.fillMaxWidth(), danger = true, enabled = a.ready || a.busy, busy = a.busy, go = ::send)
            else MainButton(a.action, busy = a.busy, enabled = a.ready || a.busy, go = ::send)
            Spacer(Modifier.height(LocalBarRoom.current))
        }
    }
}

// ------------------------------------------------------------ over everything

/**
 * A page over the app and its sheets. `secret`: neither a screenshot nor the list of open apps shows it, which a
 * window has to say for itself: the app's own word doesn't reach this one.
 */
@Composable
fun OverPage(close: () -> Unit, secret: Boolean = false, content: @Composable () -> Unit) = Dialog(
    close, DialogProperties(usePlatformDefaultWidth = false, decorFitsSystemWindows = false, securePolicy = if (secret) SecureFlagPolicy.SecureOn else SecureFlagPolicy.Inherit),
) { Box(Modifier.fillMaxSize().background(Theme.canvas)) { content() } }

/** Words in the middle of the whole line, between what stands at its two ends; aside only as far as they need the room. */
@Composable
fun Middled(modifier: Modifier = Modifier, start: @Composable () -> Unit, end: @Composable () -> Unit, gap: Dp = 10.dp, middle: @Composable () -> Unit) =
    Layout(listOf(start, middle, end), modifier) { (starts, middles, ends), room ->
        val free = room.copy(minWidth = 0, minHeight = 0)
        val a = starts.map { it.measure(free) }
        val z = ends.map { it.measure(free) }
        val left = a.maxOfOrNull { it.width }?.takeIf { it > 0 }?.plus(gap.roundToPx()) ?: 0
        val right = z.maxOfOrNull { it.width }?.takeIf { it > 0 }?.plus(gap.roundToPx()) ?: 0
        val width = room.maxWidth
        val m = middles.map { it.measure(free.copy(maxWidth = (width - left - right).coerceAtLeast(0))) }
        val height = (a + m + z).maxOfOrNull { it.height }?.coerceAtLeast(room.minHeight) ?: room.minHeight
        layout(width, height) {
            a.forEach { it.placeRelative(0, (height - it.height) / 2) }
            z.forEach { it.placeRelative(width - it.width, (height - it.height) / 2) }
            m.forEach { it.placeRelative(((width - it.width) / 2).coerceIn(left, (width - right - it.width).coerceAtLeast(left)), (height - it.height) / 2) }
        }
    }
