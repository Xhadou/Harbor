package app.harbor.tv

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.shrinkVertically
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusDirection
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.tv.material3.ExperimentalTvMaterial3Api
import androidx.tv.material3.Text

/** Account & profiles: the profile, the household's profiles, the Harbor account, and the Stremio login each profile uses. */
@Composable
internal fun AccountPage(model: AppModel, at: SettingsStep?, nav: SettingsNav) {
    val key = at?.key
    when {
        key == null -> AccountTop(model, nav)
        key == "profiles" -> ProfilesPage(model, nav)
        key == "add-profile" -> AddProfilePage(model, nav)
        key == "permissions" -> PermissionsPage(model, nav)
        key == "harbor-signup" -> SignupPage(model, nav)
        key == "harbor-delete" -> DeleteAccountPage(model, nav)
        key.startsWith("profile:") -> ProfilePage(model, key.substringAfter(':'), nav)
        key.startsWith("name:") -> NamePage(model, key.substringAfter(':'), nav)
        key.startsWith("look:") -> LookPage(model, key.substringAfter(':'), nav)
        key.startsWith("age:") -> AgePage(model, key.substringAfter(':'), nav)
        key.startsWith("limit:") -> LimitPage(model, key.substringAfter(':'), nav)
        else -> GonePage(nav)
    }
}

@Composable
private fun AccountTop(model: AppModel, nav: SettingsNav) {
    val twice = rememberTwice()
    val edits = model.accountEdits
    model.active?.let { p ->
        PageRow("Your profile", "Name, colour or picture, and PIN", p.name, nav, SettingsStep("profile:${p.syncId}", p.name))
        SettingRow("Switch profile", "Back to Who's watching", null, key = "Profile") { model.switchProfile() }
    }
    if (model.harbor.signedIn && model.profiles.isNotEmpty()) {
        val n = model.profiles.size
        PageRow("Profiles", "Everyone on this account", if (n == 1) "1 profile" else "$n profiles", nav, SettingsStep("profiles", "Profiles"))
    }
    if (model.harbor.signedIn && model.harborEnded) {
        // Anyone may sign the same account back in: it takes its password, and every profile needs it.
        SettingRow(
            "Harbor account", "Harbor signed this TV out. What's here is from before; sign in again to bring in changes from your other devices",
            "Sign in",
        ) { model.error = null; model.push(Screen.HarborLogin) }
    } else if (model.harbor.signedIn) {
        if (edits.allows(Capability.HarborAccount)) SettingRow(
            "Harbor account", "Signed in as ${model.harbor.username.orEmpty()}. Profiles, library and progress, kept in step on every device",
            twice.label("harbor", "Sign out of Harbor"),
        ) { twice.press("harbor") { model.signOutHarbor() } }
    } else {
        // A TV signed in to Stremio alone otherwise has no way back to its Harbor profiles.
        SettingRow("Harbor account", "Bring your profiles, library and progress", "Sign in") { model.push(Screen.HarborLogin) }
        PageRow("Create a Harbor account", "Profiles, library and progress, kept in step on every device", null, nav, SettingsStep("harbor-signup", "Create a Harbor account"))
    }
    // A profile other than the primary uses the primary's Stremio login or its own, as on the Mac.
    val stremioChoice = model.stremioSource()
    val mainName = model.otherThanPrimary()
    if (stremioChoice == "primary" || stremioChoice == "other") {
        SettingRow("Stremio", model.shareNote ?: "Using ${model.stremioHolder() ?: mainName}'s account", "Use my own") { model.useOwnStremio() }
    } else {
        if (!model.vaultLogin && edits.allows(Capability.SignOutStremio)) SettingRow("Stremio", "Signed in on this TV", twice.label("stremio", "Sign out")) { twice.press("stremio") { model.signOut() } }
        // Sharing hides this profile's own library and addons until it switches back: asked twice.
        if (stremioChoice == "own") SettingRow(
            if (model.vaultLogin) "Stremio" else "", model.shareNote ?: "Or use $mainName's. This profile's own library stays, hidden",
            twice.label("share", "Use $mainName's"), key = "stremio-share",
        ) { twice.press("share") { model.usePrimaryStremio() } }
    }
    if (model.harbor.signedIn && model.active != null && edits.allows(Capability.Permissions)) {
        val on = SecondaryPrivileges.FIELDS.count { edits.privileges()[it] }
        PageRow(
            "What other profiles may do", "Beyond their own profile and preferences", if (on == 0) "Nothing more" else "$on allowed",
            nav, SettingsStep("permissions", "What other profiles may do"),
        )
    }
    // Last, away from what is pressed every day.
    if (model.harbor.signedIn && !model.harborEnded && edits.allows(Capability.DeleteAccount)) {
        PageRow("Delete Harbor account", "The account and everything stored with it", null, nav, SettingsStep("harbor-delete", "Delete Harbor account"))
    }
}

