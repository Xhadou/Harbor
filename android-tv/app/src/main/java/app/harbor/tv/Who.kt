package app.harbor.tv

import androidx.compose.animation.core.animateFloatAsState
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
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.unit.dp
import androidx.tv.material3.ExperimentalTvMaterial3Api
import androidx.tv.material3.Text
import coil.compose.AsyncImage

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
    val lift by animateFloatAsState(if (focused) 1.12f else 1f, tween(fx.liftMs + 40), label = "tile")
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
                .graphicsLayer {
                    scaleX = lift; scaleY = lift
                    if (fx.shadows) { shadowElevation = (lift - 1f) / 0.12f * 24.dp.toPx(); shape = CircleShape; clip = false }
                }
                .then(if (!fx.shadows && focused) Modifier.border(3.dp, H.light, CircleShape) else Modifier),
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
    var pinsVersion by remember { mutableStateOf(0) }
    LaunchedEffect(model.profiles.isNotEmpty()) {
        repeat(20) { if (runCatching { first.requestFocus() }.isSuccess) return@LaunchedEffect; kotlinx.coroutines.delay(60) }
    }
    Column(Modifier.fillMaxSize().padding(horizontal = 96.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
        Text("Who's watching?", style = H.display.copy(fontSize = 40.sp_()))
        Spacer(Modifier.height(56.dp))
        if (model.profiles.isEmpty()) {
            Text(if (model.rosterLoading) "Getting your profiles…" else "Harbor has no profiles for this account yet.", style = H.body)
            Spacer(Modifier.height(20.dp))
            FocusButton("Try again", Modifier.focusRequester(first)) { model.refreshRoster() }
        } else {
            Row(horizontalArrangement = Arrangement.spacedBy(36.dp)) {
                model.profiles.forEachIndexed { i, p ->
                    ProfileTile(p, pinsVersion >= 0 && model.pins.has(p.syncId), if (i == 0) Modifier.focusRequester(first) else Modifier, { pointed = p }) { model.choose(p) }
                }
            }
            Spacer(Modifier.height(64.dp))
            Row(horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                val target = pointed ?: model.profiles.first()
                val hasPin = pinsVersion >= 0 && model.pins.has(target.syncId)
                PillButton(if (hasPin) "Remove ${target.name}'s PIN" else "Set a PIN for ${target.name}", null, primary = false, Modifier) {
                    if (hasPin) { model.pins.clear(target.syncId); pinsVersion++ } else model.push(Screen.Pin(target, true))
                }
                // A second press, as in Settings: one stray press shouldn't undo the sign-in.
                var armed by remember { mutableStateOf(false) }
                LaunchedEffect(armed) { if (armed) { kotlinx.coroutines.delay(4_000); armed = false } }
                PillButton(if (armed) "Press again to sign out" else "Sign out of Harbor", null, primary = false, Modifier) { if (armed) model.signOutHarbor() else armed = true }
            }
        }
        VaultStrip(model, Modifier.padding(top = 32.dp))
        UpdateCard(model, { runCatching { first.requestFocus() } }, Modifier.padding(top = 32.dp))
    }
}

@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
fun PinScreen(model: AppModel, s: Screen.Pin) {
    var entry by remember { mutableStateOf("") }
    var firstEntry by remember { mutableStateOf<String?>(null) }
    var message by remember { mutableStateOf<String?>(null) }
    val start = remember { FocusRequester() }
    LaunchedEffect(Unit) { runCatching { start.requestFocus() } }

    fun press(d: String) {
        if (entry.length >= 4) return
        entry += d
        message = null
        if (entry.length < 4) return
        val pin = entry
        entry = ""
        if (!s.setting) {
            if (model.pins.check(s.profile.syncId, pin)) model.enter(s.profile) else message = "That PIN is not right"
        } else if (firstEntry == null) firstEntry = pin
        else if (firstEntry == pin) { model.pins.set(s.profile.syncId, pin); model.back() }
        else { firstEntry = null; message = "The two PINs did not match. Start again." }
    }

    Column(Modifier.fillMaxSize(), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
        Text(
            when {
                !s.setting -> "Enter ${s.profile.name}'s PIN"
                firstEntry == null -> "Choose a PIN for ${s.profile.name}"
                else -> "Enter it once more"
            },
            style = H.title.copy(fontSize = 34.sp_()),
        )
        Spacer(Modifier.height(18.dp))
        Row(horizontalArrangement = Arrangement.spacedBy(14.dp)) {
            repeat(4) { i -> Box(Modifier.size(18.dp).background(if (i < entry.length) H.light else H.surfaceHi, CircleShape)) }
        }
        Spacer(Modifier.height(10.dp))
        Text(message.orEmpty(), style = H.body.copy(color = Color(0xFFFF8A80)), modifier = Modifier.height(24.dp))
        Spacer(Modifier.height(10.dp))
        Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
            listOf(listOf("1", "2", "3"), listOf("4", "5", "6"), listOf("7", "8", "9")).forEach { row ->
                Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    row.forEach { d -> FocusButton(d, Modifier.width(84.dp).then(if (d == "5") Modifier.focusRequester(start) else Modifier)) { press(d) } }
                }
            }
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                FocusButton("Back", Modifier.width(84.dp)) { model.back() }
                FocusButton("0", Modifier.width(84.dp)) { press("0") }
                FocusButton("Del", Modifier.width(84.dp)) { entry = entry.dropLast(1) }
            }
        }
    }
}

@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
fun HarborLoginScreen(model: AppModel) {
    var user by remember { mutableStateOf("") }
    var pass by remember { mutableStateOf("") }
    var show by remember { mutableStateOf(false) }
    val first = remember { FocusRequester() }
    LaunchedEffect(Unit) { runCatching { first.requestFocus() } }
    Column(Modifier.fillMaxSize().padding(horizontal = 96.dp), verticalArrangement = Arrangement.Center) {
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f)) {
            Text("Harbor account", style = H.title.copy(fontSize = 48.sp_()))
            Spacer(Modifier.height(12.dp))
            Text("Sign in with the username and password you use in Harbor on your computer to bring your profiles here.", style = H.body)
        }
        Column(Modifier.weight(1f).padding(start = 48.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
            Field("Username", user, false, ImeAction.Next, Modifier.focusRequester(first)) { user = it }
            Field("Password", pass, !show, ImeAction.Done, Modifier) { pass = it }
            FocusButton(if (show) "Hide password" else "Show password", Modifier.fillMaxWidth()) { show = !show }
            model.error?.let { Text(it, style = H.body.copy(color = Color(0xFFFF8A80))) }
            FocusButton(if (model.busy) "Signing in…" else "Sign in", Modifier.fillMaxWidth()) { model.signInHarbor(user, pass) }
        }
    }
    UpdateCard(model, { runCatching { first.requestFocus() } }, Modifier.padding(top = 32.dp))
    }
}
