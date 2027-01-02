package app.harbor.phone.pages.settings

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.HorizontalDivider
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextDirection
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.zIndex
import app.harbor.core.base.tr
import app.harbor.phone.base.LocalWay
import app.harbor.phone.look.*
import kotlin.math.roundToInt

/** A page of Settings: its name, the way back, and what is on it down a column. [head]: what stands at its top instead of the two. */
@Composable
internal fun SetPage(title: String, end: @Composable RowScope.() -> Unit = {}, scrolls: Boolean = true, head: (@Composable () -> Unit)? = null, content: @Composable ColumnScope.() -> Unit) {
    val nav = LocalSettingsNav.current
    val way = LocalWay.current
    val deep = nav.path.isNotEmpty()
    Column(Modifier.fillMaxSize().statusBarsPadding().navigationBarsPadding()) {
        if (head != null) head() else SheetHead(title, { if (deep) nav.back() else way.settings = null }, Modifier.padding(top = 8.dp), "chevron.backward", end)
        Column(
            Modifier.fillMaxWidth().weight(1f).then(if (scrolls) Modifier.verticalScroll(rememberScrollState()) else Modifier).imePadding()
                .padding(top = 12.dp, bottom = if (scrolls) LocalBarRoom.current + 24.dp else 0.dp),
            Arrangement.spacedBy(24.dp), content = content,
        )
    }
}

/** A group of lines on one card, its name over it and what it says under it. */
@Composable
internal fun SetGroup(title: String? = null, foot: String? = null, bad: String? = null, content: @Composable ColumnScope.() -> Unit) {
    Column(Modifier.fillMaxWidth().padding(horizontal = 16.dp), Arrangement.spacedBy(8.dp)) {
        if (title != null) Text(title, Modifier.padding(horizontal = 16.dp).semantics { heading() }, color = Theme.inkMuted, style = Type.footnote.semibold)
        Column(Modifier.fillMaxWidth().clip(Theme.cardShape).background(Theme.surface), content = content)
        if (bad != null) SetFoot(bad, Theme.danger)
        if (foot != null) SetFoot(foot)
    }
}

@Composable
internal fun SetFoot(words: String, color: Color = Theme.inkMuted) = Text(words, Modifier.padding(horizontal = 16.dp), color, style = Type.footnote)

/** [icons]: the lines have one before their words, and it stands clear of them. */
@Composable
internal fun SetBetween(icons: Boolean = false) = HorizontalDivider(Modifier.padding(start = if (icons) 50.dp else 16.dp), color = Color.White.copy(alpha = 0.1f))

/** A line's name with a quiet one under it. */
@Composable
internal fun SetWords(title: String, under: String? = null, modifier: Modifier = Modifier, danger: Boolean = false) {
    Column(modifier, Arrangement.spacedBy(2.dp)) {
        Text(title, color = if (danger) Theme.danger else Theme.ink, style = Type.body)
        if (!under.isNullOrEmpty()) Text(under, color = Theme.inkMuted, style = Type.footnote)
    }
}

/** One line of a group. [now] stands beside the words, or under them where there is no room. */
@Composable
internal fun SetLine(
    title: String, under: String? = null, modifier: Modifier = Modifier, now: String? = null, leading: String? = null, opens: Boolean = false,
    symbol: String? = null, danger: Boolean = false, busy: Boolean = false, enabled: Boolean = true, checked: Boolean? = null, go: (() -> Unit)? = null,
) {
    val words = if (bigText && now != null) listOfNotNull(under?.ifEmpty { null }, now).joinToString("\n") else under
    Row(
        modifier.fillMaxWidth().then(if (go != null) Modifier.clickable(enabled = enabled && !busy, role = Role.Button, onClick = go) else Modifier)
            .then(if (checked == true) Modifier.semantics { selected = true } else Modifier)
            .heightIn(min = 50.dp).graphicsLayer { alpha = if (enabled) 1f else 0.45f }.padding(horizontal = 16.dp, vertical = 10.dp),
        Arrangement.spacedBy(12.dp), Alignment.CenterVertically,
    ) {
        if (leading != null) Symbol(leading, size = 22.dp)
        SetWords(title, words, Modifier.weight(1f), danger)
        if (now != null && !bigText) Text(now, Modifier.widthIn(max = 180.dp), Theme.inkMuted, style = Type.body, maxLines = 2, overflow = TextOverflow.Ellipsis, textAlign = TextAlign.End)
        if (busy) Working()
        if (checked != null) Symbol("checkmark", size = 20.dp, tint = if (checked) Theme.ink else Color.Transparent)
        if (symbol != null) Symbol(symbol, size = 16.dp, tint = Theme.inkSubtle)
        else if (opens) Symbol("chevron.forward", size = 18.dp, tint = Theme.inkSubtle)
    }
}

/** A switch with its words; the whole line turns it. */
@Composable
internal fun SetSwitch(title: String, on: Boolean, under: String? = null, modifier: Modifier = Modifier, enabled: Boolean = true, change: (Boolean) -> Unit) {
    Row(
        modifier.fillMaxWidth().clickable(enabled = enabled, role = Role.Switch) { change(!on) }.heightIn(min = 50.dp).graphicsLayer { alpha = if (enabled) 1f else 0.45f }.padding(horizontal = 16.dp, vertical = 10.dp),
        Arrangement.spacedBy(12.dp), Alignment.CenterVertically,
    ) {
        SetWords(title, under, Modifier.weight(1f))
        InkSwitch(on, enabled = enabled, change = null)
    }
}

