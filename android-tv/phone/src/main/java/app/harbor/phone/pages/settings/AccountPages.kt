package app.harbor.phone.pages.settings

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.autofill.ContentType
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.unit.dp
import app.harbor.core.base.Words
import app.harbor.core.base.tr
import app.harbor.core.base.trKey
import app.harbor.phone.base.PhoneParts
import app.harbor.phone.base.lastingScope
import app.harbor.phone.base.loginOf
import app.harbor.phone.look.Ask
import app.harbor.phone.look.AskSheet
import app.harbor.phone.look.Detents
import app.harbor.phone.look.FieldLine
import app.harbor.phone.look.HarborSheet
import app.harbor.phone.look.Line
import app.harbor.phone.look.Lines
import app.harbor.phone.look.LinesPage
import app.harbor.phone.look.MainButton
import app.harbor.phone.look.OverPage
import app.harbor.phone.look.PickLine
import app.harbor.phone.look.Question
import app.harbor.phone.look.Says
import app.harbor.phone.look.Symbol
import app.harbor.phone.look.Theme
import app.harbor.phone.look.WordButton
import app.harbor.phone.look.WorkLine
import app.harbor.phone.look.Working
import app.harbor.phone.look.bigText
import app.harbor.phone.look.webOpener
import app.harbor.phone.pages.start.CopySecret
import app.harbor.phone.pages.start.GateCodeBox
import app.harbor.phone.pages.start.GateHead
import app.harbor.phone.pages.start.GatePage
import app.harbor.phone.pages.start.GateWhy
import app.harbor.phone.pages.start.KeyStep
import app.harbor.phone.pages.start.QuietWords
import app.harbor.phone.pages.start.said
import app.harbor.phone.pages.title.ago
import app.harbor.phone.pages.tv.TvLine
import app.harbor.phone.pages.tv.hasCamera
import app.harbor.tv.AccountSync
import app.harbor.tv.AppModel
import app.harbor.tv.Capability
import app.harbor.tv.SessionInfo
import app.harbor.tv.SessionList
import app.harbor.tv.SettingsTopic
import app.harbor.tv.StremioBrowser
import app.harbor.tv.TvProfile
import app.harbor.tv.VaultStatus
import app.harbor.tv.approveLink
import app.harbor.tv.end
import app.harbor.tv.list
import app.harbor.tv.newRecoveryKey
import app.harbor.tv.rename
import app.harbor.tv.setAutoEnd
import app.harbor.tv.setUp
import java.io.IOException
import java.util.Locale
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull

