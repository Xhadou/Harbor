package app.harbor.phone.pages.settings

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import app.harbor.core.base.tr
import app.harbor.phone.base.FingerDoor
import app.harbor.phone.base.PhoneParts
import app.harbor.phone.look.Ask
import app.harbor.phone.look.AskSheet
import app.harbor.phone.look.Face
import app.harbor.phone.look.LeadsOn
import app.harbor.phone.look.Line
import app.harbor.phone.look.Lines
import app.harbor.phone.look.LinesPage
import app.harbor.phone.look.Motion
import app.harbor.phone.look.OverPage
import app.harbor.phone.look.PickLine
import app.harbor.phone.look.Question
import app.harbor.phone.look.Says
import app.harbor.phone.look.SwitchLine
import app.harbor.phone.look.Symbol
import app.harbor.phone.look.Theme
import app.harbor.phone.look.WorkLine
import app.harbor.phone.look.here
import app.harbor.phone.pages.start.NewPin
import app.harbor.phone.pages.start.NewProfileSheet
import app.harbor.phone.pages.start.ProvePin
import app.harbor.tv.AppModel
import app.harbor.tv.Capability
import app.harbor.tv.KID_AGES
import app.harbor.tv.ProfileActions
import app.harbor.tv.ProfileBring
import app.harbor.tv.ProfileSource
import app.harbor.tv.SecondaryPrivileges
import app.harbor.tv.TvProfile
import app.harbor.tv.lockableTabs
import app.harbor.tv.renameProfile
import app.harbor.tv.setDailyLimit
import app.harbor.tv.setKid
import app.harbor.tv.setKidAge
import app.harbor.tv.setProfileColour
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.async
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull

private val AppModel.isMain: Boolean get() = active?.isPrimary != false
private val AppModel.primary: TvProfile? get() = profiles.firstOrNull { it.isPrimary }

/** Everyone on this Harbor. */
@Composable
fun ProfilesPage(parts: PhoneParts, way: AccountWay) {
    val app = parts.app
    val scope = rememberCoroutineScope()
    var adds by remember { mutableStateOf(false) }
    // What was turned here and is on its way; the account's own where nothing is.
    var turned by remember { mutableStateOf<SecondaryPrivileges?>(null) }
    LinesPage(tr("Profiles"), way.back) {
        Lines(foot = if (app.isMain) null else tr("Only the primary profile can edit other profiles.")) {
            for (p in app.profiles) key(p.syncId) {
                val about = listOfNotNull(tr("profile.primary").takeIf { p.isPrimary }, tr("Kids profile").takeIf { p.kid }, tr("Active").takeIf { p.syncId == app.active?.syncId }).joinToString(" · ")
                val opens = app.isMain || p.syncId == app.active?.syncId
                Line(p.name, about, start = { Face(p, size = 44.dp) }, end = {
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                        if (app.profilePins.hasAny(p)) Symbol("lock.fill", size = 16.dp, tint = Theme.inkMuted, label = tr("PIN"))
                        if (opens) Symbol("chevron.forward", size = 20.dp, tint = Theme.inkSubtle)
                    }
                }, go = if (opens) ({ way.go(AccountStop.Profile(p.syncId)) }) else null)
            }
        }
        if (app.accountEdits.allows(Capability.AddProfiles)) Lines { Line(tr("Add profile"), start = { Symbol("plus") }) { adds = true } }
        if (app.accountEdits.allows(Capability.Permissions) && app.profiles.size > 1) {
            val now = turned ?: app.accountEdits.privileges()
            @Composable
            fun grant(field: String, label: String) = SwitchLine(label, now[field]) { on ->
                val before = app.accountEdits.privileges()
                turned = now.with(field, on)
                scope.launch { turned = kept(now.with(field, on), before) { app.keep(it) } }
            }
            Lines(
                head = tr("Privileges for secondary profiles"),
                about = tr("By default, secondary profiles can only customize their own profile and preferences. You can grant secondary profiles permission to perform administrative actions below."),
            ) {
                grant("canAddProfiles", tr("Allow adding new profiles"))
                grant("canViewHarborAccount", tr("Allow managing Harbor account"))
                grant("canViewProviderAccount", tr("Allow managing Stremio account"))
            }
        }
    }
    NewProfileSheet(parts, adds, { adds = false }) { adds = false }
}

