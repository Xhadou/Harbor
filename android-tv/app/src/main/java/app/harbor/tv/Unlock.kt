package app.harbor.tv

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.unit.dp
import androidx.tv.material3.ExperimentalTvMaterial3Api
import androidx.tv.material3.Text
import kotlinx.coroutines.delay

/** Whether [VaultStrip] has something to say. */
internal fun vaultStripShows(model: AppModel): Boolean = when {
    model.vaultStatus == VaultStatus.Locked -> true
    else -> model.vaultStatus == VaultStatus.Off && model.harbor.signedIn && model.profiles.isNotEmpty()
}

/**
 * On Who's watching while the profiles' sign-ins can't reach this TV: the account has a vault
 * key the TV lacks, or nobody has turned the vault on yet, which happens on the computer.
 * In the layout, like the update card.
 */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
fun VaultStrip(model: AppModel, modifier: Modifier = Modifier) {
    if (!vaultStripShows(model)) return
    val locked = model.vaultStatus == VaultStatus.Locked
    Row(
        modifier.widthIn(max = 820.dp).background(H.surface, RoundedCornerShape(16.dp)).padding(horizontal = 22.dp, vertical = 16.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Column(Modifier.weight(1f, fill = false).padding(end = 20.dp)) {
            Text(if (locked) "Your profiles' sign-ins are locked on this TV" else "Your profiles' sign-ins aren't shared yet", style = H.label)
            Spacer(Modifier.height(4.dp))
            Text(
                if (locked) "Approve it from another device, or use your recovery key, to bring each profile's sign-ins, library and addons here."
                else "On your computer, open Settings › Harbor account and turn on \"Bring your sign-ins to your other devices\".",
                style = H.body,
                maxLines = 2,
            )
        }
        if (locked) FocusButton("Unlock") { model.push(Screen.Unlock) }
        else FocusButton(if (model.rosterLoading) "Checking…" else "Check again") { if (!model.rosterLoading) model.refreshRoster() }
    }
}

/**
 * Getting the account's vault key, as a new Mac does (vault-key-panel.tsx): this TV shows a
 * code that the user types on a device that has the key, or takes the recovery key.
 */
@Composable
fun UnlockScreen(model: AppModel) {
    var recovery by remember { mutableStateOf(false) }
    var code by remember { mutableStateOf<String?>(null) }
    var message by remember { mutableStateOf<String?>(null) }
    var typed by remember { mutableStateOf("") }

    // Ask, then look for the answer every few seconds; a code about to run out is replaced.
    LaunchedEffect(recovery) {
        if (recovery) return@LaunchedEffect
        while (true) {
            code = null
            message = null
            val shown = runCatching { model.vault.requestLink("Harbor TV · ${android.os.Build.MODEL}") }
                .onFailure { message = "Couldn't reach Harbor. Check the connection." }.getOrNull()
            if (shown == null) { delay(5_000); continue }
            code = shown
            val until = System.currentTimeMillis() + Vault.CODE_LIFETIME_MS
            while (System.currentTimeMillis() < until) {
                delay(3_000)
                if (runCatching { model.vault.checkLink() }.getOrDefault(false)) {
                    model.vaultUnlocked()
                    model.back()
                    return@LaunchedEffect
                }
            }
            runCatching { model.vault.cancelLink() }
        }
    }
    // Leaving withdraws the request, so no device can answer it later.
    DisposableEffect(Unit) { onDispose { model.cancelVaultLink() } }

    fun turn(toKey: Boolean) {
        if (toKey) model.cancelVaultLink()
        recovery = toKey
        message = null
    }
    val up = model.screen == Screen.Unlock
    BackHandler(up && recovery) { turn(false) }
    StepFrame(model, kept(up, recovery), if (recovery) 1 else 0) { key ->
        val here = up && key == recovery
        val trouble = kept(here, message)
        StepColumn {
            if (key) {
                StepHead("What's your recovery key?") { StepText("The one Harbor showed you when you set up your sign-ins.") }
                StepField(typed, "Recovery key", here, typed.isNotEmpty(), Modifier.padding(top = 6.dp).stepPart(2), blocks = 4, last = true, go = {
                    if (model.vault.unlockWithRecovery(typed)) { model.vaultUnlocked(); model.back() }
                    else if (typed.isNotEmpty()) message = "That recovery key didn't work."
                }) { if (here) { typed = GateDesk.letters(it); message = null } }
                StepWord(null, trouble, Modifier.stepPart(3))
                Row(Modifier.padding(top = 8.dp).asideWhileTyping().stepPart(4), Arrangement.spacedBy(6.dp)) {
                    StepLink("Use a code instead") { if (here) turn(false) }
                    StepLink("Cancel") { if (here) model.back() }
                }
            } else {
                val shown = kept(here, code)
                StepHead("Approve from another device") { StepText("On a device that has your sign-ins, open Settings\u00a0› Harbor\u00a0account\u00a0› Add\u00a0a\u00a0device and type this code:", TwoLines) }
                SoftSwap(shown, Modifier.padding(top = 26.dp).stepPart(2)) { c ->
                    Box(Modifier.fillMaxWidth().height(44.dp), Alignment.Center) { if (c != null) StepCode(VaultCrypto.formatCode(c)) else Wheel(true, H.dim, 26.dp) }
                }
                StepWord(if (shown == null) "Asking Harbor for a code…" else "Waiting for your other device…", trouble, Modifier.stepPart(3))
                Row(Modifier.padding(top = 14.dp).stepPart(4), Arrangement.spacedBy(6.dp)) {
                    StepLink("Use recovery key", Modifier.focusRequester(stepFocus(here))) { if (here) turn(true) }
                    StepLink("Cancel") { if (here) model.back() }
                }
            }
        }
    }
}
