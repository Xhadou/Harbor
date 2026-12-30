package app.harbor.phone.pages.start

import android.content.ClipData
import android.content.ClipDescription
import android.content.ClipboardManager
import android.content.Context
import android.os.PersistableBundle
import android.view.Window
import android.view.WindowManager
import androidx.activity.compose.BackHandler
import androidx.activity.compose.LocalActivity
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.shrinkVertically
import androidx.compose.animation.togetherWith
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
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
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
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.contentType
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.LinkAnnotation
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.TextLinkStyles
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.withLink
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import app.harbor.core.base.Words
import app.harbor.core.base.tr
import app.harbor.phone.R
import app.harbor.phone.base.LocalApp
import app.harbor.phone.base.Speech
import app.harbor.phone.base.lastingScope
import app.harbor.phone.look.InkSwitch
import app.harbor.phone.look.MainButton
import app.harbor.phone.look.MenuButton
import app.harbor.phone.look.MenuItem
import app.harbor.phone.look.Motion
import app.harbor.phone.look.Symbol
import app.harbor.phone.look.Text
import app.harbor.phone.look.Theme
import app.harbor.phone.look.Type
import app.harbor.phone.look.Working
import app.harbor.phone.look.bold
import app.harbor.phone.look.here
import app.harbor.phone.look.semibold
import app.harbor.phone.pages.title.quietly
import app.harbor.phone.pages.tv.TvWaits
import app.harbor.phone.pages.tv.hasCamera
import app.harbor.tv.AppModel
import app.harbor.tv.Vault
import java.util.WeakHashMap
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

private const val REPO = "https://github.com/Xhadou/Harbor"

/** Into Harbor: the account, and its recovery key when it is new. What opens its sign-ins comes after ([KeyStep]). */
@Composable
fun SignInPage(gate: Gate) {
    val spec = Motion.open.here<Float>()
    AnimatedContent(gate.code, Modifier.fillMaxSize(), { fadeIn(spec) togetherWith fadeOut(spec) }, label = "gate") { code ->
        GatePage { if (code == null) AccountForm(gate) else CodeStep(code, gate::saved) }
    }
}

// ------------------------------------------------------------ parts

/** In the middle of the screen, scrolled where it doesn't fit. */
@Composable
internal fun GatePage(content: @Composable ColumnScope.() -> Unit) = BoxWithConstraints(Modifier.fillMaxSize().safeDrawingPadding().imePadding()) {
    Box(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).heightIn(min = maxHeight), Alignment.Center) {
        Column(Modifier.widthIn(max = 420.dp + 56.dp).fillMaxWidth().padding(horizontal = 28.dp, vertical = 32.dp), Arrangement.spacedBy(28.dp), Alignment.CenterHorizontally, content)
    }
}

@Composable
internal fun GateHead(title: String, text: String? = null, symbol: String? = null) {
    Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(12.dp), Alignment.CenterHorizontally) {
        if (symbol != null) Symbol(symbol, Modifier.padding(bottom = 4.dp), 34.dp, Theme.inkMuted)
        else {
            // The icon as the iPhone has it, whatever shape this phone gives its own.
            Box(Modifier.padding(bottom = 8.dp).size(76.dp).clip(RoundedCornerShape(17.dp)).background(Brush.linearGradient(listOf(Color(0xFF1D2531), Color(0xFF0E131B)))), Alignment.Center) {
                Image(painterResource(R.mipmap.ic_launcher_foreground), null, Modifier.requiredSize(114.dp))
            }
        }
        Text(title, Modifier.semantics { heading() }, style = Type.title.bold, textAlign = TextAlign.Center)
        if (text != null) Text(text, color = Theme.inkMuted, style = Type.subheadline, textAlign = TextAlign.Center)
    }
}

