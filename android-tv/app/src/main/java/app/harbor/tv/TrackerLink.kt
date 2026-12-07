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
    Column(Modifier.fillMaxSize().padding(horizontal = 96.dp), verticalArrangement = Arrangement.Center) {
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f)) {
                Text("Connect ${s.tracker.label}", style = H.title.copy(fontSize = 48.sp_()))
                Spacer(Modifier.height(12.dp))
                Text(
                    "On your phone or computer, go to ${code?.url ?: s.tracker.site} and type this code. " +
                        "What this profile watches is marked on ${s.tracker.label} from then on.",
                    style = H.body,
                )
            }
            Column(Modifier.weight(1f).padding(start = 48.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
                Text(
                    code?.userCode ?: "…",
                    style = H.title.copy(fontSize = 40.sp_(), fontFamily = FontFamily.Monospace),
                    textAlign = TextAlign.Center,
                    modifier = Modifier.fillMaxWidth().background(H.surface, RoundedCornerShape(16.dp)).padding(vertical = 22.dp),
                )
                when (state) {
                    is AppModel.LinkState.Failed -> {
                        Text(state.why, style = H.body.copy(color = Color(0xFFFF8A80)))
                        FocusButton("Try again", Modifier.fillMaxWidth().focusRequester(first)) { model.connect(s.tracker) }
                        FocusButton("Cancel", Modifier.fillMaxWidth()) { model.back() }
                    }
                    else -> {
                        Text(if (code == null) "Asking ${s.tracker.label} for a code…" else "Waiting for you to type it…", style = H.body)
                        FocusButton("Cancel", Modifier.fillMaxWidth().focusRequester(first)) { model.back() }
                    }
                }
            }
        }
    }
}