/** `next` where it could be written, else what was there `before`, and that it couldn't. */
internal suspend fun <T> kept(next: T, before: T, write: suspend (T) -> Boolean): T {
    val ok = try { write(next) } catch (e: CancellationException) { throw e } catch (e: Exception) { false }
    if (!ok) unsaid(null)
    return if (ok) next else before
}

/** What the others may do, into the primary's settings: only what stands there counts on every device. */
private suspend fun AppModel.keep(p: SecondaryPrivileges): Boolean {
    val main = primary ?: return false
    val stored = profileSettings.read(main.syncId)?.get(SecondaryPrivileges.SETTING) as? JsonObject
    return profileSettings.write(main.syncId, mapOf(SecondaryPrivileges.SETTING to p.toJson(stored)))
}

/** What the PIN's page is up for. */
private enum class PinDeed { Set, Remove, Delete, Finger }

/** One profile: its own things for whoever is in it, and what only the primary decides about the others. */
@Composable
fun ProfilePage(parts: PhoneParts, id: String, way: AccountWay) {
    val app = parts.app
    val scope = rememberCoroutineScope()
    var ask by remember { mutableStateOf<Ask?>(null) }
    var deed by remember { mutableStateOf<PinDeed?>(null) }
    // Gone at once when it is deleted, before the page itself is; and nobody's but its own or the primary's.
    val p = app.profiles.firstOrNull { it.syncId == id }?.takeIf { app.isMain || id == app.active?.syncId } ?: return LinesPage("", way.back) { }
    fun change(edit: (JsonObject, Long) -> JsonObject?) { scope.launch { app.edit(edit) } }
    fun act(go: suspend ProfileActions.() -> Boolean) { scope.launch { if (!app.profileActions.working && !app.profileActions.go()) unsaid(app.profileActions.note) } }

    LinesPage(p.name, way.back) {
        // Its look
        Lines {
            LeadsOn(tr("Avatar"), start = { Face(p, size = 64.dp) }) { way.go(AccountStop.Picture(id)) }
            LeadsOn(tr("Display name"), p.name) {
                ask = Ask(tr("Display name"), null, tr("Display name"), start = p.name) { typed -> if (app.edit { v, now -> renameProfile(v, id, typed, now) }) null else tr("Couldn't save the change. Try again.") }
            }
            ColourRow(p.color) { hex -> if (!hex.equals(p.color, ignoreCase = true)) change { v, now -> recoloured(v, p, hex, now) } }
        }
        if (!p.isPrimary && !p.kid) Lines(foot = if (p.settingsLinked) tr("One set of preferences everyone on this Harbor uses.") else tr("This profile keeps its own preferences, separate from everyone else.")) {
            PickLine(tr("Settings for this profile"), listOf(true to tr("Shared"), false to tr("Independent")), p.settingsLinked) { on -> act { linkSettings(p, on) } }
        }
        // What the primary decides
        if (app.isMain && !p.isPrimary) {
            Lines(foot = tr("A safe, simple space: kid-friendly titles, big art, one-tap play, and a watch-time limit.")) {
                SwitchLine(tr("Kids profile"), p.kid) { on -> change { v, now -> setKid(v, id, on, now) } }
                if (p.kid) KidRows(p.age ?: KID_AGES[2], p.curfewMinutes, setAge = { a -> change { v, now -> setKidAge(v, id, a, now) } }, setMinutes = { m -> change { v, now -> setDailyLimit(v, id, m, now) } })
            }
            app.primary?.let { main ->
                ShareLines(app, p, main, if (p.shareWith == null) tr("Sign in from Settings on this profile. Library and addons stay separate.") else tr("Use the primary profile's Stremio library, watchlist, and addons."), {
                    if (!p.kid && p.shareWith == null) LeadsOn(tr("Import data from {name}", "name" to main.name)) { way.go(AccountStop.Bring(id)) }
                })
            }
        }
        Security(parts, p) { deed = it }
        if (!p.kid) Lines(head = tr("Locked tabs"), foot = if (app.profilePins.hasAny(p)) tr("Typing the PIN for Settings opens them until the profile is switched.") else tr("Locks only activate once a PIN is set.")) {
            for ((tab, name) in PHONE_TABS) SwitchLine(tr(name), tab in p.lockedTabs) { on -> act { lockTabs(p, if (on) p.lockedTabs + tab else p.lockedTabs - tab) } }
        }
        // Its end
        if (app.isMain && p.isPrimary) Lines(head = tr("profile.primary"), foot = tr("It manages profiles and can't be deleted. Hand primary to another profile to delete this one.")) {
            if (app.profiles.any { !it.kid && !it.isPrimary }) LeadsOn(tr("Transfer to another profile")) { way.go(AccountStop.Heir) } else Line(tr("This is the primary profile"))
        } else if (app.isMain && id != app.active?.syncId) {
            if (!p.kid) Lines(foot = tr("The primary manages profiles and can't be deleted. Transfer it here to delete the old one.")) { Line(tr("Make this the primary profile")) { crown(app, p, way.top) } }
            Lines { Line(tr("Delete profile"), danger = true) { if (app.profilePins.hasAny(p)) deed = PinDeed.Delete else askToDelete(p.name) { if (app.takeOut(p)) way.back() } } }
        }
    }
    AskSheet(ask) { ask = null }
    deed?.let { d -> OverPage({ deed = null }) { PinPage(parts, p, d, { deed = null }) { askToDelete(p.name) { if (app.takeOut(p)) way.back() } } } }
}