/** A field to type in, with what is wrong with it under it. */
@Composable
internal fun GateField(
    value: String, hint: String, modifier: Modifier = Modifier, wrong: String? = null, secret: Boolean = false, code: Boolean = false,
    kind: ContentType? = null, focus: FocusRequester? = null, next: ImeAction = ImeAction.Next, enter: () -> Unit = {}, change: (String) -> Unit,
) {
    Column(modifier.fillMaxWidth(), Arrangement.spacedBy(6.dp)) {
        val own = focus ?: remember { FocusRequester() }
        // Codes and passwords run from the left in every language.
        val side = if (code) LayoutDirection.Ltr else LocalLayoutDirection.current
        var typed by remember { mutableStateOf(TextFieldValue(value, TextRange(value.length))) }
        CompositionLocalProvider(LocalLayoutDirection provides side) {
            BasicTextField(
                typed.shapedAs(value), { typed = it; if (it.text != value) change(it.text) },
                Modifier.fillMaxWidth().focusRequester(own).semantics { contentDescription = hint; if (kind != null) contentType = kind },
                textStyle = Type.body.copy(color = Theme.ink, fontFamily = if (code && value.isNotEmpty()) FontFamily.Monospace else Type.body.fontFamily),
                keyboardOptions = KeyboardOptions(
                    capitalization = if (code) KeyboardCapitalization.Characters else KeyboardCapitalization.None, autoCorrectEnabled = false,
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
        val spec = Motion.quick.here<Float>()
        AnimatedVisibility(wrong != null, enter = fadeIn(spec), exit = fadeOut(spec)) { Text(wrong.orEmpty(), Modifier.padding(horizontal = 18.dp), Theme.danger, style = Type.footnote) }
    }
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

// ------------------------------------------------------------ the account

@Composable
private fun AccountForm(gate: Gate) {
    val focus = LocalFocusManager.current
    val keyField = remember { FocusRequester() }; val word = remember { FocusRequester() }; val again = remember { FocusRequester() }
    val creating = gate.form == Gate.Form.Create
    val resets = gate.form == Gate.Form.Reset
    fun go() { if (gate.ready) { focus.clearFocus(); gate.send() } }
    // The key is typed in the clear.
    if (resets) HiddenAway()
    BackHandler(gate.form == Gate.Form.Reset) { gate.turn(Gate.Form.SignIn) }

    val tvs = LocalApp.current?.tvs
    val quick = Motion.quick.here<Float>()
    val waits = tvs?.waitsForSignIn == true

    GateHead(
        when {
            resets -> tr("Reset your password")
            creating -> tr("Create your Harbor account")
            gate.ended -> tr("You've been signed out.")
            else -> tr("Sign in to Harbor")
        },
        when {
            resets -> tr("Enter your username and the recovery key you saved. We'll set a new password and sign you in.")
            creating -> tr("Keep your settings and profiles in sync across your devices.")
            gate.ended -> tr("Nothing on this device is syncing. Sign in again and it carries on.")
            else -> tr("Sign in to pick up where you left off.")
        },
    )
    Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(12.dp)) {
        AnimatedVisibility(waits, enter = fadeIn(quick) + expandVertically(Motion.quick.here()), exit = fadeOut(quick) + shrinkVertically(Motion.quick.here())) { TvWaits(Modifier.padding(bottom = 16.dp)) }
        GateField(
            gate.username, tr("Username"), wrong = nameRule.takeIf { creating && gate.name.isNotEmpty() && !gate.nameIsRight }, kind = if (creating) ContentType.NewUsername else ContentType.Username,
            enter = { (if (resets) keyField else word).requestFocus() },
        ) { gate.username = it; gate.hush() }
        if (resets) GateField(gate.key, tr("Recovery key"), code = true, focus = keyField, enter = { word.requestFocus() }, change = gate::typeKey)
        GateField(
            gate.password, if (resets) tr("New password") else tr("Password"), secret = true, kind = if (creating || resets) ContentType.NewPassword else ContentType.Password, focus = word,
            next = if (creating || resets) ImeAction.Next else ImeAction.Go, enter = { if (creating || resets) again.requestFocus() else go() },
        ) { gate.password = it; gate.hush() }
        if (creating || resets) GateField(
            gate.again, tr("Re-enter password"), wrong = tr("Passwords don't match.").takeIf { gate.differs }, secret = true, kind = ContentType.NewPassword, focus = again, next = ImeAction.Go, enter = ::go,
        ) { gate.again = it; gate.hush() }
        said(gate.note)?.let { GateWhy(it) }
        if (creating) Small(agreed())
        if (resets) Small(AnnotatedString(tr("The 20-character key from when you created your account. Paste it or type each block.")))
        MainButton(if (resets) tr("Reset password") else if (creating) tr("Create account") else tr("Sign in"), Modifier.padding(top = 8.dp), busy = gate.busy, enabled = gate.ready, go = ::go)
    }
    Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(4.dp), Alignment.CenterHorizontally) {
        if (gate.form == Gate.Form.SignIn) QuietWords(tr("Forgot password?")) { focus.clearFocus(); gate.turn(Gate.Form.Reset) }
        QuietWords(if (gate.form == Gate.Form.SignIn) tr("Create account") else tr("Sign in")) { focus.clearFocus(); gate.turn(if (gate.form == Gate.Form.SignIn) Gate.Form.Create else Gate.Form.SignIn) }
        if (tvs != null && !resets && LocalContext.current.hasCamera()) AnimatedVisibility(!waits, enter = fadeIn(quick) + expandVertically(Motion.quick.here()), exit = fadeOut(quick) + shrinkVertically(Motion.quick.here())) {
            QuietWords(tr("Set up a TV"), symbol = "tv") { focus.clearFocus(); tvs.scan() }
        }
        val here = Words.current.language
        MenuButton({ Words.languages.map { l -> MenuItem.Deed(l.nativeLabel, on = l.code == here) { Speech.speak(l.code) } } }, tr("Display language")) {
            Row(Modifier.heightIn(min = 48.dp).padding(horizontal = 12.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
                Symbol("globe", size = 20.dp, tint = Theme.inkMuted)
                Text(Words.languages.firstOrNull { it.code == here }?.nativeLabel.orEmpty(), color = Theme.inkMuted, style = Type.body)
            }
        }
    }
}

@Composable
private fun Small(text: AnnotatedString) = Text(text, Modifier.fillMaxWidth().padding(horizontal = 6.dp, vertical = 4.dp), Theme.inkSubtle, style = Type.footnote, textAlign = TextAlign.Center)

/** What making an account comes with, and agrees to. */
private fun agreed(): AnnotatedString = buildAnnotatedString {
    append(tr("At least 8 characters")); append(". ")
    val pages = mapOf("{terms}" to (tr("Terms of Use") to "$REPO/blob/HEAD/TERMS.md"), "{privacy}" to (tr("Privacy Policy") to "$REPO/blob/HEAD/PRIVACY.md"))
    var rest = tr("By creating an account you agree to the {terms} and the {privacy}.", "terms" to "{terms}", "privacy" to "{privacy}")
    while (true) {
        val (mark, at) = pages.keys.map { it to rest.indexOf(it) }.filter { it.second >= 0 }.minByOrNull { it.second } ?: break
        append(rest.take(at))
        val (name, address) = pages.getValue(mark)
        withLink(LinkAnnotation.Url(address, TextLinkStyles(SpanStyle(Theme.inkMuted, textDecoration = TextDecoration.Underline)))) { append(name) }
        rest = rest.drop(at + mark.length)
    }
    append(rest)
}

// ------------------------------------------------------------ after the account

/** The recovery key, shown this once: on only when it is said to be saved. */
@Composable
private fun CodeStep(code: String, done: () -> Unit) {
    HiddenAway()
    var saved by rememberSaveable { mutableStateOf(false) }
    // There is an account by now, and leaving here would lose its key.
    BackHandler { }
    GateHead(tr("Save your recovery code"), tr("This is the only time you'll see it. If you ever forget your password, this code is the only way back into your account. Store it somewhere safe."), "key.fill")
    // An account whose key didn't come has none to save.
    if (code.isNotEmpty()) Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(8.dp), Alignment.CenterHorizontally) { GateCodeBox(code); CopySecret(code) }
    Row(Modifier.fillMaxWidth().clickable { saved = !saved }.heightIn(min = 48.dp), Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
        Text(tr("I've saved my recovery code somewhere safe."), Modifier.weight(1f), style = Type.subheadline)
        InkSwitch(saved) { saved = it }
    }
    MainButton(tr("Continue"), enabled = saved || code.isEmpty(), go = done)
}

/** After a sign-in where this phone doesn't have the account's key yet: without it the sealed sign-ins stay shut. `leave`: from Settings, away without it. */
@Composable
fun KeyStep(app: AppModel, skips: Boolean = true, leave: (() -> Unit)? = null, done: () -> Unit) {
    var at by rememberSaveable { mutableStateOf("ask") }
    var note by remember { mutableStateOf<String?>(null) }
    var code by remember { mutableStateOf<String?>(null) }
    var typed by remember { mutableStateOf("") }
    val scope = rememberCoroutineScope()
    fun turn(to: String, why: String? = null) { at = to; note = why; code = null; typed = "" }
    fun unlock() {
        if (typed.isEmpty()) return
        note = null
        if (app.vault.unlockWithRecovery(typed)) { app.vaultUnlocked(); done() } else note = tr("That recovery key didn't work.")
    }
    BackHandler { if (at != "ask") turn("ask") else if (skips) done() else leave?.invoke() }

    LaunchedEffect(at) {
        if (at != "linking") return@LaunchedEffect
        val shown = quietly { app.vault.requestLink(app.host.deviceName) } ?: return@LaunchedEffect turn("ask", tr("Couldn't reach Harbor. Check your connection and try again."))
        code = shown.chunked(4).joinToString("-")
        val until = System.currentTimeMillis() + Vault.CODE_LIFETIME_MS
        while (System.currentTimeMillis() < until) {
            delay(2_000)
            if (quietly { app.vault.checkLink() } == true) { app.vaultUnlocked(); done(); return@LaunchedEffect }
        }
        turn("ask")
    }
    // Left or run out: no device can answer it later.
    DisposableEffect(at) { val asked = at == "linking"; onDispose { if (asked) app.cancelVaultLink() } }

    val spec = Motion.quick.here<Float>()
    AnimatedContent(at, Modifier.fillMaxSize(), { fadeIn(spec) togetherWith fadeOut(spec) }, label = "key") { step ->
        GatePage {
            when (step) {
                "linking" -> {
                    GateHead(tr("Approve from another device"), tr("On a device that has your sign-ins, open Settings › Harbor account › Add a device and type this code:"), "iphone.and.arrow.forward")
                    code?.let { GateCodeBox(it) }
                    Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) { Working(); Text(tr("Waiting for your other device…"), color = Theme.inkMuted, style = Type.subheadline) }
                    QuietWords(tr("common.cancel")) { turn("ask") }
                }
                "typing" -> {
                    HiddenAway()
                    val field = remember { FocusRequester() }
                    LaunchedEffect(Unit) { field.requestFocus() }
                    GateHead(tr("Use recovery key"), tr("The 20-character key from when you created your account. Paste it or type each block."), "key.fill")
                    Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(12.dp), Alignment.CenterHorizontally) {
                        GateField(typed, tr("Recovery key"), code = true, focus = field, next = ImeAction.Go, enter = ::unlock) { typed = it; note = null }
                        note?.let { GateWhy(it) }
                        MainButton(tr("Confirm"), enabled = typed.isNotEmpty(), go = ::unlock)
                        QuietWords(tr("common.cancel")) { turn("ask") }
                    }
                }
                else -> {
                    GateHead(tr("This device needs your key"), tr("Approve it from a device that already has your sign-ins, or use your recovery key."), "key.fill")
                    note?.let { GateWhy(it) }
                    Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(8.dp), Alignment.CenterHorizontally) {
                        MainButton(tr("Approve from another device")) { scope.launch { turn("linking") } }
                        QuietWords(tr("Use recovery key")) { turn("typing") }
                        if (skips) QuietWords(tr("Not now"), go = done) else if (leave != null) QuietWords(tr("common.cancel"), go = leave)
                    }
                }
            }
        }
    }
}