/** Deletes the account once its password has been typed again. */
@Composable
private fun DeleteAccountPage(model: AppModel, nav: SettingsNav) {
    val edits = model.accountEdits
    if (!edits.working && (!model.harbor.signedIn || model.harborEnded || !edits.allows(Capability.DeleteAccount))) return GonePage(nav)
    EditNote(edits.note ?: "Deleting the account…".takeIf { edits.working })
    AskPage(
        model,
        TextAsk(
            "Delete Harbor account",
            "This deletes ${model.harbor.username.orEmpty()}, its profiles, its public page and everything synced to it. It can't be undone.",
            listOf(AskField("password", "Password", secret = true)),
            help = "Your profiles leave this TV, and your other devices are signed out. Stremio and your other services keep what they have.",
            done = "Delete the account",
        ),
        edits.attempt,
    ) { a -> edits.deleteAccount(a["password"].orEmpty()) }
}

/** Every profile on the account; the ones this profile may change open their page. */
@Composable
private fun ProfilesPage(model: AppModel, nav: SettingsNav) {
    val edits = model.accountEdits
    if (!model.harbor.signedIn) return GonePage(nav)
    val me = model.active?.syncId
    model.profiles.forEach { p ->
        val detail = listOfNotNull(
            "Main profile".takeIf { p.isPrimary },
            if (p.kid) "Kids profile, ${dailyLimitLabel(p.curfewMinutes).replaceFirstChar { it.lowercase() }}" else null,
            "On now".takeIf { p.syncId == me },
        ).joinToString(" · ")
        if (p.syncId == me || edits.allows(Capability.OtherProfiles)) PageRow(p.name, detail, null, nav, SettingsStep("profile:${p.syncId}", p.name), key = "profile-${p.syncId}")
        else SettingRow(p.name, detail, null, key = "profile-${p.syncId}", onClick = null)
    }
    if (edits.allows(Capability.AddProfiles)) PageRow("Add a profile", "Its own library, progress and settings", null, nav, SettingsStep("add-profile", "Add a profile"))
    EditNote(edits.note)
}

