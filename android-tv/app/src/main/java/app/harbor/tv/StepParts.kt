package app.harbor.tv

import android.view.View
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.ArrowForward
import androidx.compose.material.icons.outlined.Check
import androidx.compose.material.icons.outlined.Edit
import androidx.compose.material.icons.outlined.Visibility
import androidx.compose.material.icons.outlined.VisibilityOff
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.State
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.focus.FocusDirection
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.OffsetMapping
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.text.input.TransformedText
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.text.style.LineBreak
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat
import androidx.tv.material3.ExperimentalTvMaterial3Api
import androidx.tv.material3.Text
import kotlinx.coroutines.delay

/*
 * What the steps of the sign-in pages are made of (the Mac's SignInParts.swift). White is the remote: whatever it points
 * at fills with it and lifts, and nothing else on the page is, so it is found at a glance.
 */

private val StepWidth = 440.dp
private val FieldHeight = 54.dp
internal val StepTitle = H.title.copy(fontSize = 36.sp, lineHeight = 44.sp, letterSpacing = (-0.9).sp)
internal val StepSubtle = Color(0xFF82858C)
internal val StepDanger = Color(0xFFFF8A80)

/** The ink laid over the page, as one flat colour: a see-through one would show the shadow under it. */
private fun laid(alpha: Float) = lerp(H.bg, H.text, alpha)

/** A step's question, large, and what stands under it: always as high, so that the field keeps its place. */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
internal fun StepHead(title: String, under: @Composable BoxScope.() -> Unit = { }) {
    Text(title, Modifier.fillMaxWidth().stepPart(0).semantics { heading() }, style = StepTitle, textAlign = TextAlign.Center, maxLines = 1, overflow = TextOverflow.Ellipsis)
    Box(Modifier.fillMaxWidth().padding(vertical = 4.dp).heightIn(min = 40.dp).stepPart(1), Alignment.Center, content = under)
}

@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
internal fun StepText(text: String, modifier: Modifier = Modifier) =
    Text(text, modifier.widthIn(max = 640.dp), style = H.body.copy(fontSize = 16.sp, lineHeight = 23.sp, lineBreak = LineBreak.Heading), textAlign = TextAlign.Center)

/** The rule for what is typed, and in its place what is wrong with it, said aloud too. A line is kept free, so that what is under it stays where it is. */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
internal fun StepWord(rule: String?, trouble: String?, modifier: Modifier = Modifier) = Box(
    modifier.padding(top = 10.dp).heightIn(min = 22.dp).widthIn(max = 640.dp).semantics { if (trouble != null) liveRegion = LiveRegionMode.Assertive },
    Alignment.TopCenter,
) {
    SoftSwap((trouble ?: rule.orEmpty()) to (trouble != null)) { (words, wrong) ->
        Text(words, style = H.body.copy(color = if (wrong) StepDanger else StepSubtle, fontSize = 14.sp, lineHeight = 20.sp), textAlign = TextAlign.Center)
    }
}

/** Quiet words that act: plain until the remote points at them. */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
internal fun StepLink(words: String, modifier: Modifier = Modifier, icon: ImageVector? = null, says: String? = null, go: () -> Unit) {
    var focused by remember { mutableStateOf(false) }
    val fill = animateColorAsState(if (focused) H.light else H.light.copy(alpha = 0f), tween(LocalFx.current.liftMs), label = "link")
    val ink = if (focused) H.onLight else H.dim
    Row(
        modifier.controlLift(focused).roundFill(fill)
            .onFocusChanged { focused = it.isFocused }
            .then(if (says != null) Modifier.semantics(mergeDescendants = true) { contentDescription = says; stateDescription = words } else Modifier)
            .clickable(interactionSource = null, indication = null, onClick = go)
            .padding(horizontal = 20.dp, vertical = 9.dp),
        Arrangement.spacedBy(8.dp), Alignment.CenterVertically,
    ) {
        Text(words, Modifier.weight(1f, fill = false), style = H.label.copy(color = ink, fontSize = 16.sp), maxLines = 1, overflow = TextOverflow.Ellipsis)
        if (icon != null) Image(icon, null, Modifier.size(15.dp), colorFilter = ColorFilter.tint(ink))
    }
}

/** Whose account it is, a press away from being another. */
@Composable
internal fun StepName(name: String, go: () -> Unit) = StepLink(name, Modifier.widthIn(max = StepWidth), Icons.Outlined.Edit, "Change", go)

