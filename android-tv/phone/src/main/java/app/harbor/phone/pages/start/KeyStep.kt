package app.harbor.phone.pages.start

import androidx.activity.compose.BackHandler
import androidx.compose.animation.Crossfade
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import app.harbor.core.base.tr
import app.harbor.phone.look.Motion
import app.harbor.phone.look.Working
import app.harbor.phone.look.here
import app.harbor.phone.pages.title.quietly
import app.harbor.tv.AppModel
import app.harbor.tv.GateDesk
import app.harbor.tv.Vault
import kotlinx.coroutines.delay

/** After a sign-in where this phone doesn't have the account's key yet: without it the sealed sign-ins stay shut. */
@Stable
class KeyDesk(private val app: AppModel) {
    enum class At { Ask, Linking, Typing }

    var at by mutableStateOf(At.Ask)
        private set
    /** What to type on the other device. */
    var code by mutableStateOf<String?>(null)
        private set
    var typed by mutableStateOf("")
        private set
    var note by mutableStateOf<String?>(null)
        private set

    fun turn(to: At, why: String? = null) { at = to; note = why; if (to == At.Linking) code = null; if (to == At.Typing) typed = "" }

    /** Typing takes back what was said about it. */
    fun type(new: String) { typed = GateDesk.letters(new); note = null }

    /** Waits for another device to hand the key over, for as long as its step is up. */
    suspend fun link(done: () -> Unit) {
        code = null
        val shown = quietly { app.vault.requestLink(app.host.deviceName) } ?: return turn(At.Ask, tr("Couldn't reach Harbor. Check your connection and try again."))
        code = shown.chunked(4).joinToString("-")
        val until = System.currentTimeMillis() + Vault.CODE_LIFETIME_MS
        while (System.currentTimeMillis() < until) {
            delay(2_000)
            if (quietly { app.vault.checkLink() } == true) { app.vaultUnlocked(); return done() }
        }
        turn(At.Ask)
    }

    fun unlock(done: () -> Unit) {
        if (typed.isEmpty()) return
        note = null
        if (app.vault.unlockWithRecovery(typed)) { app.vaultUnlocked(); done() } else note = tr("That recovery key didn't work.")
    }
}

/** The account's key, asked for on a page of its own. `leave`: from Settings, away without it. */
@Composable
fun KeyStep(app: AppModel, skips: Boolean = true, leave: (() -> Unit)? = null, done: () -> Unit) {
    val keys = remember { KeyDesk(app) }
    KeyWork(app, keys, if (skips) done else leave, done)
    StepFrame(StepPage.Key(keys.at), keys.depth, back = keys.back) { p -> if (p is StepPage.Key) KeyPane(keys, p.at, keys.at == p.at, skips, leave, done) }
}

internal val KeyDesk.depth: Int get() = if (at == KeyDesk.At.Ask) 0 else 1
internal val KeyDesk.back: (() -> Unit)? get() = if (at == KeyDesk.At.Ask) null else ({ turn(KeyDesk.At.Ask) })

/** What goes on while the key is asked for. `away`: where the system's back leads from its first step. */
@Composable
internal fun KeyWork(app: AppModel, keys: KeyDesk, away: (() -> Unit)?, done: () -> Unit) {
    BackHandler { keys.back?.invoke() ?: away?.invoke() }
    LaunchedEffect(keys.at) { if (keys.at == KeyDesk.At.Linking) keys.link(done) }
    // Left or run out: no device can answer it later.
    DisposableEffect(keys.at) { val asked = keys.at == KeyDesk.At.Linking; onDispose { if (asked) app.cancelVaultLink() } }
}

/** One step of it; `here`: the one that is up. */
@Composable
internal fun KeyPane(keys: KeyDesk, at: KeyDesk.At, here: Boolean, skips: Boolean, leave: (() -> Unit)?, done: () -> Unit) = Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally) {
    val trouble = keys.note.takeIf { here }
    when (at) {
        KeyDesk.At.Ask -> {
            StepHead(tr("This device needs your key")) { StepText(tr("Approve it from a device that already has your sign-ins, or use your recovery key.")) }
            StepButton(tr("Approve from another device"), Modifier.padding(top = 20.dp).stepPart(2)) { keys.turn(KeyDesk.At.Linking) }
            StepWord(null, trouble, Modifier.padding(top = 10.dp).stepPart(3))
            StepLink(tr("Use recovery key"), Modifier.stepPart(3)) { keys.turn(KeyDesk.At.Typing) }
            if (skips) StepLink(tr("Not now"), Modifier.stepPart(4), go = done) else if (leave != null) StepLink(tr("common.cancel"), Modifier.stepPart(4), go = leave)
        }
        KeyDesk.At.Linking -> {
            StepHead(tr("Approve from another device")) { StepText(tr("On a device that has your sign-ins, open Settings › Harbor account › Add a device and type this code:")) }
            Crossfade(kept(here, keys.code), Modifier.padding(top = 20.dp).stepPart(2), Motion.quick.here(), "code") { code ->
                Box(Modifier.fillMaxWidth().heightIn(min = 32.dp), Alignment.Center) { if (code != null) StepCode(code) else Working() }
            }
            StepWord(tr("Waiting for your other device…"), null, Modifier.padding(top = 10.dp).stepPart(3))
            StepLink(tr("common.cancel"), Modifier.stepPart(4)) { keys.turn(KeyDesk.At.Ask) }
        }
        KeyDesk.At.Typing -> {
            HiddenAway()
            StepHead(tr("What's your recovery key?")) { }
            val typed = kept(here, keys.typed)
            StepField(typed, tr("Recovery key"), stepFocus(here), typed.isNotEmpty(), Modifier.fieldGap().stepPart(2), blocks = 4, last = true, go = { if (here) keys.unlock(done) }) { if (here) keys.type(it) }
            StepWord(null, trouble, Modifier.padding(top = 10.dp).stepPart(3))
            StepLink(tr("common.cancel"), Modifier.stepPart(4)) { keys.turn(KeyDesk.At.Ask) }
        }
    }
}