/** One profile: its name and look, its PIN, and for the primary, kids and removing it. */
@Composable
private fun ProfilePage(model: AppModel, id: String, nav: SettingsNav) {
    val edits = model.accountEdits
    val p = model.profiles.firstOrNull { it.syncId == id } ?: return GonePage(nav)
    val mine = p.syncId == model.active?.syncId
    val manages = edits.allows(Capability.OtherProfiles)
    if (!mine && !manages) return GonePage(nav)
    val twice = rememberTwice()
    PageRow("Name", "As it shows on Who's watching", p.name, nav, SettingsStep("name:$id", "Name"))
    PageRow("Colour or picture", "Shown on Who's watching and in the sidebar", if (p.avatar != null) "Picture" else colourName(p.color), nav, SettingsStep("look:$id", "Colour or picture"))
    // One row either way: a row that changed into another would drop the focus with it.
    val hasPin = model.pins.has(id)
    SettingRow("PIN", "Asked for before ${p.name} opens, on every device", if (hasPin) "Remove the PIN" else "Set a PIN", key = "PIN") {
        if (hasPin) model.removePin(p) else model.push(Screen.Pin(p, PinAsk.Set))
    }
    // As on the Mac, only the primary makes a profile a kids profile, and the primary is never one.
    if (manages && !p.isPrimary) {
        ToggleRow("Kids profile", "Only titles for children, and a daily limit if you like", p.kid) { on ->
            edits.change({ v, now -> setKid(v, id, on, now) })
        }
        Reveal(p.kid) {
            PageRow("Age", "Up to 6, only films rated for everyone", "${p.age ?: 7}", nav, SettingsStep("age:$id", "Age"))
            PageRow("Daily limit", "How long ${p.name} can watch each day", dailyLimitLabel(p.curfewMinutes), nav, SettingsStep("limit:$id", "Daily limit"))
        }
    }
    if (manages && !p.isPrimary && !mine) SettingRow("Remove ${p.name}", "Takes the profile off this account, on every device", twice.label("remove", "Remove"), key = "remove") {
        twice.press("remove") { model.withPin(p) { edits.remove(p) { nav.up() } } }
    }
    EditNote(edits.note)
}

@Composable
private fun NamePage(model: AppModel, id: String, nav: SettingsNav) {
    val edits = model.accountEdits
    val p = model.profiles.firstOrNull { it.syncId == id } ?: return GonePage(nav)
    EditNote(edits.note)
    // A failed save asks again from the start: the page only ever takes its first answer.
    AskPage(model, TextAsk("Name", "As it shows on Who's watching", listOf(AskField("name", "Name", initial = p.name))), edits.attempt) { a ->
        val name = a["name"].orEmpty()
        edits.change({ v, now -> renameProfile(v, id, name, now) }) { nav.retitle("profile:$id", name.trim()); nav.up() }
    }
}

@Composable
private fun AddProfilePage(model: AppModel, nav: SettingsNav) {
    val edits = model.accountEdits
    if (!model.harbor.signedIn || !edits.allows(Capability.AddProfiles)) return GonePage(nav)
    EditNote(edits.note)
    AskPage(model, TextAsk("Add a profile", "Its name, as it shows on Who's watching. A colour, a picture and a PIN come after.", listOf(AskField("name", "Name"))), edits.attempt) { a ->
        edits.add(a["name"].orEmpty()) { nav.up() }
    }
}