/** The Harbor account: what it holds, the devices it is on, leaving it. */
@Composable
fun HarborPage(parts: PhoneParts, back: () -> Unit) {
    val app = parts.app
    val scope = lastingScope()
    var sessions by remember { mutableStateOf<SessionList?>(null) }
    var lost by remember { mutableStateOf(false) }
    var ask by remember { mutableStateOf<Ask?>(null) }
    var unlocks by remember { mutableStateOf(false) }
    val may = app.accountEdits.allows(Capability.HarborAccount)
    val scans = LocalContext.current.hasCamera()

    suspend fun read(): Boolean {
        if (!may) return false
        val list = runCatching { app.sessions.list(app.harbor.state()) }.onFailure { if (it is CancellationException) throw it }.getOrNull()
        lost = list == null && sessions == null
        if (list != null) sessions = list
        return list != null
    }
    suspend fun newKey() = parts.recoveryKeys.make(tr("Something went wrong. Try again.")) { app.vault.newRecoveryKey(it) }

    LaunchedEffect(app.harbor.username, may) { app.accountSync.count(); read() }

    LinesPage(tr("Harbor account"), back) {
        if (!may) return@LinesPage Restricted(app, tr("Harbor master cloud account management is restricted to the primary profile."))
        Lines { app.harbor.username.let { name -> if (name != null) Line("\u200E@" + name.lowercase(), tr("Harbor account")) else Line(tr("Harbor account")) } }

        if (parts.lostRecovery.lost) Lines(head = tr("Recovery key"), foot = tr(LOST)) { Line(tr("Your account has no recovery key right now")) }
        val unsaved = parts.lostRecovery.unsaved && app.vaultStatus == VaultStatus.Ready
        if (unsaved) Lines(foot = tr(UNSAVED)) { WorkLine(tr("Make a new recovery key")) { newKey() } }

        when (app.vaultStatus) {
            VaultStatus.Off -> Lines(head = tr("Bring your sign-ins to your other devices"), foot = tr("Harbor locks your sign-ins and keys with a key only your devices hold, so Harbor's server can't read them.")) {
                WorkLine(tr("Turn on")) { parts.recoveryKeys.make(null) { sends -> app.vault.setUp(sends).also { app.refreshRoster() } } }
            }
            VaultStatus.Locked -> Lines(head = tr("This device needs your key"), foot = tr("Approve it from a device that already has your sign-ins, or use your recovery key.")) {
                Line(tr("Approve from another device")) { unlocks = true }
                Line(tr("Use your Harbor password")) {
                    ask = Ask(tr("Use your Harbor password"), tr("Type it once and your sign-ins follow you to your other devices. The password itself is never sent."), tr("Your password"), secret = true, action = tr("Confirm")) { app.unlockWith(it) }
                }
            }
            VaultStatus.Ready -> Lines {
                WorkLine(tr("Sync now"), words(app.accountSync.standing)) {
                    app.accountSync.now { parts.telling.send(app.profiles.map { it.syncId }) }
                    read()
                }
                Line(tr("Add a device"), tr("Type the code the new device shows.")) {
                    ask = Ask(tr("Add a device"), tr("Type the code the new device shows."), tr("Code"), code = true, action = tr("Confirm")) { typed -> approve(typed) { app.vault.approveLink(it) } }
                }
                if (scans) TvLine(parts.tvs)
                if (!unsaved) WorkLine(tr("New recovery key")) { newKey() }
            }
        }

        if (scans && app.vaultStatus != VaultStatus.Ready) Lines { TvLine(parts.tvs) }

        fun end(ids: Set<String>, one: String?) = askToEnd(one) {
            try { app.sessions.end(ids); read() } catch (e: CancellationException) { throw e } catch (e: Exception) { unreachable() }
        }
        Lines(head = tr("Active sessions")) {
            val list = sessions
            if (list != null) {
                for (s in list.sessions.sortedBy { !it.current }) SessionLine(s, { end(setOf(s.id), it) }) {
                    ask = Ask(tr("Device name"), null, tr("Device name"), start = s.name, blank = true) { typed ->
                        try { app.sessions.rename(typed); read(); null } catch (e: CancellationException) { throw e } catch (e: Exception) { tr("Couldn't reach Harbor. Check your connection and try again.") }
                    }
                }
                PickLine(tr("Automatically sign out old sessions"), SessionList.choices.map { it to spanWords(it) }, list.autoEndDays) { days ->
                    sessions = list.copy(autoEndDays = days)
                    // What the page says is what the account has: read again where it wasn't taken.
                    scope.launch { try { app.sessions.setAutoEnd(days) } catch (e: CancellationException) { throw e } catch (e: Exception) { sessions = list; unreachable(); read() } }
                }
            } else if (lost) Line(tr("Try again"), tr("Couldn't reach Harbor. Check your connection and try again.")) { lost = false; scope.launch { read() } }
            else Box(Modifier.fillMaxWidth().padding(18.dp), Alignment.Center) { Working() }
        }
        val newer = sessions?.sessions?.filter { it.endable }?.map { it.id }?.toSet().orEmpty()
        if (newer.size > 1) Lines(foot = tr("Signs out every device that signed in after this one. Only a device that was here first can sign another out.")) {
            Line(tr("Sign out all newer sessions"), danger = true) { end(newer, null) }
        }

        Lines(foot = tr("Profiles and what they watched are hidden on this device until the same account signs in again.")) { Line(tr("Sign out"), danger = true) { askToSignOut { app.signOutHarbor() } } }
        if (app.accountEdits.allows(Capability.DeleteAccount)) Lines { Line(tr("Delete Harbor account"), danger = true) { ask = deletion(app.harbor.username.orEmpty()) { app.deleteAccount(it) } } }
    }

    AskSheet(ask) { ask = null }
    if (unlocks) OverPage({ unlocks = false }, secret = true) { KeyStep(app, skips = false, leave = { unlocks = false }) { unlocks = false } }
}