/** The one thing to press on a step where nothing is typed. */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
internal fun StepButton(words: String, modifier: Modifier = Modifier, busy: Boolean = false, enabled: Boolean = true, go: () -> Unit) {
    var focused by remember { mutableStateOf(false) }
    val fx = LocalFx.current
    val fill = animateColorAsState(if (focused) H.light else laid(if (enabled) 0.2f else 0.09f), tween(fx.liftMs), label = "button")
    val said = animateFloatAsState(if (busy) 0f else 1f, tween(fx.liftMs), label = "words")
    Box(
        modifier.controlLift(focused).roundFill(fill)
            .onFocusChanged { focused = it.isFocused }
            .focusProperties { canFocus = enabled }
            .then(if (busy) Modifier.semantics { contentDescription = "Checking…" } else Modifier)
            .clickable(interactionSource = null, indication = null) { if (enabled && !busy) go() }
            .widthIn(min = 230.dp).height(50.dp).padding(horizontal = 30.dp),
        Alignment.Center,
    ) {
        Text(words, Modifier.litBy { said.value }, style = H.label.copy(color = if (focused) H.onLight else if (enabled) H.text else StepSubtle, fontSize = 17.sp), maxLines = 1)
        Wheel(busy, if (focused) H.onLight else H.text)
    }
}

/** Something to say yes to, with its box. */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
internal fun StepTick(words: String, on: Boolean, modifier: Modifier = Modifier, go: () -> Unit) {
    var focused by remember { mutableStateOf(false) }
    val fx = LocalFx.current
    val fill = animateColorAsState(if (focused) H.light else H.light.copy(alpha = 0f), tween(fx.liftMs), label = "tick")
    val ticked = animateFloatAsState(if (on) 1f else 0f, tween(fx.liftMs), label = "ticked")
    val ink = if (focused) H.onLight else H.text
    Row(
        modifier.controlLift(focused, by = 0.35f).roundFill(fill)
            .onFocusChanged { focused = it.isFocused }
            .semantics(mergeDescendants = true) { stateDescription = if (on) "Ticked" else "Not ticked" }
            .clickable(interactionSource = null, indication = null, onClick = go)
            .padding(start = 14.dp, end = 22.dp, top = 10.dp, bottom = 10.dp),
        Arrangement.spacedBy(12.dp), Alignment.CenterVertically,
    ) {
        Box(Modifier.size(22.dp).drawBehind { drawRoundRect(ink, cornerRadius = CornerRadius(6.5.dp.toPx()), alpha = 0.16f + 0.84f * ticked.value) }, Alignment.Center) {
            Image(Icons.Outlined.Check, null, Modifier.size(17.dp).litBy { ticked.value }, colorFilter = ColorFilter.tint(if (focused) H.light else H.onLight))
        }
        Text(words, style = H.label.copy(color = if (focused) H.onLight else H.dim, fontSize = 16.sp), maxLines = 1)
    }
}

/** A code to read off, from the sofa. On one line whatever its letters: one broken in two is copied wrong. */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
internal fun StepCode(code: String, modifier: Modifier = Modifier, size: Int = 32) =
    Text(code, modifier, style = H.title.copy(fontSize = size.sp, lineHeight = (size + 8).sp, fontFamily = FontFamily.Monospace, fontWeight = FontWeight.SemiBold, letterSpacing = 1.4.sp), maxLines = 1, softWrap = false, overflow = TextOverflow.Visible)

/** Turning while Harbor is asked. */
@Composable
internal fun Wheel(visible: Boolean, color: Color, size: Dp = 20.dp) {
    val shown = animateFloatAsState(if (visible) 1f else 0f, tween(LocalFx.current.fadeInMs), label = "wheel")
    val gone by remember { derivedStateOf { shown.value == 0f } }
    if (gone) return
    val angle = rememberInfiniteTransition(label = "wheel").animateFloat(0f, 360f, infiniteRepeatable(tween(900, easing = LinearEasing)), label = "angle")
    Canvas(Modifier.size(size).graphicsLayer { rotationZ = angle.value; alpha = shown.value }) {
        val w = 2.dp.toPx()
        drawArc(color, 0f, 270f, useCenter = false, topLeft = Offset(w, w), size = Size(this.size.width - 2 * w, this.size.height - 2 * w), style = Stroke(w, cap = StrokeCap.Round))
    }
}