/** A page on the web, outside Loaf. */
@Composable
internal fun SetWeb(title: String, page: String, under: String? = null) {
    val web = LocalUriHandler.current
    SetLine(title, under, symbol = "arrow.up.forward") { runCatching { web.openUri(page) } }
}

/** A line a search led to is brought into view and lit for a moment. */
@Composable
internal fun SetLit(id: String, content: @Composable () -> Unit) {
    val nav = LocalSettingsNav.current
    val reach = remember { BringIntoViewRequester() }
    val lit = nav.found == id
    val by by animateFloatAsState(if (lit) 0.14f else 0f, Motion.quick.here(), label = "lit")
    LaunchedEffect(lit) { if (lit) reach.bringIntoView() }
    Box(Modifier.fillMaxWidth().bringIntoViewRequester(reach).background(Theme.ink.copy(alpha = by))) { content() }
}

/** One line of typing. Addresses, keys and codes are written from the left in every language. */
@Composable
internal fun SetField(
    text: String, hint: String, modifier: Modifier = Modifier, secret: Boolean = false, keyboard: KeyboardType = KeyboardType.Text,
    done: () -> Unit = {}, change: (String) -> Unit,
) {
    CompositionLocalProvider(LocalLayoutDirection provides if (keyboard == KeyboardType.Text) LocalLayoutDirection.current else LayoutDirection.Ltr) {
        Box(modifier.fillMaxWidth().heightIn(min = 48.dp).semantics { contentDescription = hint }, Alignment.CenterStart) {
            if (text.isEmpty()) Text(hint, color = Theme.inkSubtle, style = Type.body, maxLines = 1)
            BasicTextField(
                text, change, Modifier.fillMaxWidth(), singleLine = true,
                textStyle = Type.body.copy(color = Theme.ink, textDirection = TextDirection.Content), cursorBrush = SolidColor(Theme.ink),
                visualTransformation = if (secret) PasswordVisualTransformation() else VisualTransformation.None,
                keyboardOptions = KeyboardOptions(autoCorrectEnabled = false, keyboardType = keyboard, imeAction = ImeAction.Done),
                keyboardActions = KeyboardActions(onDone = { done(); defaultKeyboardAction(ImeAction.Done) }),
            )
        }
    }
}

/** Lines dragged into their order by the handle at their end; [move] is told where one was let go. */
@Composable
internal fun <T> SetReorder(items: List<T>, key: (T) -> String, move: (from: Int, to: Int) -> Unit, line: @Composable RowScope.(T) -> Unit) {
    var held by remember { mutableStateOf(-1) }
    var by by remember { mutableFloatStateOf(0f) }
    var high by remember { mutableIntStateOf(1) }
    val now by rememberUpdatedState(items)
    val moves by rememberUpdatedState(move)
    fun target(from: Int) = (from + (by / high).roundToInt()).coerceIn(0, now.lastIndex)
    items.forEachIndexed { i, item ->
        key(key(item)) {
            val to = if (held < 0) i else target(held)
            val shift = when {
                held < 0 -> 0f
                i == held -> by
                i in (held + 1)..to -> -high.toFloat()
                i in to..<held -> high.toFloat()
                else -> 0f
            }
            Column(Modifier.zIndex(if (i == held) 1f else 0f).graphicsLayer { translationY = shift }.background(if (i == held) Theme.elevated else Color.Transparent).onSizeChanged { if (held < 0) high = maxOf(1, it.height) }) {
                Row(Modifier.fillMaxWidth().heightIn(min = 50.dp).padding(start = 16.dp, end = 4.dp), verticalAlignment = Alignment.CenterVertically) {
                    line(item)
                    val at by rememberUpdatedState(i)
                    Box(
                        Modifier.size(48.dp).pointerInput(Unit) {
                            detectDragGestures(
                                onDragStart = { held = at; by = 0f },
                                onDragEnd = { val from = held; if (from >= 0) { val t = target(from); held = -1; if (t != from) moves(from, t) } },
                                onDragCancel = { held = -1 },
                            ) { change, amount -> change.consume(); by += amount.y }
                        }, Alignment.Center,
                    ) { Symbol("line.3.horizontal", size = 22.dp, tint = Theme.inkSubtle) }
                }
                if (i < items.lastIndex) SetBetween()
            }
        }
    }
}

/** A search without results. */
@Composable
internal fun SetUnfound(query: String) = Nothing("magnifyingglass", tr("Nothing found for \"{q}\"", "q" to query))

/** The field a list is looked through by. */
@Composable
internal fun SetSearch(query: String, hint: String, modifier: Modifier = Modifier, change: (String) -> Unit) {
    Row(
        Modifier.fillMaxWidth().padding(horizontal = 16.dp).clip(RoundedCorners).background(Theme.surface).padding(start = 14.dp, end = 4.dp),
        Arrangement.spacedBy(8.dp), Alignment.CenterVertically,
    ) {
        Symbol("magnifyingglass", size = 18.dp, tint = Theme.inkMuted)
        SetField(query, hint, modifier.weight(1f), change = change)
        if (query.isNotEmpty()) Box(Modifier.size(48.dp).clickable(role = Role.Button) { change("") }.semantics { contentDescription = tr("Clear") }, Alignment.Center) {
            Symbol("xmark.circle.fill", size = 18.dp, tint = Theme.inkSubtle)
        }
    }
}

private val RoundedCorners = androidx.compose.foundation.shape.RoundedCornerShape(50)
