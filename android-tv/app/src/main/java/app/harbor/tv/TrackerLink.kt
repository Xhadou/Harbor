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
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.tv.material3.ExperimentalTvMaterial3Api
import androidx.tv.material3.Text

/** Connecting Trakt or Simkl: the site to open on a phone or computer, and the code to type there. */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
fun LinkScreen(model: AppModel, s: Screen.Link) {
    val first = remember { FocusRequester() }
    LaunchedEffect(Unit) { runCatching { first.requestFocus() } }
    val state = model.link
    val code = (state as? AppModel.LinkState.Code)?.code
    // Laid out as the sign-in pages are: what to do, then the code, large, to read from the sofa.
    SignInPage("Connect ${s.tracker.label}", "On your phone or computer, go to ${code?.url ?: s.tracker.site} and enter this code.", model, first) {
        Text(
            code?.userCode ?: "• • • •",
            style = H.title.copy(fontSize = 44.sp_(), fontFamily = FontFamily.Monospace, letterSpacing = androidx.compose.ui.unit.TextUnit(6f, androidx.compose.ui.unit.TextUnitType.Sp)),
            textAlign = TextAlign.Center,
            modifier = Modifier.fillMaxWidth().background(Color.White.copy(alpha = 0.08f), RoundedCornerShape(16.dp)).padding(vertical = 22.dp),
        )
        when (state) {
            is AppModel.LinkState.Failed -> {
                SignInError(state.why)
                FocusButton("Try again", Modifier.fillMaxWidth().focusRequester(first), primary = true) { model.connect(s.tracker) }
                FocusButton("Cancel", Modifier.fillMaxWidth()) { model.back() }
            }
            else -> {
                Text(
                    if (code == null) "Asking ${s.tracker.label} for a code…" else "Waiting for the code. What this profile watches is marked on ${s.tracker.label} from then on.",
                    style = H.body.copy(color = H.text.copy(alpha = 0.6f)), textAlign = TextAlign.Center, modifier = Modifier.fillMaxWidth(),
                )
                FocusButton("Cancel", Modifier.fillMaxWidth().focusRequester(first)) { model.back() }
            }
        }
    }
}