/**
 * The one thing to type, with the arrow that carries on. The remote comes to rest on it and OK starts the typing, which is
 * when the keyboard opens; the keyboard's own Next carries on too, and the next step's field then takes the keyboard over.
 * Up, Down, Back or a closed keyboard end the typing. `lit`: what is typed will do; `blocks`: it is a key, whose letters
 * stand together that many at a time; `mail`: it is an address; `last`: nothing more is typed after this.
 */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
internal fun StepField(
    value: String, hint: String, here: Boolean, lit: Boolean, modifier: Modifier = Modifier, busy: Boolean = false, secret: Boolean = false, blocks: Int = 0,
    mail: Boolean = false, last: Boolean = false, go: () -> Unit, change: (String) -> Unit,
) {
    val fx = LocalFx.current
    val room = LocalStepRoom.current
    val me = remember { Any() }
    var focused by remember { mutableStateOf(false) }
    var editing by remember { mutableStateOf(false) }
    var shown by remember { mutableStateOf(false) }
    val box = stepFocus(here, types = true)
    val input = remember { FocusRequester() }
    val focusManager = LocalFocusManager.current
    val keyboard = LocalSoftwareKeyboardController.current
    val view = LocalView.current

    fun ends() {
        editing = false
        if (room.typing === me) { room.typing = null; keyboard?.hide() }
    }
    val up by rememberUpdatedState(here)
    fun stop() { ends(); if (up) runCatching { box.requestFocus() } }
    DisposableEffect(Unit) { onDispose { if (room.typing === me) room.typing = null } }

    // Someone typing goes on typing in the next step.
    LaunchedEffect(here) { if (here && room.typing != null) editing = true }
    LaunchedEffect(editing) {
        if (!editing) return@LaunchedEffect
        room.typing = me
        input.take()
        // The keyboard takes the first Back itself, and closes without a word to the field.
        var open = false
        var closed = 0
        while (up) {
            delay(150)
            if (keyboardUp(view)) { open = true; closed = 0 } else if (open && ++closed == 2) { stop(); break }
        }
    }
    LaunchedEffect(busy) { if (busy && editing) stop() }

    val squish = pressSquish(focused)
    val lift = animateFloatAsState(if (focused && !editing) 1f else 0f, tween(fx.liftMs + 40, easing = Settle), label = "fieldLift")
    val fill = animateColorAsState(laid(if (editing) 0.11f else if (focused) 0.24f else 0.075f), tween(fx.liftMs), label = "field")
    val code = blocks > 0
    var typed by remember { mutableStateOf(TextFieldValue(value, TextRange(value.length))) }
    fun same(text: String) = if (code) GateDesk.letters(text) == value else text == value
    val style = if (code && value.isNotEmpty()) H.label.copy(fontSize = 18.sp, fontFamily = FontFamily.Monospace) else H.label.copy(fontSize = 18.sp, fontWeight = FontWeight.Medium)
    Row(
        modifier.width(StepWidth).height(FieldHeight)
            .graphicsLayer { val s = (1f + (fx.lift - 1f) * 0.35f * lift.value) * squish.value; scaleX = s; scaleY = s }
            .drawBehind { focusShadow(lift.value, spread = 18.dp, drop = 8.dp, depth = 0.62f) }
            .roundFill(fill, 17.dp)
            .padding(end = 8.dp),
        Arrangement.spacedBy(6.dp), Alignment.CenterVertically,
    ) {
        Box(
            Modifier.weight(1f).fillMaxHeight().then(squish.keys)
                .focusRequester(box)
                .onFocusChanged { focused = it.hasFocus }
                .semantics { contentDescription = hint }
                .clickable(interactionSource = null, indication = null) { if (here && !busy) editing = true }
                .padding(start = 22.dp),
            Alignment.CenterStart,
        ) {
            if (value.isEmpty()) Text(hint, style = style.copy(color = if (focused && !editing) H.text.copy(alpha = 0.66f) else StepSubtle), maxLines = 1)
            BasicTextField(
                if (same(typed.text)) typed else TextFieldValue(value, TextRange(value.length)),
                { typed = it; if (!same(it.text)) change(it.text) },
                Modifier.fillMaxWidth()
                    .focusRequester(input)
                    .focusProperties { canFocus = editing }
                    .onFocusChanged { if (!it.isFocused && editing) ends() }
                    // Each key is taken whole, so that nothing else acts on it.
                    .onPreviewKeyEvent {
                        if (!editing) return@onPreviewKeyEvent false
                        val up = it.type == KeyEventType.KeyUp
                        when (it.key) {
                            Key.Back -> { if (up) stop(); true }
                            Key.DirectionDown, Key.DirectionUp -> {
                                if (!up) { stop(); focusManager.moveFocus(if (it.key == Key.DirectionDown) FocusDirection.Down else FocusDirection.Up) }
                                true
                            }
                            Key.DirectionCenter -> { if (up) keyboard?.show(); true }
                            else -> false
                        }
                    },
                textStyle = style, singleLine = true, cursorBrush = SolidColor(if (editing) H.text else Color.Transparent),
                keyboardOptions = KeyboardOptions(
                    capitalization = if (code) KeyboardCapitalization.Characters else KeyboardCapitalization.None, autoCorrectEnabled = false,
                    keyboardType = if (secret) KeyboardType.Password else if (mail) KeyboardType.Email else KeyboardType.Ascii, imeAction = if (last) ImeAction.Done else ImeAction.Next,
                ),
                keyboardActions = KeyboardActions { if (here) go() },
                visualTransformation = if (secret && !shown) PasswordVisualTransformation() else if (code) remember(blocks) { KeyBlocks(blocks) } else VisualTransformation.None,
            )
        }
        if (secret) RoundKey(if (shown) Icons.Outlined.VisibilityOff else Icons.Outlined.Visibility, if (shown) "Hide password" else "Show password", StepSubtle) { shown = !shown }
        // Nothing to carry on with: the remote passes it by. White at rest only while someone types and the remote is on the keyboard.
        RoundKey(
            Icons.AutoMirrored.Outlined.ArrowForward, if (busy) "Checking…" else "Continue", if (!lit) StepSubtle else if (editing) H.onLight else H.text,
            laid(if (!lit) 0.13f else if (editing) 1f else 0.34f), busy, value.isNotEmpty(),
        ) { if (here && !busy) go() }
    }
}