/** How the account's copy stands. */
internal fun words(s: AccountSync.Standing): String = when (s) {
    AccountSync.Standing.Stuck -> tr("Cloud sync couldn't finish. Your changes are saved here; try syncing again.")
    AccountSync.Standing.TooLarge -> tr("Some history or settings are too large to sync. What fits still syncs; the rest stays saved on this device.")
    is AccountSync.Standing.Waiting -> if (s.changes == 1) tr("1 change waiting to sync.") else tr("{n} changes waiting to sync.", "n" to s.changes)
    is AccountSync.Standing.Sent -> tr("Sent to your account {when}.", "when" to ago(s.at))
    AccountSync.Standing.Automatic -> tr("Changes sync automatically through your Harbor account.")
}

/** A new recovery key over the app, till it is said to be saved. */
@Composable
fun RecoveryKeyPage(code: String, saved: () -> Unit) = OverPage({}, secret = true) {
    GatePage {
        GateHead(tr("Your recovery key"), tr("Save it in a password manager or write it down. Harbor can't show it again, and it's the way back in if none of your devices are around."), "key.fill")
        Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(8.dp), Alignment.CenterHorizontally) { GateCodeBox(code); CopySecret(code) }
        MainButton(tr("I've saved it"), go = saved)
    }
}

internal val LOST = trKey("The recovery key for a forgotten password wasn't saved, and an older one no longer works. Keep your password safe: without it there is no way back into the account.")
internal val UNSAVED = trKey("A new recovery key was made on this device and wasn't saved. The old one no longer works.")

/** Right after a password was changed without a new recovery key arriving. The service makes one only then, so there is nothing to do but know it. */
@Composable
fun LostRecoveryPage(parts: PhoneParts) = OverPage(parts.lostRecovery::later) {
    GatePage {
        GateHead(tr("Your account has no recovery key right now"), tr(LOST), "key.fill")
        MainButton(tr("OK"), go = parts.lostRecovery::later)
    }
}

@Composable
private fun SessionLine(s: SessionInfo, end: (String) -> Unit, rename: () -> Unit) {
    val name = s.name.ifEmpty { s.app }
    val seen = if (s.current) tr("online") else s.seen(System.currentTimeMillis(), Locale.forLanguageTag(Words.current.language))
    val about = listOf(listOf(s.app, s.os).filter { it.isNotEmpty() }.joinToString(", "), seen).filter { it.isNotEmpty() }.joinToString(" · ")
    val big = bigText
    val act: (@Composable () -> Unit)? = if (s.current) ({ WordButton(tr("Rename"), go = rename) }) else if (s.endable) ({ WordButton(tr("Sign out")) { end("$name · $about") } }) else null
    Column {
        Line(name, about, start = { Symbol(s.kind.symbol, size = 26.dp, tint = Theme.inkMuted) }, end = act.takeIf { !big })
        if (big && act != null) Box(Modifier.padding(start = 56.dp, end = 16.dp, bottom = 6.dp)) { act() }
    }
}

private val SessionInfo.Kind.symbol: String
    get() = when (this) {
        SessionInfo.Kind.Television -> "tv"
        SessionInfo.Kind.Phone -> "iphone"
        SessionInfo.Kind.Laptop -> "laptopcomputer"
        SessionInfo.Kind.Computer -> "desktopcomputer"
    }

private fun spanWords(days: Int): String = when (days) {
    7 -> tr("1 week"); 30 -> tr("1 month"); 90 -> tr("3 months"); 180 -> tr("6 months"); 365 -> tr("1 year")
    else -> "$days"
}

// ------------------------------------------------------------ its deeds

/** Null once the new device has its key. It may only just have asked, so its code is looked for a few times. */
internal suspend fun approve(typed: String, pause: suspend () -> Unit = { delay(2_500) }, look: suspend (String) -> String?): String? {
    try {
        repeat(4) { attempt ->
            if (attempt > 0) pause()
            if (look(typed) != null) { Says.say(tr("Sent. The other device finishes on its own."), "checkmark"); return null }
        }
    } catch (e: CancellationException) { throw e } catch (e: Exception) { return tr("Couldn't reach Harbor. Check your connection and try again.") }
    return tr("No device is asking with that code yet. Check it and try again.")
}