/** The places a phone has, of those that can be locked. */
private val PHONE_TABS = lockableTabs.filter { it.first in setOf("discover", "movies", "shows", "anime", "calendar", "library") }

/** The colour alone changes; the picture stays beside it, whatever kind it is. */
internal fun recoloured(value: JsonObject, p: TvProfile, hex: String, now: Long): JsonObject? {
    val next = setProfileColour(value, p.syncId, hex, now) ?: return null
    fun of(v: JsonObject) = (v["profiles"] as? JsonArray).orEmpty()
    fun JsonElement.named() = ((this as? JsonObject)?.get("syncId") as? JsonPrimitive)?.contentOrNull == p.syncId
    val picture = (of(value).firstOrNull { it.named() } as? JsonObject)?.get("avatar") ?: return next
    return JsonObject(next + ("profiles" to JsonArray(of(next).map { if (it.named()) JsonObject((it as JsonObject) + ("avatar" to picture)) else it })))
}

@Composable
private fun Security(parts: PhoneParts, p: TvProfile, ask: (PinDeed) -> Unit) {
    val app = parts.app
    val context = LocalContext.current
    val has = app.profilePins.hasAny(p)
    val ready = remember(p.syncId, has) { FingerDoor.ready(context) }
    val fingers = has && !p.kid && ready
    val on = fingers && parts.finger.isOn(p)
    Lines(
        head = if (p.kid) tr("Parent PIN") else tr("Profile PIN"),
        foot = listOfNotNull(
            if (p.kid) tr("Asked for to leave this profile, to allow more watch time and to delete it.") else if (has) tr("4-digit PIN is set.") else tr("Pick a 4-digit PIN to lock this profile."),
            tr("Everyone whose face or finger opens this device could open the profile too.").takeIf { on },
        ).joinToString("\n\n"),
    ) {
        Line(if (has) tr("Change PIN") else tr("Set PIN")) { ask(PinDeed.Set) }
        if (has) {
            if (p.kid) SwitchLine(tr("Also ask before opening"), app.profilePins.has(p)) { opens -> app.profilePins.setOpens(p, opens); parts.sendPins(p) }
            if (fingers) SwitchLine(tr("Use fingerprint"), on) { if (it) ask(PinDeed.Finger) else parts.finger.forbid(p) }
            Line(tr("Remove profile PIN"), danger = true) { ask(PinDeed.Remove) }
        }
    }
}

/** To the vaults, so that it counts on every device; what doesn't get there now goes with a later pull. */
private fun PhoneParts.sendPins(p: TvProfile) { scope.launch { app.profilePins.send(listOf(p)) } }

