package app.harbor.phone.pages.start

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.Crossfade
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.autofill.ContentType
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.layout
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.contentType
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.text
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.OffsetMapping
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.text.input.TransformedText
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.LineBreak
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.platform.LocalDensity
import app.harbor.core.base.tr
import app.harbor.phone.look.Motion
import app.harbor.phone.look.Symbol
import app.harbor.phone.look.SymbolSwap
import app.harbor.phone.look.Text
import app.harbor.phone.look.Theme
import app.harbor.phone.look.Type
import app.harbor.phone.look.Working
import app.harbor.phone.look.bold
import app.harbor.phone.look.here
import app.harbor.phone.look.medium
import app.harbor.phone.look.press
import app.harbor.phone.look.semibold
import app.harbor.phone.look.whole

// What the steps of the sign-in page are made of.

/** What a step shows while it is the one that is up; as it leaves it stays as it was. */
@Composable
internal fun <T> kept(here: Boolean, now: T): T {
    val last = remember { Last(now) }
    if (here) last.it = now
    return last.it
}
private class Last<T>(var it: T)

/** A step's question, large, and what stands under it: always as high, so that the field keeps its place. */
@Composable
internal fun StepHead(title: String, under: @Composable BoxScope.() -> Unit) {
    val room = LocalStepRoom.current
    Text(title, Modifier.fillMaxWidth().stepPart(0).semantics { heading() }, style = titleStyle(title, room), textAlign = TextAlign.Center)
    Box(Modifier.fillMaxWidth().heightIn(min = if (room.low) 48.dp else 52.dp).stepPart(1), Alignment.Center, content = under)
}

/** On one line where it needn't be much smaller for that, else on two of about the same length. */
@Composable
private fun titleStyle(title: String, room: StepRoom): TextStyle {
    val large = Type.title.bold.copy(fontSize = if (room.low) 27.sp else 30.sp, lineHeight = if (room.low) 32.sp else 36.sp, lineBreak = LineBreak.Heading)
    val measure = rememberTextMeasurer()
    val px = with(LocalDensity.current) { room.width.toPx() }
    val by = remember(title, large, px, measure) { px / measure.measure(title, large, softWrap = false).size.width * 0.99f }
    return when {
        by >= 1f -> large
        by >= 0.8f -> large.copy(fontSize = large.fontSize * by)
        else -> large.copy(fontSize = large.fontSize * 0.9f, lineHeight = large.lineHeight * 0.92f).whole(title, room.width)
    }
}

@Composable
internal fun StepText(text: String, modifier: Modifier = Modifier) =
    Text(text, modifier.padding(vertical = 4.dp), Theme.inkMuted, style = Type.subheadline, textAlign = TextAlign.Center)

/** Between a step's head and its field. */
@Composable
internal fun Modifier.fieldGap() = padding(top = if (LocalStepRoom.current.low) 4.dp else 12.dp)

