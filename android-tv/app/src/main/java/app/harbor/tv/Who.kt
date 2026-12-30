package app.harbor.tv

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.material.icons.automirrored.outlined.Backspace
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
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
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import androidx.tv.material3.ExperimentalTvMaterial3Api
import androidx.tv.material3.Text
import coil.compose.AsyncImage
import kotlinx.coroutines.launch

internal fun parseColor(hex: String): Color = runCatching { Color(android.graphics.Color.parseColor(hex)) }.getOrDefault(Color(0xFF888888))

/**
 * A profile, as tvOS's profile picker draws them: the picture in a circle that lifts toward you
 * when focused, with a soft shadow (a light ring on Lite), the others resting a little dimmer.
 */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun ProfileTile(p: TvProfile, locked: Boolean, modifier: Modifier = Modifier, onFocus: () -> Unit, onClick: () -> Unit) {
    var focused by remember { mutableStateOf(false) }
    val fx = LocalFx.current
    val lift by animateFloatAsState(if (focused) 1f else 0f, tween(fx.liftMs + 40, easing = Settle), label = "tile")
    val rest by animateFloatAsState(if (focused) 1f else 0.62f, tween(fx.liftMs + 40), label = "tileRest")
    val context = LocalContext.current
    val size = 136.dp
    val px = with(LocalDensity.current) { (size.toPx() * 1.12f).toInt() }
    // The picture is rounded as a bitmap, not clipped at draw time, which the weak GPUs cannot afford.
    val request = remember(p.avatarUri, px) {
        coil.request.ImageRequest.Builder(context).data(p.avatarUri).size(px, px)
            .transformations(coil.transform.CircleCropTransformation()).allowHardware(true).build()
    }
    Column(
        modifier.width(176.dp)
            .onFocusChanged { focused = it.isFocused; if (it.isFocused) onFocus() }
            .clickable(interactionSource = null, indication = null, onClick = onClick),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Box(
            Modifier.size(size)
                .graphicsLayer { val s = 1f + 0.12f * lift; scaleX = s; scaleY = s }
                .focusShadow(round = true) { lift },
        ) {
            if (p.avatarUri != null) AsyncImage(request, p.name, Modifier.fillMaxSize(), contentScale = ContentScale.Crop, alpha = rest)
            else Box(Modifier.fillMaxSize().background(parseColor(p.color).copy(alpha = rest), CircleShape), contentAlignment = Alignment.Center) {
                Text(p.name.take(1).uppercase(), style = H.display)
            }
            if (locked) Box(Modifier.align(Alignment.BottomEnd).size(34.dp).background(H.light, CircleShape), contentAlignment = Alignment.Center) {
                Text("PIN", style = H.label.copy(color = H.onLight, fontSize = 10.sp_()))
            }
        }
        Spacer(Modifier.height(22.dp))
        Text(p.name, style = H.label.copy(color = if (focused) H.text else H.dim, fontSize = 18.sp_()), maxLines = 1)
    }
}