/** A round key inside a field. */
@Composable
private fun RoundKey(icon: ImageVector, says: String, ink: Color, rest: Color? = null, busy: Boolean = false, enabled: Boolean = true, go: () -> Unit) {
    var focused by remember { mutableStateOf(false) }
    val fx = LocalFx.current
    val fill = animateColorAsState(if (focused) H.light else rest ?: H.light.copy(alpha = 0f), tween(fx.liftMs), label = "key")
    val tint = animateColorAsState(if (focused) H.onLight else ink, tween(fx.liftMs), label = "keyInk")
    val seen = animateFloatAsState(if (busy) 0f else 1f, tween(fx.liftMs), label = "keyIcon")
    Box(
        Modifier.size(38.dp).controlLift(focused, round = true, by = 1.6f).roundFill(fill)
            .onFocusChanged { focused = it.isFocused }
            .focusProperties { canFocus = enabled }
            .semantics { contentDescription = says }
            .clickable(interactionSource = null, indication = null, onClick = go),
        Alignment.Center,
    ) {
        Tinted(icon, tint, Modifier.size(20.dp).litBy { seen.value })
        Wheel(busy, if (focused) H.onLight else H.text)
    }
}

@Composable
private fun Tinted(icon: ImageVector, tint: State<Color>, modifier: Modifier) = Image(icon, null, modifier, colorFilter = ColorFilter.tint(tint.value))

/** Whether the on-screen keyboard is open; asked, since the window isn't told about it on every Android. */
private fun keyboardUp(view: View) = ViewCompat.getRootWindowInsets(view)?.isVisible(WindowInsetsCompat.Type.ime()) == true

/**
 * A key's letters in blocks, large, whether or not its dashes are typed as well. All of that is only drawn: a text
 * changed under a keyboard makes that start anew, and what is typed meanwhile lands in the wrong place.
 */
internal class KeyBlocks(private val size: Int) : VisualTransformation {
    override fun filter(text: AnnotatedString): TransformedText {
        val drawn = StringBuilder()
        val there = IntArray(text.length + 1)
        val back = mutableListOf(0)
        var letters = 0
        text.text.forEachIndexed { i, c ->
            there[i] = drawn.length
            val letter = GateDesk.letters(c.toString())
            if (letter.isEmpty()) { back[back.lastIndex] = i + 1; return@forEachIndexed }
            if (letters > 0 && letters % size == 0) { drawn.append('-'); back += i }
            drawn.append(letter); back += i + 1
            letters++
        }
        there[text.length] = drawn.length
        return TransformedText(AnnotatedString(drawn.toString()), object : OffsetMapping {
            override fun originalToTransformed(offset: Int) = there[offset]
            override fun transformedToOriginal(offset: Int) = back[offset]
        })
    }
}