/** The Mac's colours, then the pictures bundled with the apps; one press picks and goes back. */
@Composable
private fun LookPage(model: AppModel, id: String, nav: SettingsNav) {
    val edits = model.accountEdits
    val p = model.profiles.firstOrNull { it.syncId == id } ?: return GonePage(nav)
    val context = LocalContext.current
    val pictures = remember {
        // The same pictures TvProfile.avatarUri shows; the rest are no longer offered on the Mac either.
        val adult = context.assets.list("avatars").orEmpty().filter { it.endsWith(".webp") && !it.startsWith("harbor_face_") && it != "harbor_misc_02.webp" }.sorted().map { "/avatars/$it" }
        val kids = context.assets.list("kids/avatars").orEmpty().filter { it.endsWith(".webp") }.sorted().map { "/kids/avatars/$it" }
        if (p.kid) kids + adult else adult + kids
    }
    EditNote(edits.note)
    SettingsHeading("Colour")
    Row(Modifier.padding(horizontal = 20.dp, vertical = 8.dp), horizontalArrangement = Arrangement.spacedBy(14.dp)) {
        PROFILE_COLOURS.forEachIndexed { i, (hex, _) ->
            LookTile("colour:$hex", chosen = p.avatar == null && p.color.equals(hex, true), size = 44.dp, hasLeft = i > 0, onClick = {
                edits.change({ v, now -> setProfileColour(v, id, hex, now) }) { nav.up() }
            }) { Box(Modifier.size(44.dp).background(parseColor(hex), CircleShape)) }
        }
    }
    SettingsHeading("Picture")
    Column(Modifier.padding(horizontal = 20.dp, vertical = 8.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
        pictures.chunked(8).forEach { line ->
            Row(horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                line.forEachIndexed { i, path ->
                    LookTile("picture:$path", chosen = p.avatar == path, size = 56.dp, hasLeft = i > 0, onClick = {
                        edits.change({ v, now -> setProfilePicture(v, id, path, now) }) { nav.up() }
                    }) { ProfileFace(p.copy(avatar = path), 56.dp) }
                }
            }
        }
    }
}

/**
 * A colour or a picture to pick: focus lifts it over a white disc, as every control fills white.
 * The one the profile has now carries a small white mark under it. Left moves to the tile on its
 * left where there is one ([hasLeft]); the page takes Left from the first tile and goes up a layer.
 */
@Composable
private fun LookTile(key: String, chosen: Boolean, size: Dp, hasLeft: Boolean, onClick: () -> Unit, face: @Composable () -> Unit) {
    val fx = LocalFx.current
    val focusManager = LocalFocusManager.current
    var focused by remember { mutableStateOf(false) }
    val lift by animateFloatAsState(if (focused) 1f else 0f, tween(fx.liftMs), label = "lookLift")
    val inert = LocalSettingsInert.current
    Column(horizontalAlignment = Alignment.CenterHorizontally) {
        Box(
            (if (inert) Modifier else Modifier.settingsSpot(key)
                .onFocusChanged { focused = it.isFocused }
                .onKeyEvent { e ->
                    hasLeft && e.key == Key.DirectionLeft && e.type == KeyEventType.KeyDown && focusManager.moveFocus(FocusDirection.Left)
                }
                .clickable(interactionSource = null, indication = null, onClick = onClick))
                .size(size + 8.dp)
                .graphicsLayer { val s = 1f + 0.14f * lift; scaleX = s; scaleY = s },
            contentAlignment = Alignment.Center,
        ) {
            Box(Modifier.size(size + 8.dp).graphicsLayer { alpha = lift }.background(H.light, CircleShape))
            face()
        }
        Box(Modifier.padding(top = 6.dp).size(6.dp).graphicsLayer { alpha = if (chosen) 1f else 0f }.background(H.light, CircleShape))
    }
}

@Composable
private fun AgePage(model: AppModel, id: String, nav: SettingsNav) {
    val edits = model.accountEdits
    val p = model.profiles.firstOrNull { it.syncId == id }?.takeIf { it.kid } ?: return GonePage(nav)
    if (!edits.allows(Capability.OtherProfiles)) return GonePage(nav)
    EditNote(edits.note)
    KID_AGES.forEach { a ->
        SettingRow("$a", "", if (a == (p.age ?: 7)) "Now" else null, key = "age-$a") {
            edits.change({ v, now -> setKidAge(v, id, a, now) }) { nav.up() }
        }
    }
}

@Composable
private fun LimitPage(model: AppModel, id: String, nav: SettingsNav) {
    val edits = model.accountEdits
    val p = model.profiles.firstOrNull { it.syncId == id }?.takeIf { it.kid } ?: return GonePage(nav)
    if (!edits.allows(Capability.OtherProfiles)) return GonePage(nav)
    EditNote(edits.note)
    DAILY_LIMITS.forEach { m ->
        SettingRow(dailyLimitLabel(m), "", if (m == p.curfewMinutes) "Now" else null, key = "limit-$m") {
            edits.change({ v, now -> setDailyLimit(v, id, m, now) }) { nav.up() }
        }
    }
}

/** The Mac's secondary-profile privileges; only the primary changes them, and every device obeys them. */
@Composable
private fun PermissionsPage(model: AppModel, nav: SettingsNav) {
    val edits = model.accountEdits
    if (!model.harbor.signedIn || !edits.allows(Capability.Permissions)) return GonePage(nav)
    val privs = edits.privileges()
    val main = model.profiles.firstOrNull { it.isPrimary }?.name ?: "the main profile"
    @Composable
    fun Allow(field: String, title: String, detail: String) = ToggleRow(title, detail, privs[field], key = field) { edits.setPrivilege(field, it) }
    SettingsNote("Every profile changes its own name, picture, PIN and preferences. These let profiles other than $main do more.")
    SettingsHeading("On every device")
    Allow("canAddProfiles", "Add profiles", "From Settings and Who's watching")
    Allow("canViewHarborAccount", "Harbor account", "See the account, and sign in or out of it")
    Allow("canViewProviderAccount", "$main's Stremio account", "Its login and its addons")
    Allow("canSignOutRoot", "Sign out of Stremio", "Sign this device out of its Stremio account")
    SettingsHeading("Only on the Mac app")
    Allow("canManageStartup", "Who's watching", "When Harbor asks who is watching, and its sound")
    Allow("canViewAccountProvider", "Stremio or Nuvio", "Switch the account Harbor uses")
}

/** A new Harbor account: a username and a password, then the recovery key, shown once. */
@Composable
private fun SignupPage(model: AppModel, nav: SettingsNav) {
    val edits = model.accountEdits
    // Making the account signs in before its key and first profile are sent: the page stays meanwhile.
    if (model.harbor.signedIn && edits.recovery == null && !edits.working) return GonePage(nav)
    SoftSwap(edits.recovery) { code ->
        Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
            if (code != null) RecoveryShown(model, code)
            else {
                EditNote(edits.note ?: "Making your account…".takeIf { edits.working })
                AskPage(
                    model,
                    TextAsk(
                        "Create a Harbor account", "Keeps profiles, library and progress in step on every device",
                        listOf(AskField("username", "Username", initial = edits.lastUsername), AskField("password", "Password", secret = true), AskField("again", "Password again", secret = true)),
                        help = "A username is 3 to 24 letters, numbers or underscores; a password, at least 8 characters. The password stays on your devices.",
                    ),
                    edits.attempt,
                ) { a -> edits.createAccount(a["username"].orEmpty(), a["password"].orEmpty(), a["again"].orEmpty()) }
            }
        }
    }
}