@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
fun WhoScreen(model: AppModel) {
    val first = remember { FocusRequester() }
    var pointed by remember { mutableStateOf<TvProfile?>(null) }
    LaunchedEffect(model.profiles.isNotEmpty()) {
        repeat(20) { if (runCatching { first.requestFocus() }.isSuccess) return@LaunchedEffect; kotlinx.coroutines.delay(60) }
    }
    val fx = LocalFx.current
    // The room takes the colour of the profile in focus: a wide soft glow behind the pictures,
    // one gradient drawn once per change, as tvOS lights its profile picker from the picture.
    val glow by androidx.compose.animation.animateColorAsState(
        pointed?.let { parseColor(it.color) } ?: model.profiles.firstOrNull()?.let { parseColor(it.color) } ?: H.bg,
        tween(fx.stageFadeMs * 2), label = "whoGlow",
    )
    ProfileGlow(glow)
    Text(
        "Harbor", style = H.headline.copy(color = H.text.copy(alpha = 0.55f), fontWeight = androidx.compose.ui.text.font.FontWeight.Bold),
        modifier = Modifier.padding(start = PageEdge, top = 36.dp).arrive(Unit, 0),
    )
    // Under the profiles there is room for one notice, and only with the page drawn closer together:
    // the title would leave the top edge otherwise. The update waits on Home while another one shows.
    val strip = vaultStripShows(model)
    val updateHere = !strip || model.profiles.isEmpty()
    val notice = strip || (model.update != null && !model.updateLeaving)
    val close by animateFloatAsState(if (notice && model.profiles.isNotEmpty()) 1f else 0f, tween(260), label = "whoClose")
    Column(Modifier.fillMaxSize().padding(horizontal = 96.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
        Text("Who's watching?", style = H.display.copy(fontSize = 40.sp_()), modifier = Modifier.arrive(Unit, 0))
        Spacer(Modifier.height((56 - 24 * close).dp))
        if (model.profiles.isEmpty()) {
            Text(if (model.rosterLoading) "Getting your profiles…" else "Harbor has no profiles for this account yet.", style = H.body)
            Spacer(Modifier.height(20.dp))
            FocusButton("Try again", Modifier.focusRequester(first)) { model.refreshRoster() }
            // An account made on a TV whose first profile didn't get through: one press makes it.
            if (model.harbor.signedIn && !model.rosterLoading) {
                Spacer(Modifier.height(12.dp))
                FocusButton(if (model.accountEdits.working) "Making your profile…" else "Make my profile", Modifier) { model.accountEdits.firstProfile() }
                SignInError(model.accountEdits.note)
                Spacer(Modifier.height(12.dp))
                SignOutButton(model)
            }
        } else {
            Row(horizontalArrangement = Arrangement.spacedBy(36.dp)) {
                model.profiles.forEachIndexed { i, p ->
                    Box(Modifier.arrive(Unit, 2 + i, rise = 28.dp)) {
                        ProfileTile(p, model.pins.has(p.syncId), if (i == 0) Modifier.focusRequester(first) else Modifier, { pointed = p }) { model.choose(p) }
                    }
                }
            }
            Spacer(Modifier.height((64 - 32 * close).dp))
            // Held on a child's profile, nothing here may take a lock off or sign the TV out.
            if (model.heldBy() == null) Row(Modifier.arrive(Unit, 3 + model.profiles.size), horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                val target = pointed ?: model.profiles.first()
                val hasPin = model.pins.has(target.syncId)
                PillButton(if (hasPin) "Remove ${target.name}'s PIN" else "Set a PIN for ${target.name}", null, primary = false, Modifier) {
                    if (hasPin) model.removePin(target) else model.push(Screen.Pin(target, PinAsk.Set))
                }
                // A second press, as in Settings: one stray press shouldn't undo the sign-in.
                var armed by remember { mutableStateOf(false) }
                LaunchedEffect(armed) { if (armed) { kotlinx.coroutines.delay(4_000); armed = false } }
                PillButton(if (armed) "Press again to sign out" else "Sign out of Harbor", null, primary = false, Modifier) { if (armed) model.signOutHarbor() else armed = true }
            }
        }
        VaultStrip(model, Modifier.padding(top = 24.dp))
        if (updateHere) UpdateCard(model, { runCatching { first.requestFocus() } }, Modifier.padding(top = 24.dp))
    }
}

@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
fun PinScreen(model: AppModel, s: Screen.Pin) {
    var entry by remember { mutableStateOf("") }
    var firstEntry by remember { mutableStateOf<String?>(null) }
    var message by remember { mutableStateOf<String?>(null) }
    var wrong by remember { mutableStateOf(0) }
    val then = when (val ask = s.ask) { is PinAsk.Own -> ask.then; is PinAsk.Parent -> ask.then; PinAsk.Set -> null }
    fun waiting() = if (then == null) 0L else model.pinGuard.waitMs(s.profile.syncId, parent = s.ask is PinAsk.Parent)
    // Too many wrong ones: the keys rest until the wait is over, which is said and counted down.
    var wait by remember { mutableStateOf(waiting()) }
    LaunchedEffect(wait > 0) { while (wait > 0) { kotlinx.coroutines.delay(500); wait = waiting() }; message = null }
    val start = remember { FocusRequester() }

    fun press(d: String) {
        if (entry.length >= 4 || wait > 0) return
        entry += d
        message = null
        if (entry.length < 4) return
        val pin = entry
        entry = ""
        if (then != null) {
            if (model.pinRight(s, pin)) { model.back(); then() }
            else { message = "That PIN is not right"; wait = waiting(); wrong++ }
        } else if (firstEntry == null) firstEntry = pin
        else if (firstEntry == pin) { model.setPin(s.profile, pin); model.back() }
        else { firstEntry = null; message = "The two PINs did not match. Start again."; wrong++ }
    }

    var forgot by remember { mutableStateOf(false) }
    if (then != null && forgot) return ForgotPin(model, s, onBack = { forgot = false }) { model.back(); then() }

    val fx = LocalFx.current
    // A wrong PIN shakes the dots, as tvOS's passcode field does; nothing else moves.
    val shake = remember { androidx.compose.animation.core.Animatable(0f) }
    LaunchedEffect(wrong) {
        if (wrong == 0) return@LaunchedEffect
        listOf(14f, -12f, 9f, -6f, 3f, 0f).forEach { shake.animateTo(it, tween(55)) }
    }
    LaunchedEffect(Unit) { runCatching { start.requestFocus() } }
    ProfileGlow(parseColor(s.profile.color))
    // Only the account's password can vouch for someone, so without an account there is nothing to offer.
    val canForget = then != null && model.harbor.username != null
    Column(Modifier.fillMaxSize(), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
        // The row for a forgotten PIN takes its room from the rest, or the page would reach the screen's edges.
        ProfileFace(s.profile, if (canForget) 52.dp else 64.dp, Modifier.arrive(Unit, 0))
        Spacer(Modifier.height(if (canForget) 10.dp else 14.dp))
        Text(
            when {
                s.ask is PinAsk.Parent -> "A grown-up: enter the parent PIN"
                then != null -> "Enter ${s.profile.name}'s PIN"
                firstEntry == null -> "Choose a PIN for ${s.profile.name}"
                else -> "Enter it once more"
            },
            style = H.title.copy(fontSize = 26.sp_()), modifier = Modifier.arrive(Unit, 1),
        )
        Spacer(Modifier.height(if (canForget) 14.dp else 22.dp))
        Row(Modifier.graphicsLayer { translationX = shake.value.dp.toPx() }, horizontalArrangement = Arrangement.spacedBy(16.dp)) {
            repeat(4) { i ->
                // A dot pops as it fills.
                val on = i < entry.length
                val pop by animateFloatAsState(if (on) 1f else 0f, androidx.compose.animation.core.spring(dampingRatio = 0.45f, stiffness = 700f), label = "pinDot")
                Box(Modifier.size(16.dp), contentAlignment = Alignment.Center) {
                    Box(Modifier.size(16.dp).border(2.dp, H.text.copy(alpha = 0.5f), CircleShape))
                    Box(Modifier.size(16.dp).graphicsLayer { scaleX = pop; scaleY = pop }.background(H.light, CircleShape))
                }
            }
        }
        Spacer(Modifier.height(10.dp))
        Text(if (wait > 0) "Too many tries. Try again in ${waitText(wait)}" else message.orEmpty(), style = H.body.copy(color = Color(0xFFFF8A80)), modifier = Modifier.height(24.dp))
        Spacer(Modifier.height(8.dp))
        Column(Modifier.arrive(Unit, 2), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            listOf(listOf("1", "2", "3"), listOf("4", "5", "6"), listOf("7", "8", "9")).forEach { row ->
                Row(horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                    row.forEach { d -> PinKey(d, if (d == "5") Modifier.focusRequester(start) else Modifier) { press(d) } }
                }
            }
            Row(horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                PinKey("Cancel", Modifier, small = true) { model.back() }
                PinKey("0", Modifier) { press("0") }
                PinKey("Delete", Modifier, icon = androidx.compose.material.icons.Icons.AutoMirrored.Outlined.Backspace) { entry = entry.dropLast(1) }
            }
        }
        if (canForget) {
            Spacer(Modifier.height(10.dp))
            PillButton("Forgot PIN?", null, primary = false, Modifier.arrive(Unit, 3)) { entry = ""; message = null; forgot = true }
        }
    }
}

/** In place of the keys: the Harbor password, which takes a PIN nobody remembers off on every device. */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun ForgotPin(model: AppModel, s: Screen.Pin, onBack: () -> Unit, onOff: () -> Unit) {
    var pass by remember { mutableStateOf("") }
    var show by remember { mutableStateOf(false) }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    val scope = androidx.compose.runtime.rememberCoroutineScope()
    val first = remember { FocusRequester() }
    LaunchedEffect(Unit) { runCatching { first.requestFocus() } }
    // Back returns to the keys, not to what the PIN stands in front of.
    androidx.activity.compose.BackHandler(onBack = onBack)
    SignInPage(
        "Forgot PIN?",
        "Type the Harbor password for ${model.harbor.username}. It takes " +
            (if (s.ask is PinAsk.Parent) "the parent PIN" else "${s.profile.name}'s PIN") + " off on all your devices.",
        model, first,
    ) {
        Field("Harbor password", pass, !show, ImeAction.Done, Modifier.focusRequester(first)) { pass = it; error = null }
        SignInError(error)
        FocusButton(if (busy) "Checking…" else "Take the PIN off", Modifier.fillMaxWidth(), primary = true) {
            if (busy || pass.isEmpty()) return@FocusButton
            busy = true
            error = null
            // Going back meanwhile ends it: whoever left changed their mind about going in.
            scope.launch {
                error = model.forgetPin(s, pass)
                busy = false
                if (error == null) onOff()
            }
        }
        FocusButton(if (show) "Hide password" else "Show password", Modifier.fillMaxWidth()) { show = !show }
        FocusButton("Back to the PIN", Modifier.fillMaxWidth(), onClick = onBack)
    }
}

/** The day's watching is used up: the Mac's lock, with its two ways on. */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
fun TimeUpScreen(model: AppModel) {
    val p = model.active ?: return
    val held = model.heldBy()
    val first = remember { FocusRequester() }
    LaunchedEffect(Unit) { repeat(20) { if (runCatching { first.requestFocus() }.isSuccess) return@LaunchedEffect; kotlinx.coroutines.delay(60) } }
    ProfileGlow(parseColor(p.color))
    Column(Modifier.fillMaxSize().padding(horizontal = 160.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
        ProfileFace(p, 96.dp, Modifier.arrive(Unit, 0))
        Spacer(Modifier.height(22.dp))
        Text("Time's up!", style = H.display.copy(fontSize = 44.sp_()), modifier = Modifier.arrive(Unit, 1))
        Spacer(Modifier.height(12.dp))
        Text(
            "Thanks for watching with Harbor. " + if (held != null) "A grown-up can enter the parent PIN to keep watching." else "Ask a grown-up to switch profiles.",
            style = H.body.copy(textAlign = androidx.compose.ui.text.style.TextAlign.Center), modifier = Modifier.arrive(Unit, 2),
        )
        Spacer(Modifier.height(34.dp))
        Row(Modifier.arrive(Unit, 3), horizontalArrangement = Arrangement.spacedBy(14.dp)) {
            if (held != null) PillButton("Parent PIN", null, primary = true, Modifier.focusRequester(first)) { model.askToKeepWatching(held) }
            PillButton("Switch profile", null, primary = held == null, if (held == null) Modifier.focusRequester(first) else Modifier) { model.switchProfile() }
        }
    }
}

/**
 * A wide soft glow in a profile's colour behind the middle of the screen: one radial gradient,
 * drawn again only when the colour changes.
 */
@Composable
internal fun ProfileGlow(glow: Color) {
    Box(
        Modifier.fillMaxSize().drawBehind {
            drawRect(Brush.radialGradient(
                0f to glow.copy(alpha = 0.30f), 0.55f to glow.copy(alpha = 0.08f), 1f to Color.Transparent,
                center = androidx.compose.ui.geometry.Offset(size.width / 2, size.height * 0.5f), radius = size.width * 0.55f,
            ))
        },
    )
}

/** A key of the PIN pad: a round glass key that fills white and lifts, with its shadow, with the focus. */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun PinKey(label: String, modifier: Modifier, small: Boolean = false, icon: androidx.compose.ui.graphics.vector.ImageVector? = null, onClick: () -> Unit) {
    var focused by remember { mutableStateOf(false) }
    val fx = LocalFx.current
    val fill = androidx.compose.animation.animateColorAsState(if (focused) H.light else H.glass, tween(fx.liftMs), label = "pinFill")
    Box(
        modifier.size(54.dp)
            // The same lift and shadow as every control; a round key grows a little further.
            .controlLift(focused, round = true, by = 1f)
            .roundFill(fill)
            .onFocusChanged { focused = it.isFocused }
            .clickable(interactionSource = null, indication = null, onClick = onClick),
        contentAlignment = Alignment.Center,
    ) {
        val ink = if (focused) H.onLight else H.text
        if (icon != null) androidx.compose.foundation.Image(icon, label, Modifier.size(22.dp), colorFilter = androidx.compose.ui.graphics.ColorFilter.tint(ink))
        else Text(label, style = H.label.copy(color = ink, fontSize = if (small) 13.sp_() else 21.sp_()))
    }
}

/** A profile's picture in a circle, or its initial on its colour. */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
internal fun ProfileFace(p: TvProfile, size: androidx.compose.ui.unit.Dp, modifier: Modifier = Modifier) {
    val context = LocalContext.current
    val px = with(LocalDensity.current) { size.toPx().toInt() }
    val request = remember(p.avatarUri, px) {
        coil.request.ImageRequest.Builder(context).data(p.avatarUri).size(px, px)
            .transformations(coil.transform.CircleCropTransformation()).allowHardware(true).build()
    }
    Box(modifier.size(size), contentAlignment = Alignment.Center) {
        if (p.avatarUri != null) AsyncImage(request, p.name, Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
        else Box(Modifier.fillMaxSize().background(parseColor(p.color), CircleShape), contentAlignment = Alignment.Center) {
            Text(p.name.take(1).uppercase(), style = H.title)
        }
    }
}

/** The sign-in screen's pages. */
private enum class SignIn { Phone, Remote, Create, Created }

/**
 * Signing in to Harbor: with a phone, or with the remote on a form, which is there at once when the
 * service has no code to give. Or making an account here; a new account's recovery key once it is made.
 */
@Composable
fun HarborLoginScreen(model: AppModel) {
    val edits = model.accountEdits
    var creating by remember { mutableStateOf(false) }
    var typing by remember { mutableStateOf(false) }
    // The form was asked for, so Back leads to the code. One that is there for want of a code has none behind it.
    var chosen by remember { mutableStateOf(false) }
    val page = when { edits.recovery != null -> SignIn.Created; creating -> SignIn.Create; typing -> SignIn.Remote; else -> SignIn.Phone }

    val working = when {
        edits.working -> "Making your account…"
        model.busy || model.screen != Screen.HarborLogin -> "Signing in…"
        else -> null
    }
    val ask = remember { SetupAsk("Set up your TV", "Signs this TV in to your Harbor account.", model.host.deviceName) }
    var tries by remember { mutableStateOf(0) }
    // Read only while the code is on screen: an answer never lands on a form someone is typing in.
    val line = phoneLine(model, ask.takeIf { page == SignIn.Phone && working == null }, tries, CODE_PATIENCE_MS, inFront = true) { model.setUpFromPhone(it); tries++ }
    // After standby a TV is often back before its network is: where a code was shown, a few more tries.
    var spare by remember { mutableStateOf(0) }
    LaunchedEffect(line.session) { if (line.session != null) spare = 3 }
    LaunchedEffect(line, line.unreachable) {
        if (!line.unreachable) return@LaunchedEffect
        if (spare > 0) { spare--; kotlinx.coroutines.delay(3_000); line.retry(); return@LaunchedEffect }
        if (chosen && model.error == null) model.error = "Couldn't get a code for your phone. Check the connection, or sign in here."
        chosen = false
        typing = true
    }

    // Kept as it was while someone is signed in: the reason goes with the first step of it, and the page would jump.
    val note = remember { arrayOf(signInNote(model)) }.also { if (working == null) it[0] = signInNote(model) }[0]

    // Back in the app, the service may be within reach again.
    LifecycleEventEffect(Lifecycle.Event.ON_START) { if (typing && !chosen) { model.error = null; typing = false } }

    fun toPhone() { model.error = null; chosen = true; typing = false }
    // From the recovery key, on to the new account's profiles.
    androidx.activity.compose.BackHandler(enabled = page == SignIn.Create || page == SignIn.Created || (page == SignIn.Remote && chosen)) {
        when (page) { SignIn.Created -> edits.finishSignup(); SignIn.Create -> creating = false; else -> toPhone() }
    }
    fun create() { model.error = null; edits.note = null; creating = true }
    SoftSwap(page) { p ->
        when (p) {
            SignIn.Phone -> PhoneSignIn(model, line.session, working, note, onType = { model.error = null; chosen = true; typing = true }, onCreate = ::create)
            SignIn.Remote -> HarborSignIn(model, note, onPhone = ::toPhone, onCreate = ::create)
            SignIn.Create -> HarborSignUp(model) { edits.note = null; creating = false }
            SignIn.Created -> HarborSignedUp(model, edits.recovery.orEmpty())
        }
    }
}

/**
 * How long a code may take before the form is there instead. The request has its own, shorter limit
 * (PhoneHandover.kt); this is for what that can't stop, a name server that doesn't answer, with room
 * for a slow TV to work the code out.
 */
private const val CODE_PATIENCE_MS = 20_000L

/** Why this TV asks for a sign-in, where there is more to say than that it needs one. */
private fun signInNote(model: AppModel): String? = when {
    model.harborEnded && model.harbor.signedIn -> "Harbor signed this TV out. Sign in again to go on."
    model.bringsAlong -> "Harbor now needs an account. What is on this TV moves into it."
    else -> null
}

@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun HarborSignIn(model: AppModel, note: String?, onPhone: () -> Unit, onCreate: () -> Unit) {
    // Signed out by Harbor, it is the same account coming back: its name is already in.
    val again = model.harborEnded && model.harbor.signedIn
    var user by remember { mutableStateOf(if (again) model.harbor.username.orEmpty() else "") }
    var pass by remember { mutableStateOf("") }
    var show by remember { mutableStateOf(false) }
    val first = remember { FocusRequester() }
    LaunchedEffect(Unit) { runCatching { first.requestFocus() } }
    SignInPage(
        "Your Harbor account",
        note ?: "Sign in with your Harbor username and password.",
        model, first,
    ) {
        // With the name already in, only the password is left to type.
        Field("Username", user, false, ImeAction.Next, if (again) Modifier else Modifier.focusRequester(first)) { user = it }
        Field("Password", pass, !show, ImeAction.Done, if (again) Modifier.focusRequester(first) else Modifier) { pass = it }
        SignInError(model.error)
        FocusButton(if (model.busy) "Signing in…" else "Sign in", Modifier.fillMaxWidth(), primary = true) { model.signInHarbor(user, pass) }
        Row(horizontalArrangement = Arrangement.spacedBy(14.dp)) {
            FocusButton(if (show) "Hide password" else "Show password", Modifier.weight(1f)) { show = !show }
            FocusButton("Use your phone", Modifier.weight(1f), onClick = onPhone)
        }
        FocusButton("Create a Harbor account", Modifier.fillMaxWidth(), onClick = onCreate)
    }
}

@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun HarborSignUp(model: AppModel, onSignIn: () -> Unit) {
    val edits = model.accountEdits
    var user by remember { mutableStateOf(edits.lastUsername) }
    var pass by remember { mutableStateOf("") }
    var again by remember { mutableStateOf("") }
    var show by remember { mutableStateOf(false) }
    val first = remember { FocusRequester() }
    LaunchedEffect(Unit) { runCatching { first.requestFocus() } }
    SignInPage("Create a Harbor account", "By creating one you agree to the Terms of Use and Privacy Policy at github.com/Xhadou/Harbor.", model, first) {
        Field("Username", user, false, ImeAction.Next, Modifier.focusRequester(first)) { user = it }
        Field("Password, at least 8 characters", pass, !show, ImeAction.Next, Modifier) { pass = it }
        Field("Password again", again, !show, ImeAction.Done, Modifier) { again = it }
        SignInError(edits.note)
        FocusButton(if (edits.working) "Making your account…" else "Create account", Modifier.fillMaxWidth(), primary = true) { edits.createAccount(user, pass, again) }
        FocusButton(if (show) "Hide passwords" else "Show passwords", Modifier.fillMaxWidth()) { show = !show }
        FocusButton("I have an account", Modifier.fillMaxWidth(), onClick = onSignIn)
    }
}

@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun HarborSignedUp(model: AppModel, code: String) {
    val first = remember { FocusRequester() }
    LaunchedEffect(Unit) { runCatching { first.requestFocus() } }
    SignInPage(
        "Your account is ready",
        if (code.isEmpty()) "Your profiles, library and progress now follow you to every device."
        else "If you ever forget the password, this recovery key resets it. Write it down: it is shown only once.",
        model, first,
    ) {
        if (code.isNotEmpty()) Text(
            // On one line whatever its letters: a key broken in two is copied wrong.
            code, style = H.title.copy(fontSize = 24.sp_()), maxLines = 1, softWrap = false,
            overflow = androidx.compose.ui.text.style.TextOverflow.Visible, modifier = Modifier.align(Alignment.CenterHorizontally),
        )
        FocusButton("Continue", Modifier.fillMaxWidth().focusRequester(first), primary = true) { model.accountEdits.finishSignup() }
    }
}