/** The one PIN pad for what is done with a PIN: another one, none, a finger for it, or the profile's end. */
@Composable
private fun PinPage(parts: PhoneParts, p: TvProfile, deed: PinDeed, close: () -> Unit, delete: () -> Unit) {
    val app = parts.app
    var proved by remember { mutableStateOf(!app.profilePins.hasAny(p)) }
    when (deed) {
        PinDeed.Set -> {
            val spec = Motion.quick.here<Float>()
            AnimatedContent(proved, Modifier.fillMaxSize(), { fadeIn(spec) togetherWith fadeOut(spec) }, label = "pin") { on ->
                if (!on) ProvePin(app, p, tr("Enter current PIN"), tr("Confirm your current PIN, then pick a new one."), close) { proved = true }
                else NewPin(if (p.kid) tr("Set a parent PIN") else tr("Set a PIN"), if (p.kid) tr("Pick a 4-digit PIN only you know.") else tr("Pick a 4-digit PIN. You'll be asked for it before this profile opens."), close) { typed ->
                    app.profilePins.set(p, typed); parts.sendPins(p); close()
                }
            }
        }
        PinDeed.Remove -> ProvePin(app, p, tr("Remove profile PIN"), tr("Confirm your current PIN to remove protection."), close) {
            if (app.profilePins.hasAny(p)) { app.profilePins.clear(p); parts.sendPins(p) }
            close()
        }
        PinDeed.Delete -> ProvePin(app, p, tr("Enter PIN to delete"), p.name, close) { close(); delete() }
        PinDeed.Finger -> ProvePin(app, p, tr("Enter {name}'s PIN", "name" to p.name), tr("Everyone whose face or finger opens this device could open the profile too."), close) { typed ->
            val stamp = parts.finger.stamp(p)
            if (typed) parts.scope.launch { if (!parts.finger.allow(p, stamp)) Says.say(tr("Something went wrong. Try again."), "exclamationmark.triangle") }
            close()
        }
    }
}

// ------------------------------------------------------------ deeds that ask first

internal fun askToDelete(name: String, go: suspend () -> Unit) = Says.ask(Question(tr("Delete this profile?"), name, tr("Delete"), danger = true, go = go))

private suspend fun AppModel.takeOut(p: TvProfile): Boolean {
    var gone = false
    accountEdits.note = null
    accountEdits.remove(p) { gone = true }
    accountEdits.settled()
    if (!gone) unsaid(accountEdits.note)
    return gone
}

/** The page is the new primary's to use from then on. */
private fun crown(app: AppModel, p: TvProfile, top: () -> Unit) = askToCrown { if (app.profileActions.makePrimary(p)) top() else unsaid(app.profileActions.note) }

internal fun askToCrown(go: suspend () -> Unit) =
    Says.ask(Question(tr("Make this the primary profile"), tr("The primary manages profiles and can't be deleted. Transfer it here to delete the old one."), tr("Set as primary"), go = go))

// ------------------------------------------------------------ further pages

@Composable
fun ProfilePicturePage(parts: PhoneParts, id: String, back: () -> Unit) {
    val app = parts.app
    val p = app.profiles.firstOrNull { it.syncId == id } ?: return LinesPage(tr("Choose an avatar"), back) { }
    // The change outlasts the page, which goes at once.
    PicturePage(p.kid, p.color, p.avatar, app.pictures.file(id) != null, back) { pick -> parts.scope.launch { if (!app.profileActions.wear(p, pick)) unsaid(app.profileActions.note) } }
}

/** What the primary has, brought into a profile that stands on its own. */
@Composable
fun BringPage(parts: PhoneParts, id: String, back: () -> Unit) {
    val app = parts.app
    val from = app.primary ?: return
    var bring by remember { mutableStateOf(ProfileBring()) }
    var source by remember { mutableStateOf<ProfileSource?>(null) }
    LaunchedEffect(from.syncId) { source = app.profileActions.source(from) }
    LinesPage(tr("Import data from {name}", "name" to from.name), back) {
        Lines(foot = tr("Copied once. Afterwards this profile keeps its own copy.")) { BringRows(bring, source) { bring = it } }
        Lines {
            WorkLine(tr("Import"), enabled = !bring.isEmpty && source != null) {
                val to = app.profiles.firstOrNull { it.syncId == id } ?: return@WorkLine back()
                // Not cut off half way when the page is left.
                val ok = parts.scope.async { app.profileActions.bring(bring, from, to) }.await()
                if (ok) { Says.say(tr("Imported"), "checkmark"); back() } else unsaid(app.profileActions.note)
            }
        }
    }
}

/** Who is to be the primary instead. */
@Composable
fun HeirPage(parts: PhoneParts, way: AccountWay) {
    val app = parts.app
    LinesPage(tr("Transfer to another profile"), way.back) {
        if (app.isMain) Lines(foot = tr("The primary manages profiles and can't be deleted. Transfer it here to delete the old one.")) {
            for (p in app.profiles) if (!p.kid && !p.isPrimary) Line(p.name, start = { Face(p, size = 44.dp) }) { crown(app, p, way.top) }
        }
    }
}
