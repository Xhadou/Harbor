package app.harbor.tv

import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Check
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.unit.dp
import androidx.tv.material3.ExperimentalTvMaterial3Api
import androidx.tv.material3.Text

/** Wide enough for a phone's camera on the sofa: a third of the screen across, read from three metres on a 40-inch TV. */
private val CodeSize = 320.dp

/** What the page shows: a code to scan, one being asked for, or a sign-in under way. */
private sealed interface CodeState {
    data object Asking : CodeState
    data class Shown(val url: String, val code: String) : CodeState
    data class Working(val words: String) : CodeState
}

/**
 * Signing this TV in with a phone: the code on the left, large, and beside it what to do with it, what it
 * says for whoever compares or types it, and the ways on without a phone. `working`: a sign-in under way.
 */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
internal fun PhoneSignIn(model: AppModel, session: HandoverSession?, working: String?, note: String?, onType: () -> Unit, onCreate: () -> Unit) {
    val first = remember { FocusRequester() }
    LaunchedEffect(Unit) { runCatching { first.requestFocus() } }
    val state = when {
        working != null -> CodeState.Working(working)
        session != null -> CodeState.Shown(session.url, session.code)
        else -> CodeState.Asking
    }
    SignInRoom()
    Column(Modifier.fillMaxSize(), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
        Row(horizontalArrangement = Arrangement.spacedBy(56.dp), verticalAlignment = Alignment.CenterVertically) {
            SoftSwap(state, Modifier.arrive(Unit, 1)) { CodeTile(it) }
            Column(Modifier.width(430.dp)) {
                Text("Sign in with your phone", style = H.title, maxLines = 1, modifier = Modifier.arrive(Unit, 0))
                if (note != null) Text(note, style = H.body.copy(color = H.text.copy(alpha = 0.68f)), modifier = Modifier.padding(top = 8.dp).arrive(Unit, 1))
                // One height whatever it says, so the buttons under it stay where they are.
                SoftSwap(state, Modifier.padding(top = 14.dp).height(188.dp).arrive(Unit, 2)) { CodeWords(it, model.error) }
                Row(Modifier.padding(top = 20.dp).arrive(Unit, 3), horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                    FocusButton("Type it with the remote", Modifier.focusRequester(first), onClick = onType)
                    FocusButton("Create an account", onClick = onCreate)
                }
            }
        }
        UpdateCard(model, { runCatching { first.requestFocus() } }, Modifier.padding(top = 32.dp))
    }
}

@Composable
private fun CodeTile(state: CodeState) = when (state) {
    is CodeState.Shown -> QrCode(state.url, Modifier.size(CodeSize), 20.dp)
    CodeState.Asking -> Box(Modifier.size(CodeSize).background(H.surface, RoundedCornerShape(20.dp)))
    is CodeState.Working -> Box(Modifier.size(CodeSize).background(H.surface, RoundedCornerShape(20.dp)), contentAlignment = Alignment.Center) {
        Image(Icons.Outlined.Check, null, Modifier.size(96.dp), colorFilter = ColorFilter.tint(H.text))
    }
}

@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun CodeWords(state: CodeState, error: String?) {
    Column {
        if (state is CodeState.Working) {
            Text(state.words, style = H.headline)
            Text("Your profiles are next.", style = H.body, modifier = Modifier.padding(top = 6.dp))
            return@Column
        }
        Text(
            "Scan the code with your phone's camera, or in Harbor on your phone: Settings › Harbor account › Set up a TV.",
            style = H.body.copy(color = H.text.copy(alpha = 0.86f)),
        )
        Spacer(Modifier.height(16.dp))
        if (state is CodeState.Shown) {
            Text("Or open ${shownAddress(state.url)} and type", style = H.caption, maxLines = 2)
            Text(state.code, style = H.title.copy(letterSpacing = 3.sp_()), modifier = Modifier.padding(top = 2.dp))
        }
        Spacer(Modifier.weight(1f))
        if (error != null) Text(error, style = H.body.copy(color = Color(0xFFFF8A80)), maxLines = 2)
        else Text(if (state is CodeState.Shown) "Waiting for your phone" else "Getting a code…", style = H.label.copy(color = H.dim))
    }
}
