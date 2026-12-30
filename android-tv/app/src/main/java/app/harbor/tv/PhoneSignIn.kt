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
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.tv.material3.ExperimentalTvMaterial3Api
import androidx.tv.material3.Text

/** Wide enough for a phone's camera on the sofa: a third of the screen across, read from three metres on a 40-inch TV. */
private val CodeSize = 320.dp

/** What [CodeTile] and [CodeWords] show: a code to scan, one being asked for, or a sign-in under way. */
internal sealed interface CodeState {
    data object Asking : CodeState
    data class Shown(val url: String, val code: String) : CodeState
    data class Working(val words: String) : CodeState

    companion object {
        fun of(session: HandoverSession?, working: String?): CodeState = when {
            working != null -> Working(working)
            session != null -> Shown(session.url, session.code)
            else -> Asking
        }
    }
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
    val state = CodeState.of(session, working)
    SignInRoom()
    Column(Modifier.fillMaxSize(), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
        Row(horizontalArrangement = Arrangement.spacedBy(56.dp), verticalAlignment = Alignment.CenterVertically) {
            CodeTile(state, Modifier.arrive(Unit, 1))
            Column(Modifier.width(430.dp)) {
                Text("Sign in with your phone", style = H.title, maxLines = 1, modifier = Modifier.arrive(Unit, 0))
                if (note != null) Text(note, style = H.body.copy(color = H.text.copy(alpha = 0.68f)), modifier = Modifier.padding(top = 8.dp).arrive(Unit, 1))
                // One height whatever it says, so the buttons under it stay where they are.
                CodeWords(state, model.error, Modifier.padding(top = 14.dp).height(188.dp).arrive(Unit, 2))
                Row(Modifier.padding(top = 20.dp).arrive(Unit, 3), horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                    FocusButton("Type it with the remote", Modifier.focusRequester(first), onClick = onType)
                    FocusButton("Create an account", onClick = onCreate)
                }
            }
        }
        UpdateCard(model, { runCatching { first.requestFocus() } }, Modifier.padding(top = 32.dp))
    }
}

/** The code itself, or what stands in its place. */
@Composable
internal fun CodeTile(state: CodeState, modifier: Modifier = Modifier, size: Dp = CodeSize) = SoftSwap(state, modifier) { s ->
    val blank = Modifier.size(size).background(H.surface, RoundedCornerShape(20.dp))
    when (s) {
        is CodeState.Shown -> QrCode(s.url, Modifier.size(size), 20.dp)
        CodeState.Asking -> Box(blank)
        is CodeState.Working -> Box(blank, contentAlignment = Alignment.Center) { Image(Icons.Outlined.Check, null, Modifier.size(size * 0.3f), colorFilter = ColorFilter.tint(H.text)) }
    }
}

/** What to do with the code, the code in letters, and how far it is; `error`: why the last try came to nothing. */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
internal fun CodeWords(state: CodeState, error: String?, modifier: Modifier = Modifier) = SoftSwap(state to error, modifier) { (s, wrong) ->
    Column {
        if (s is CodeState.Working) {
            Text(s.words, style = H.headline)
            Text("Your profiles are next.", style = H.body, modifier = Modifier.padding(top = 6.dp))
            return@Column
        }
        Text(
            "Scan the code with your phone's camera, or in Harbor on your phone: Settings › Harbor account › Set up a TV.",
            style = H.body.copy(color = H.text.copy(alpha = 0.86f)),
        )
        Spacer(Modifier.height(16.dp))
        if (s is CodeState.Shown) {
            Text("Or open ${shownAddress(s.url)} and type", style = H.caption, maxLines = 2)
            Text(s.code, style = H.title.copy(letterSpacing = 3.sp_()), modifier = Modifier.padding(top = 2.dp))
        }
        Spacer(Modifier.weight(1f))
        if (wrong != null) Text(wrong, style = H.body.copy(color = Color(0xFFFF8A80)), maxLines = 2)
        else Text(if (s is CodeState.Shown) "Waiting for your phone" else "Getting a code…", style = H.label.copy(color = H.dim))
    }
}
