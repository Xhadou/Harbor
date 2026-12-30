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
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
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

/** As wide as the words beside the code; it begins where the mark stands over the other steps, so that it only rises to its place there. */
private val WordsWidth = 434.dp
private val StepLine = H.body.copy(fontSize = 16.sp, lineHeight = 23.sp)

/**
 * Signing this TV in with a phone, the page's first step: the code on the left, large, and beside it what to do with it,
 * what it says for whoever compares or types it, and the ways on without a phone. Those stay where they are, and the
 * remote on them, while a sign-in is under way.
 */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
internal fun PhoneStep(state: CodeState, error: String?, note: String?, here: Boolean, onType: () -> Unit, onCreate: () -> Unit) {
    val first = stepFocus(here)
    Row(Modifier.fillMaxSize(), Arrangement.spacedBy(56.dp, Alignment.CenterHorizontally), Alignment.CenterVertically) {
        CodeTile(state, Modifier.stepPart(0))
        Column(Modifier.width(WordsWidth)) {
            MarkSpot()
            Text("Sign in with your phone", Modifier.padding(top = 14.dp).stepPart(0).semantics { heading() }, style = StepTitle, maxLines = 1, softWrap = false)
            if (note != null) Text(note, Modifier.padding(top = 4.dp).stepPart(1), style = StepLine.copy(color = H.text))
            // One height whatever it says, so that what is under it stays where it is.
            CodeWords(state, error, Modifier.padding(top = 8.dp).height(182.dp).stepPart(1))
            Row(Modifier.padding(top = 14.dp).stepPart(2), Arrangement.spacedBy(6.dp)) {
                StepLink("Type it with the remote", Modifier.focusRequester(first), go = onType)
                StepLink("Create an account", go = onCreate)
            }
        }
    }
}

/** The code itself, or what stands in its place. */
@Composable
internal fun CodeTile(state: CodeState, modifier: Modifier = Modifier, size: Dp = CodeSize) = SoftSwap(state, modifier) { s ->
    val blank = Modifier.size(size).background(H.surface, RoundedCornerShape(24.dp))
    when (s) {
        is CodeState.Shown -> QrCode(s.url, Modifier.size(size), 24.dp)
        CodeState.Asking -> Box(blank, contentAlignment = Alignment.Center) { Wheel(true, H.dim, 30.dp) }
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
            Text("Your profiles are next.", style = StepLine, modifier = Modifier.padding(top = 4.dp))
            return@Column
        }
        Text("Scan the code with your phone's camera, or in Harbor on your phone: Settings › Harbor account › Set up a TV.", style = StepLine)
        if (s is CodeState.Shown) {
            Text("Or type this code at\n${shownAddress(s.url)}", style = H.caption.copy(color = StepSubtle), maxLines = 2, modifier = Modifier.padding(top = 14.dp))
            Text(s.code, style = StepTitle.copy(letterSpacing = 3.sp, fontWeight = FontWeight.SemiBold, fontSize = 34.sp), maxLines = 1, softWrap = false)
        }
        Spacer(Modifier.weight(1f))
        if (wrong != null) Text(wrong, style = StepLine.copy(color = StepDanger, fontSize = 15.sp, lineHeight = 21.sp), maxLines = 2)
        else Text(if (s is CodeState.Shown) "Waiting for your phone" else "Getting a code…", style = H.label.copy(color = StepSubtle))
    }
}