/** The one thing to type, with the arrow that carries on; the keyboard's own key does the same. `lit`: what is typed will do; `blocks`: it is a key, whose letters stand together that many at a time. */
@Composable
internal fun StepField(
    value: String, hint: String, focus: FocusRequester, lit: Boolean, modifier: Modifier = Modifier, busy: Boolean = false, secret: Boolean = false, blocks: Int = 0,
    kind: ContentType? = null, last: Boolean = false, go: () -> Unit, change: (String) -> Unit,
) {
    var shown by rememberSaveable { mutableStateOf(false) }
    var typing by remember { mutableStateOf(false) }
    val ground by animateFloatAsState(if (typing) 0.11f else 0.075f, Motion.quick.here(), label = "field")
    var typed by remember { mutableStateOf(TextFieldValue(value, TextRange(value.length))) }
    val here = LocalLayoutDirection.current
    val code = blocks > 0
    fun same(text: String) = text.equals(value, ignoreCase = code)
    Row(
        modifier.fillMaxWidth().drawBehind { drawRoundRect(Theme.ink, cornerRadius = CornerRadius(17.dp.toPx()), alpha = ground) }.heightIn(min = 54.dp).padding(end = 3.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        // A key runs from the left in every language, its name as the language does.
        CompositionLocalProvider(LocalLayoutDirection provides if (code && value.isNotEmpty()) LayoutDirection.Ltr else here) {
            BasicTextField(
                if (same(typed.text)) typed else typed.shapedAs(value), { typed = it; if (!same(it.text)) change(it.text) },
                Modifier.weight(1f).focusRequester(focus).onFocusChanged { typing = it.isFocused }.semantics { contentDescription = hint; if (kind != null) contentType = kind },
                textStyle = if (code && value.isNotEmpty()) Type.callout.copy(color = Theme.ink, fontFamily = FontFamily.Monospace) else Type.body.copy(color = Theme.ink),
                keyboardOptions = KeyboardOptions(
                    capitalization = if (code) KeyboardCapitalization.Characters else KeyboardCapitalization.None, autoCorrectEnabled = false,
                    keyboardType = if (secret) KeyboardType.Password else KeyboardType.Text, imeAction = if (last) ImeAction.Go else ImeAction.Next,
                ),
                keyboardActions = KeyboardActions { go() }, singleLine = true, cursorBrush = SolidColor(Theme.ink),
                visualTransformation = if (secret && !shown) PasswordVisualTransformation() else if (code) remember(blocks) { KeyBlocks(blocks) } else VisualTransformation.None,
                decorationBox = { field ->
                    Box(Modifier.fillMaxWidth().heightIn(min = 54.dp).padding(start = 20.dp, end = 4.dp, top = 8.dp, bottom = 8.dp), Alignment.CenterStart) {
                        if (value.isEmpty()) Text(hint, color = Theme.inkSubtle, style = Type.body, maxLines = 1)
                        field()
                    }
                },
            )
        }
        if (secret) Box(Modifier.press(to = 0.9f) { shown = !shown }.size(44.dp, 48.dp).semantics { contentDescription = if (shown) tr("Hide password") else tr("Show password") }, Alignment.Center) {
            SymbolSwap(if (shown) "eye.slash.line" else "eye.line", 20.dp, Theme.inkSubtle)
        }
        Onwards(lit, busy, value.isNotEmpty(), go)
    }
}

/**
 * A key's letters in blocks, large. The dashes are only drawn: a text changed under a keyboard makes that start anew, and
 * what was typed meanwhile is lost.
 */
internal class KeyBlocks(private val size: Int) : VisualTransformation {
    override fun filter(text: AnnotatedString) = TransformedText(
        AnnotatedString(text.text.map(Char::uppercaseChar).chunked(size).joinToString("-") { it.joinToString("") }),
        object : OffsetMapping {
            override fun originalToTransformed(offset: Int) = offset + (offset - 1).coerceAtLeast(0) / size
            override fun transformedToOriginal(offset: Int) = offset - offset / (size + 1)
        },
    )
}

/** Faint till the answer will do, and a turning wheel while Harbor is asked. */
@Composable
private fun Onwards(lit: Boolean, busy: Boolean, enabled: Boolean, go: () -> Unit) {
    val spec = Motion.quick.here<Float>()
    val light by animateFloatAsState(if (busy) 0f else if (lit) 1f else 0.1f, spec, label = "lit")
    val arrow by animateFloatAsState(if (busy) 0f else 1f, spec, label = "arrow")
    val ink by animateColorAsState(if (lit) Theme.canvas else Theme.inkSubtle, Motion.quick.here(), label = "ink")
    Box(
        Modifier.press(enabled && !busy, to = 0.9f, go = go).size(48.dp).drawBehind { drawCircle(Theme.ink, 18.dp.toPx(), alpha = light) }.semantics { contentDescription = if (busy) tr("Checking…") else tr("Continue") },
        Alignment.Center,
    ) {
        Symbol("arrow.forward", Modifier.graphicsLayer { alpha = arrow }, 21.dp, ink)
        Fades(busy) { Working(size = 20.dp) }
    }
}

@Composable
private fun Fades(on: Boolean, content: @Composable () -> Unit) {
    val spec = Motion.quick.here<Float>()
    AnimatedVisibility(on, enter = fadeIn(spec), exit = fadeOut(spec)) { content() }
}

/** The rule for what is typed, and in its place what is wrong with it, said aloud too. There is room for a second line, so that what is under it stays where it is. */
@Composable
internal fun StepWord(rule: String?, trouble: String?, modifier: Modifier = Modifier) {
    val now = trouble ?: rule.orEmpty()
    Box(
        Modifier.fillMaxWidth().layout { m, c ->
            val p = m.measure(c)
            layout(p.width, maxOf(42.dp.roundToPx(), p.height - 4.dp.roundToPx())) { p.place(0, 0) }
        }.then(modifier).clearAndSetSemantics { if (now.isNotEmpty()) text = AnnotatedString(now); if (trouble != null) liveRegion = LiveRegionMode.Assertive },
    ) {
        Crossfade(now to (trouble != null), animationSpec = Motion.quick.here(), label = "word") { (words, wrong) ->
            Text(words, Modifier.fillMaxWidth(), if (wrong) Theme.danger else Theme.inkSubtle, style = Type.footnote, textAlign = TextAlign.Center)
        }
    }
}

/** The quiet words under a field. */
@Composable
internal fun StepLink(words: String, modifier: Modifier = Modifier, enabled: Boolean = true, symbol: String? = null, go: () -> Unit) =
    Row(modifier.press(enabled, go = go).heightIn(min = 48.dp).padding(horizontal = 14.dp), Arrangement.spacedBy(7.dp), Alignment.CenterVertically) {
        if (symbol != null) Symbol(symbol, size = 17.dp, tint = Theme.inkMuted)
        Text(words, color = Theme.inkMuted, style = Type.subheadline.medium, textAlign = TextAlign.Center)
    }

/** The one thing to press on a step where nothing is typed. */
@Composable
internal fun StepButton(words: String, modifier: Modifier = Modifier, busy: Boolean = false, enabled: Boolean = true, go: () -> Unit) {
    val light by animateFloatAsState(if (enabled) 1f else 0.1f, Motion.quick.here(), label = "button")
    val ink by animateColorAsState(if (enabled) Color.Black else Theme.inkSubtle, Motion.quick.here(), label = "ink")
    val said by animateFloatAsState(if (busy) 0f else 1f, Motion.quick.here(), label = "words")
    Box(
        modifier.press(enabled && !busy, go = go).widthIn(min = 220.dp).heightIn(min = 50.dp).drawBehind { drawRoundRect(Theme.ink, cornerRadius = CornerRadius(size.height / 2), alpha = light) }
            .padding(horizontal = 30.dp, vertical = 6.dp).then(if (busy) Modifier.semantics { contentDescription = tr("Checking…") } else Modifier),
        Alignment.Center,
    ) {
        Text(words, Modifier.graphicsLayer { alpha = said }, ink, style = Type.headline, textAlign = TextAlign.Center)
        Fades(busy) { Working(color = Color.Black) }
    }
}

/** A code to read off. */
@Composable
internal fun StepCode(code: String, modifier: Modifier = Modifier) = CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
    Text(code, modifier, style = Type.title3.semibold.copy(fontFamily = FontFamily.Monospace, letterSpacing = 0.5.sp), textAlign = TextAlign.Center)
}