/** The account's password opens its key here, where the account has locked it with one. */
private suspend fun AppModel.unlockWith(password: String): String? {
    try { vault.rememberPasswordKey(harbor.signIn(harbor.username.orEmpty(), password)) } catch (e: CancellationException) { throw e } catch (e: Exception) { return said(e.message) ?: tr("Something went wrong. Try again.") }
    refreshRoster()
    snapshotFlow { rosterLoading }.first { !it }
    return if (vaultStatus == VaultStatus.Ready) null else tr("This device needs your key")
}

internal fun askToSignOut(go: () -> Unit) =
    Says.ask(Question(tr("Sign out"), tr("Profiles and what they watched are hidden on this device until the same account signs in again."), tr("Sign out"), danger = true) { go() })

/** `one`: the only one it is about; null: all that came later. */
internal fun askToEnd(one: String?, go: suspend () -> Unit) = Says.ask(Question(
    if (one == null) tr("Sign out all newer sessions") else tr("Sign out"), one ?: tr("Signs out every device that signed in after this one. Only a device that was here first can sign another out."), tr("Sign out"), danger = true, go = go,
))

/** The account's end, which its password has to be typed for. */
internal fun deletion(username: String, delete: suspend (String) -> String?) = Ask(
    tr("Delete Harbor account"),
    tr("This deletes {username}, its public page, its friends and everything synced to it. It can't be undone. Its profiles are removed from this device, and your other devices are signed out. Stremio and your other services keep what they have.", "username" to username),
    tr("Password"), secret = true, action = tr("Delete"), danger = true, go = delete,
)

private suspend fun AppModel.deleteAccount(password: String): String? = inTurn {
    accountEdits.note = null
    accountEdits.deleteAccount(password)
    accountEdits.settled()
    stillThere(harbor.signedIn, accountEdits.note)
}

/** Why the account wasn't deleted; null only once it is gone, whatever else was or wasn't said. */
internal fun stillThere(signedIn: Boolean, note: String?): String? = if (!signedIn) null else said(note) ?: tr("Couldn't delete the account. Try again.")

// ------------------------------------------------------------ Stremio

/** Whose Stremio login the profile uses. It may do without: its library and addons then live in its Harbor account. */
@Composable
fun StremioPage(parts: PhoneParts, back: () -> Unit) {
    val app = parts.app
    val p = app.active
    var signs by remember { mutableStateOf(false) }
    // The vault isn't watched: what was done here is counted.
    var turns by remember { mutableIntStateOf(0) }
    LinesPage(tr("Import from Stremio"), back) {
        if (p == null || p.kid) return@LinesPage Restricted(app, tr("Addons and their install links are restricted to the primary profile."))
        val main = app.profiles.firstOrNull { it.isPrimary }
        val sharing = p.shareWith?.let { id -> app.profiles.firstOrNull { it.syncId == id } }
        if (main != null && !p.isPrimary) ShareLines(app, p, main, sharing?.let { tr("Using {name}'s addons.", "name" to it.name) }) { turns++ }
        if (!app.accountEdits.topicShown(SettingsTopic.Addons)) return@LinesPage
        val user = remember(turns, app.profiles, app.vaultStatus, app.rosterLoading, p) { app.vault.stremioLogin(app.loginOf(p.syncId))?.second }
        when {
            user != null -> {
                Lines {
                    Line(tr("Signed in"), (user["email"] as? JsonPrimitive)?.contentOrNull?.let(::maskedAddress))
                    if (sharing == null) Line(tr("Re-authenticate")) { signs = true }
                }
                if (sharing == null) Lines(foot = tr("Stops syncing on this device. Your library stays safe in your Stremio account.")) {
                    Line(tr("Sign out of Stremio"), danger = true) {
                        askToLeaveStremio { app.signOutStremio(p)?.let(::unsaid); turns++ }
                    }
                }
            }
            sharing != null -> Lines { Line(tr("Not signed in"), tr("{name} hasn't signed in to Stremio yet.", "name" to sharing.name)) }
            else -> Lines(head = tr("Not signed in"), foot = tr("Optional. Brings in your library, watchlist and addons, and keeps them in step with Stremio.")) { Line(tr("Sign in with Stremio")) { signs = true } }
        }
    }
    if (p != null) HarborSheet(signs, { signs = false }, Detents.Large) { StremioSheet(app, p) { signs = false; turns++ } }
}

internal fun askToLeaveStremio(go: suspend () -> Unit) =
    Says.ask(Question(tr("Sign out of Stremio"), tr("Stops syncing on this device. Your library stays safe in your Stremio account."), tr("Sign out"), danger = true, go = go))

