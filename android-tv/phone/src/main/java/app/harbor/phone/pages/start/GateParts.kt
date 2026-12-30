package app.harbor.phone.pages.start

import android.content.ClipData
import android.content.ClipDescription
import android.content.ClipboardManager
import android.content.Context
import android.os.PersistableBundle
import android.view.Window
import android.view.WindowManager
import androidx.activity.compose.LocalActivity
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.requiredSize
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.autofill.ContentType
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.contentType
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import app.harbor.core.base.tr
import app.harbor.phone.R
import app.harbor.phone.base.lastingScope
import app.harbor.phone.look.Symbol
import app.harbor.phone.look.Text
import app.harbor.phone.look.Theme
import app.harbor.phone.look.Type
import app.harbor.phone.look.bold
import app.harbor.phone.look.semibold
import java.util.WeakHashMap
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

// What the pages on the way in are made of, and those that look like them: a PIN, a key, a child's time that is up.

/** In the middle of the screen, scrolled where it doesn't fit. */
@Composable
internal fun GatePage(content: @Composable ColumnScope.() -> Unit) = BoxWithConstraints(Modifier.fillMaxSize().safeDrawingPadding().imePadding()) {
    Box(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).heightIn(min = maxHeight), Alignment.Center) {
        Column(Modifier.widthIn(max = 420.dp + 56.dp).fillMaxWidth().padding(horizontal = 28.dp, vertical = 32.dp), Arrangement.spacedBy(28.dp), Alignment.CenterHorizontally, content)
    }
}

/** The icon as the iPhone has it, whatever shape this phone gives its own. */
@Composable
internal fun HarborMark(size: Dp, modifier: Modifier = Modifier) =
    Box(modifier.size(size).clip(RoundedCornerShape(size * 0.224f)).background(Brush.linearGradient(listOf(Color(0xFF1D2531), Color(0xFF0E131B)))), Alignment.Center) {
        Image(painterResource(R.mipmap.ic_launcher_foreground), null, Modifier.requiredSize(size * 1.5f))
    }

@Composable
internal fun GateHead(title: String, text: String? = null, symbol: String? = null) {
    Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(12.dp), Alignment.CenterHorizontally) {
        if (symbol != null) Symbol(symbol, Modifier.padding(bottom = 4.dp), 34.dp, Theme.inkMuted)
        else HarborMark(76.dp, Modifier.padding(bottom = 8.dp))
        Text(title, Modifier.semantics { heading() }, style = Type.title.bold, textAlign = TextAlign.Center)
        if (text != null) Text(text, color = Theme.inkMuted, style = Type.subheadline, textAlign = TextAlign.Center)
    }
}

/** A field to type in. */
@Composable
internal fun GateField(
    value: String, hint: String, modifier: Modifier = Modifier, secret: Boolean = false, kind: ContentType? = null,
    focus: FocusRequester? = null, next: ImeAction = ImeAction.Next, enter: () -> Unit = {}, change: (String) -> Unit,
) {
    val own = focus ?: remember { FocusRequester() }
    var typed by remember { mutableStateOf(TextFieldValue(value, TextRange(value.length))) }
    BasicTextField(
        typed.shapedAs(value), { typed = it; if (it.text != value) change(it.text) },
        modifier.fillMaxWidth().focusRequester(own).semantics { contentDescription = hint; if (kind != null) contentType = kind },
        textStyle = Type.body.copy(color = Theme.ink),
        keyboardOptions = KeyboardOptions(
            capitalization = KeyboardCapitalization.None, autoCorrectEnabled = false,
            keyboardType = if (secret) KeyboardType.Password else KeyboardType.Text, imeAction = next,
        ),
        keyboardActions = KeyboardActions { enter() }, singleLine = true, cursorBrush = SolidColor(Theme.ink),
        visualTransformation = if (secret) PasswordVisualTransformation() else VisualTransformation.None,
        decorationBox = { field ->
            Box(Modifier.fillMaxWidth().heightIn(min = 54.dp).background(Theme.elevated, RoundedCornerShape(16.dp)).padding(horizontal = 18.dp, vertical = 8.dp), Alignment.CenterStart) {
                if (value.isEmpty()) Text(hint, color = Theme.inkSubtle, style = Type.body)
                field()
            }
        },
    )
}

