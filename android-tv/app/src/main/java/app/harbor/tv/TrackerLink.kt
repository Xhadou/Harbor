package app.harbor.tv

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.unit.dp

/** Connecting Trakt or Simkl: the site to open on a phone or computer, and the code to type there. */
@Composable
fun LinkScreen(model: AppModel, s: Screen.Link) {
    val up = model.screen == s
    val state = kept(up, model.link)
    val code = (state as? AppModel.LinkState.Code)?.code
    val failed = state as? AppModel.LinkState.Failed
    // Laid out as the sign-in pages are: what to do, then the code, large, to read from the sofa.
    StepFrame(model, Unit) {
        StepColumn {
            StepHead("Connect ${s.tracker.label}") { StepText("On your phone or computer, go to ${code?.url ?: s.tracker.site} and enter this code.") }
            SoftSwap(code?.userCode to (failed != null), Modifier.padding(top = 26.dp).stepPart(2)) { (shown, no) ->
                Box(Modifier.fillMaxWidth().height(56.dp), Alignment.Center) {
                    if (shown != null) StepCode(shown, size = 44) else if (!no) Wheel(true, H.dim, 26.dp)
                }
            }
            StepWord(
                if (code == null) "Asking ${s.tracker.label} for a code…" else "Waiting for the code. What this profile watches is marked on ${s.tracker.label} from then on.",
                failed?.why, Modifier.stepPart(3),
            )
            // Whichever comes to stand here has the remote.
            val first = stepFocus(up)
            LaunchedEffect(failed != null) { first.take() }
            Column(Modifier.padding(top = 16.dp).stepPart(4), Arrangement.spacedBy(8.dp), Alignment.CenterHorizontally) {
                if (failed != null) StepButton("Try again", Modifier.focusRequester(first)) { model.connect(s.tracker) }
                StepLink("Cancel", if (failed == null) Modifier.focusRequester(first) else Modifier) { model.back() }
            }
        }
    }
}