/** Whose addons and library a profile watches from. Nothing is lost by it, so only the way into sharing is asked about. */
@Composable
internal fun ShareLines(app: AppModel, p: TvProfile, main: TvProfile, foot: String?, more: @Composable () -> Unit = {}, changed: () -> Unit = {}) {
    val scope = lastingScope()
    suspend fun share(with: String?) { app.shareStremio(p, with)?.let(::unsaid); changed() }
    Lines(foot = foot) {
        PickLine(tr("Addons"), listOf(true to tr("Share with {name}", "name" to main.name), false to tr("Use its own addons")), p.shareWith != null) { shares ->
            if (shares) askToShare(main.name) { share(main.syncId) } else scope.launch { share(null) }
        }
        more()
    }
}

internal fun askToShare(name: String, go: suspend () -> Unit) = Says.ask(Question(
    tr("Share with {name}", "name" to name),
    tr("Switch to sharing? This profile will use {name}'s library, watchlist and addons. Its own data is kept but hidden until you switch back.", "name" to name), tr("common.confirm"), go = go,
))

/** "v•••••@…": enough to know which account it is. */
internal fun maskedAddress(address: String): String {
    val at = address.indexOf('@')
    return if (at <= 0) "•••" else "${address.first()}•••••@${address.substring(at + 1)}"
}

/** Signing in to Stremio: on its own page in the browser, which also takes Facebook and Apple accounts, or with an address here. */
@Composable
fun ColumnScope.StremioSheet(app: AppModel, p: TvProfile, done: () -> Unit) {
    // Waiting for the browser ends with the page; a login that has come is kept whatever becomes of it.
    val page = rememberCoroutineScope()
    val scope = lastingScope()
    val focus = LocalFocusManager.current
    val open = webOpener()
    var email by remember { mutableStateOf("") }
    var password by remember { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }
    var browsing by remember { mutableStateOf<Job?>(null) }
    var wrong by remember { mutableStateOf<String?>(null) }
    val word = remember { FocusRequester() }

    fun finish(why: String?) { busy = false; wrong = said(why); if (why == null) { password = ""; done() } else if (!page.isActive) unsaid(why) }
    fun send() {
        if (busy || email.isBlank() || password.isEmpty()) return
        browsing?.cancel(); browsing = null
        busy = true; wrong = null; focus.clearFocus()
        scope.launch { finish(app.signInStremio(p, email.trim(), password)) }
    }
    /** Pressed again it begins anew: the page in the browser may have been closed, which nobody tells Harbor. */
    fun browse() {
        wrong = null
        browsing?.cancel()
        browsing = page.launch {
            val mine = coroutineContext[Job]
            try {
                val key = StremioBrowser.key { if (!open(it)) throw IOException("no browser") }
                busy = true
                scope.launch { finish(app.signInStremio(p, key)) }.join()
            } catch (e: CancellationException) { throw e }
            catch (e: StremioBrowser.Failed) { wrong = if (e.tookTooLong) tr("Timed out waiting for the browser. Try again.") else tr("Something went wrong. Try again.") }
            catch (e: Exception) { wrong = tr("Something went wrong. Try again.") }
            finally { if (browsing == mine) browsing = null }
        }
    }
    LinesPage(tr("Sign in to Stremio"), done, symbol = "xmark") {
        Lines(foot = tr("Works with email, Facebook, and Apple accounts.")) {
            Line(tr("Sign in with Stremio"), if (browsing != null) tr("Continue in your browser...") else null, enabled = !busy, end = { if (browsing != null) Working() else Symbol("arrow.up.forward", size = 18.dp, tint = Theme.inkSubtle) }) { browse() }
        }
        Lines(head = tr("or use email"), wrong = wrong) {
            FieldLine(email, tr("Email"), kind = ContentType.Username, address = true, enabled = !busy, next = ImeAction.Next, enter = { word.requestFocus() }) { email = it; wrong = null }
            FieldLine(password, tr("Password"), secret = true, kind = ContentType.Password, enabled = !busy, focus = word, next = ImeAction.Go, enter = ::send) { password = it; wrong = null }
            Line(tr("Sign in"), enabled = email.isNotBlank() && password.isNotEmpty(), busy = busy) { send() }
        }
    }
}