/** The caret stays behind the letter just typed when the text is shaped (a key's dashes): the next letter would land before it otherwise. */
internal fun TextFieldValue.shapedAs(value: String): TextFieldValue {
    if (text == value) return this
    var left = text.take(selection.end).count(Char::isLetterOrDigit)
    val at = if (selection.end == text.length) value.length else value.indexOfFirst { c -> if (left == 0) true else { if (c.isLetterOrDigit()) left--; false } }
    return TextFieldValue(value, TextRange(if (at < 0) value.length else at))
}

/** What went wrong, said aloud too. */
@Composable
internal fun GateWhy(text: String) =
    Text(text, Modifier.fillMaxWidth().semantics { liveRegion = LiveRegionMode.Assertive }, Theme.danger, style = Type.subheadline, textAlign = TextAlign.Center)

/** Words that act, in the page's quieter ink. */
@Composable
internal fun QuietWords(words: String, modifier: Modifier = Modifier, symbol: String? = null, enabled: Boolean = true, go: () -> Unit) =
    Row(
        modifier.clip(RoundedCornerShape(12.dp)).clickable(enabled, onClick = go).heightIn(min = 48.dp).padding(horizontal = 12.dp),
        Arrangement.spacedBy(8.dp), Alignment.CenterVertically,
    ) {
        if (symbol != null) Symbol(symbol, size = 20.dp, tint = Theme.inkMuted)
        Text(words, color = Theme.inkMuted, style = Type.body, textAlign = TextAlign.Center)
    }

/** A code to read off, or to copy. */
@Composable
internal fun GateCodeBox(code: String) = CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
    Box(Modifier.fillMaxWidth().background(Theme.elevated, RoundedCornerShape(16.dp)).padding(18.dp), Alignment.Center) {
        Text(code, style = Type.title3.semibold.copy(fontFamily = FontFamily.Monospace), textAlign = TextAlign.Center)
    }
}

/** Copies what no other app's preview may show, and takes it back after two minutes. */
@Composable
internal fun CopySecret(text: String) {
    val context = LocalContext.current
    // It is taken back also when this page is long gone.
    val scope = lastingScope()
    val front = LocalWindowInfo.current.isWindowFocused
    LaunchedEffect(front) { if (front) takeSecretBack(context) }
    var copied by remember { mutableStateOf(0) }
    LaunchedEffect(copied) { if (copied > 0) { delay(1_500); copied = 0 } }
    QuietWords(if (copied > 0) tr("Copied") else tr("Copy code"), symbol = if (copied > 0) "checkmark" else "doc.on.doc") {
        copySecret(context, text, scope)
        copied++
    }
}

internal fun copySecret(context: Context, text: String, scope: CoroutineScope) {
    val board = context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
    board.setPrimaryClip(ClipData.newPlainText(SECRET, text).apply { description.extras = PersistableBundle().apply { putBoolean(ClipDescription.EXTRA_IS_SENSITIVE, true) } })
    scope.launch { delay(SECRET_MS + 500); takeSecretBack(context) }
}

/** Only an app in front may look at the clipboard or empty it, so this is asked again whenever this one comes back there. */
internal fun takeSecretBack(context: Context) {
    val board = context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
    val clip = board.primaryClipDescription ?: return
    if (secretIsOver(clip.label, clip.timestamp, System.currentTimeMillis())) board.clearPrimaryClip()
}

/** Whether what is on the clipboard is a key of ours that has been there long enough. One from a later time is, too: the clock was set back. */
internal fun secretIsOver(label: CharSequence?, copied: Long, now: Long): Boolean = label?.toString() == SECRET && now - copied !in 0 until SECRET_MS
internal const val SECRET = "Harbor key"
internal const val SECRET_MS = 120_000L

/** Neither the list of open apps nor a screenshot shows what is on the page. */
@Composable
internal fun HiddenAway() {
    val window = LocalActivity.current?.window ?: return
    DisposableEffect(window) {
        if (hiding.take(window)) window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        onDispose { if (hiding.drop(window)) window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE) }
    }
}
private val hiding = Holders<Window>()

/** Who holds on to something: while one page fades out for the next, both do. */
internal class Holders<K : Any> {
    private val held = WeakHashMap<K, Int>()
    /** Whether this is the first to. */
    fun take(of: K): Boolean { val n = held[of] ?: 0; held[of] = n + 1; return n == 0 }
    /** Whether this was the last. */
    fun drop(of: K): Boolean { val n = (held[of] ?: return false) - 1; if (n > 0) held[of] = n else held.remove(of); return n <= 0 }
}
