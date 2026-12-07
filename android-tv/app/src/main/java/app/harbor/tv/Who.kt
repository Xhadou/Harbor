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
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.draw.drawBehind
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
    Column(Modifier.fillMaxSize().padding(horizontal = 96.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
        Text("Who's watching?", style = H.display.copy(fontSize = 40.sp_()), modifier = Modifier.arrive(Unit, 0))
        Spacer(Modifier.height(56.dp))
        if (model.profiles.isEmpty()) {
            Text(if (model.rosterLoading) "Getting your profiles…" else "Harbor has no profiles for this account yet.", style = H.body)
            Spacer(Modifier.height(20.dp))
            FocusButton("Try again", Modifier.focusRequester(first)) { model.refreshRoster() }
        } else {
            Row(horizontalArrangement = Arrangement.spacedBy(36.dp)) {
                model.profiles.forEachIndexed { i, p ->
                    Box(Modifier.arrive(Unit, 2 + i, rise = 28.dp)) {
                        ProfileTile(p, pinsVersion >= 0 && model.pins.has(p.syncId), if (i == 0) Modifier.focusRequester(first) else Modifier, { pointed = p }) { model.choose(p) }
                    }
                }
            }
            Spacer(Modifier.height(64.dp))
            Row(Modifier.arrive(Unit, 3 + model.profiles.size), horizontalArrangement = Arrangement.spacedBy(14.dp)) {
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
    var wrong by remember { mutableStateOf(0) }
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
            if (model.pins.check(s.profile.syncId, pin)) model.enter(s.profile) else { message = "That PIN is not right"; wrong++ }
        } else if (firstEntry == null) firstEntry = pin
        else if (firstEntry == pin) { model.pins.set(s.profile.syncId, pin); model.back() }
        else { firstEntry = null; message = "The two PINs did not match. Start again."; wrong++ }
    }

    val fx = LocalFx.current
    // A wrong PIN shakes the dots, as tvOS's passcode field does; nothing else moves.
    val shake = remember { androidx.compose.animation.core.Animatable(0f) }
    LaunchedEffect(wrong) {
        if (wrong == 0) return@LaunchedEffect
        listOf(14f, -12f, 9f, -6f, 3f, 0f).forEach { shake.animateTo(it, tween(55)) }
    }
    ProfileGlow(parseColor(s.profile.color))
    Column(Modifier.fillMaxSize(), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
        ProfileFace(s.profile, 64.dp, Modifier.arrive(Unit, 0))
        Spacer(Modifier.height(14.dp))
        Text(
            when {
                !s.setting -> "Enter ${s.profile.name}'s PIN"
                firstEntry == null -> "Choose a PIN for ${s.profile.name}"
                else -> "Enter it once more"
            },
            style = H.title.copy(fontSize = 26.sp_()), modifier = Modifier.arrive(Unit, 1),
        )
        Spacer(Modifier.height(22.dp))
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
        Text(message.orEmpty(), style = H.body.copy(color = Color(0xFFFF8A80)), modifier = Modifier.height(24.dp))
        Spacer(Modifier.height(8.dp))
        Column(Modifier.arrive(Unit, 2), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            listOf(listOf("1", "2", "3"), listOf("4", "5", "6"), listOf("7", "8", "9")).forEach { row ->
                Row(horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                    row.forEach { d -> PinKey(d, if (d == "5") Modifier.focusRequester(start) else Modifier) { press(d) } }
                }
            }
            Row(horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                PinKey("Back", Modifier, small = true) { model.back() }
                PinKey("0", Modifier) { press("0") }
                PinKey("Del", Modifier, small = true) { entry = entry.dropLast(1) }
            }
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

/** A key of the PIN pad: a round glass key that fills white and lifts with the focus. */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun PinKey(label: String, modifier: Modifier, small: Boolean = false, onClick: () -> Unit) {
    var focused by remember { mutableStateOf(false) }
    val fx = LocalFx.current
    val lift by animateFloatAsState(if (focused) fx.lift else 1f, tween(fx.liftMs), label = "pinKey")
    val fill by androidx.compose.animation.animateColorAsState(if (focused) H.light else H.glass, tween(fx.liftMs), label = "pinFill")
    Box(
        modifier.size(54.dp)
            .graphicsLayer { scaleX = lift; scaleY = lift }
            .background(fill, CircleShape)
            .onFocusChanged { focused = it.isFocused }
            .clickable(interactionSource = null, indication = null, onClick = onClick),
        contentAlignment = Alignment.Center,
    ) {
        Text(label, style = H.label.copy(color = if (focused) H.onLight else H.text, fontSize = if (small) 13.sp_() else 21.sp_()))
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
