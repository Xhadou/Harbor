package app.harbor.tv

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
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
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.tv.material3.ExperimentalTvMaterial3Api
import androidx.tv.material3.Text
import kotlinx.coroutines.delay

/** Whether [VaultStrip] has something to say. */
internal fun vaultStripShows(model: AppModel): Boolean = when {
    // Without profiles, Who's watching says the session ended in place of the list instead.
    model.harborEnded && model.harbor.signedIn -> model.profiles.isNotEmpty()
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
    // A session Harbor ended says so first: nothing here is current until it is signed in again.
    if (model.harborEnded && model.harbor.signedIn) return SessionStrip(model, modifier)
    val locked = model.vaultStatus == VaultStatus.Locked
    Row(
        modifier.widthIn(max = 820.dp).background(H.surface, RoundedCornerShape(16.dp)).padding(horizontal = 22.dp, vertical = 16.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Column(Modifier.weight(1f, fill = false).padding(end = 20.dp)) {
            Text(if (locked) "Your profiles' sign-ins are locked on this TV" else "Your profiles' sign-ins aren't shared yet", style = H.label)
            Spacer(Modifier.height(4.dp))
            Text(
                if (locked) "Approve it from your computer, or use your recovery key, to bring each profile's Stremio login and library here."
                else "On your computer, open Settings › Harbor account and turn on \"Bring your sign-ins to your other devices\".",
                style = H.body,
                maxLines = 2,
            )
        }
        if (locked) FocusButton("Unlock") { model.push(Screen.Unlock) }
        else FocusButton(if (model.rosterLoading) "Checking…" else "Check again") { if (!model.rosterLoading) model.refreshRoster() }
    }
}

/** Harbor signed this TV out: the profiles shown are the last copy, so changes from other devices don't arrive. */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun SessionStrip(model: AppModel, modifier: Modifier) {
    Row(
        modifier.widthIn(max = 820.dp).background(H.surface, RoundedCornerShape(16.dp)).padding(horizontal = 22.dp, vertical = 16.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Column(Modifier.weight(1f, fill = false).padding(end = 20.dp)) {
            Text("Harbor signed this TV out", style = H.label)
            Spacer(Modifier.height(4.dp))
            Text(
                "These profiles are from before, so changes made on your other devices won't show. Sign in again to bring them in.",
                style = H.body,
                maxLines = 2,
            )
        }
        FocusButton("Sign in") { model.error = null; model.push(Screen.HarborLogin) }
    }
}

/**
 * Getting the account's vault key, as a new Mac does (vault-key-panel.tsx): this TV shows a
 * code that the user types on a device that has the key, or takes the recovery key.
 */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
fun UnlockScreen(model: AppModel) {
    var recovery by remember { mutableStateOf(false) }
    var code by remember { mutableStateOf<String?>(null) }
    var message by remember { mutableStateOf<String?>(null) }
    var typed by remember { mutableStateOf("") }
    val first = remember { FocusRequester() }
    LaunchedEffect(recovery) { runCatching { first.requestFocus() } }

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

    Column(Modifier.fillMaxSize().padding(horizontal = 96.dp), verticalArrangement = Arrangement.Center) {
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f)) {
                Text("Unlock this TV", style = H.title.copy(fontSize = 48.sp_()))
                Spacer(Modifier.height(12.dp))
                Text(
                    if (recovery) "Type the recovery key Harbor showed you when you set up your sign-ins. Spaces and dashes don't matter."
                    else "On a computer that has your sign-ins, open Settings › Harbor account › Add a device and type this code.",
                    style = H.body,
                )
            }
            Column(Modifier.weight(1f).padding(start = 48.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
                if (recovery) {
                    Field("Recovery key", typed, false, ImeAction.Done, Modifier.focusRequester(first)) { typed = it; message = null }
                    FocusButton("Confirm", Modifier.fillMaxWidth()) {
                        if (model.vault.unlockWithRecovery(typed)) { model.vaultUnlocked(); model.back() }
                        else message = "That recovery key didn't work."
                    }
                    FocusButton("Use a code instead", Modifier.fillMaxWidth()) { recovery = false; message = null }
                } else {
                    Text(
                        code?.let(VaultCrypto::formatCode) ?: "…",
                        style = H.title.copy(fontSize = 40.sp_(), fontFamily = FontFamily.Monospace),
                        textAlign = TextAlign.Center,
                        modifier = Modifier.fillMaxWidth().background(H.surface, RoundedCornerShape(16.dp)).padding(vertical = 22.dp),
                    )
                    Text(if (code == null) "Asking Harbor for a code…" else "Waiting for your other device…", style = H.body)
                    FocusButton("Use recovery key instead", Modifier.fillMaxWidth().focusRequester(first)) { model.cancelVaultLink(); recovery = true; message = null }
                }
                message?.let { Text(it, style = H.body.copy(color = Color(0xFFFF8A80))) }
                FocusButton("Cancel", Modifier.fillMaxWidth()) { model.back() }
            }
        }
    }
}