@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun RecoveryShown(model: AppModel, code: String) {
    val rows = LocalSettingsRows.current
    // The form it replaces had the focus; it goes to Continue once that is on screen.
    LaunchedEffect(Unit) {
        repeat(30) {
            if (rows?.byKey?.get("signup-continue")?.let { r -> runCatching { r.requestFocus() }.isSuccess } == true) return@LaunchedEffect
            kotlinx.coroutines.delay(60)
        }
    }
    SettingsNote(
        if (code.isEmpty()) "Your account is ready."
        else "Your account is ready. If you ever forget the password, this recovery key resets it. Write it down: it is shown only once.",
    )
    if (code.isNotEmpty()) Text(code, style = H.title.copy(fontSize = 28.sp_()), modifier = Modifier.padding(horizontal = 20.dp, vertical = 10.dp))
    SettingRow("Continue", "To Who's watching", null, key = "signup-continue") { model.accountEdits.finishSignup() }
}

/** What went wrong with the last change, coming in and going out softly. */
@Composable
private fun EditNote(text: String?) {
    var last by remember { mutableStateOf(text) }
    if (text != null) last = text
    Reveal(text != null) { SettingsNote(last.orEmpty()) }
}

/** A row that comes and goes with what it depends on: it unfolds and fades, never cuts in. */
@Composable
private fun Reveal(visible: Boolean, content: @Composable () -> Unit) {
    val fx = LocalFx.current
    AnimatedVisibility(
        visible,
        enter = fadeIn(tween(fx.fadeInMs)) + expandVertically(tween(fx.fadeInMs)),
        exit = fadeOut(tween(fx.fadeOutMs)) + shrinkVertically(tween(fx.fadeOutMs)),
    ) { Column { content() } }
}
