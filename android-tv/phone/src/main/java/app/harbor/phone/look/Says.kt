package app.harbor.phone.look

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalAccessibilityManager
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import app.harbor.core.base.tr
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** A short word on what just happened; with `back`, what was removed can be brought back while it is shown. */
class Said(val words: String, val symbol: String, val action: String? = null, val back: (() -> Unit)? = null)

/** A question or a word over whatever is open; `action` null: only a word, with nothing to choose. */
class Question(val title: String, val text: String, val action: String? = null, val danger: Boolean = false, val dismiss: String? = null, val go: suspend () -> Unit = {})

/** What the app says and asks over any page. */
object Says {
    var now by mutableStateOf<Said?>(null)
    var question by mutableStateOf<Question?>(null)

    fun say(words: String, symbol: String) { now = Said(words, symbol) }
    fun offer(words: String, symbol: String, action: String = tr("Undo"), back: () -> Unit) { now = Said(words, symbol, action, back) }
    fun ask(q: Question) { question = q }
    fun close() { now = null; question = null }
}

/** Over the page, above its bar. */
@Composable
fun SaysLayer(modifier: Modifier = Modifier) {
    val said = Says.now
    val a11y = LocalAccessibilityManager.current
    LaunchedEffect(said) {
        if (said == null) return@LaunchedEffect
        val ms = if (said.back != null) 6_000L else 3_000L
        delay(a11y?.calculateRecommendedTimeoutMillis(ms, containsIcons = false, containsText = true, containsControls = said.back != null) ?: ms)
        if (Says.now === said) Says.now = null
    }
    val opens = Motion.open.here<Float>(); val closes = Motion.close.here<Float>()
    AnimatedContent(said, modifier.padding(horizontal = Theme.inset), {
        fadeIn(opens) + slideInVertically(Motion.open.spec()) { 36 } togetherWith fadeOut(closes) + slideOutVertically(Motion.close.spec()) { 36 }
    }, Alignment.BottomCenter, "says") { s ->
        if (s != null) Row(
            Modifier.glass(pill).semantics { liveRegion = LiveRegionMode.Polite }.heightIn(min = 48.dp).padding(start = 18.dp, end = if (s.back != null) 8.dp else 20.dp, top = 6.dp, bottom = 6.dp),
            Arrangement.spacedBy(10.dp), Alignment.CenterVertically,
        ) {
            Symbol(s.symbol, size = 19.dp)
            Text(s.words, Modifier.weight(1f, fill = false), style = Type.subheadline.medium)
            if (s.back != null) WordButton(s.action ?: tr("Undo"), Modifier.padding(horizontal = 8.dp), strong = true) { Says.now = null; s.back.invoke() }
        }
    }
}

/** Draws the question there is; put once, around the app. `scope`: for what is done on a yes, which goes on when the window is made anew. */
@Composable
fun AskLayer(scope: CoroutineScope = rememberCoroutineScope()) {
    val q = Says.question ?: return
    fun done() { if (Says.question === q) Says.question = null }
    Dialog(::done) {
        Column(
            Modifier.widthIn(max = 340.dp).fillMaxWidth().background(Theme.elevated, RoundedCornerShape(30.dp)).padding(22.dp),
            Arrangement.spacedBy(8.dp),
        ) {
            Column(Modifier.weight(1f, fill = false).verticalScroll(rememberScrollState()), Arrangement.spacedBy(8.dp)) {
                Text(q.title, Modifier.semantics { heading() }, style = Type.headline)
                if (q.text.isNotEmpty()) Text(q.text, color = Theme.inkMuted, style = Type.subheadline)
            }
            Box(Modifier.heightIn(min = 6.dp))
            if (q.action != null) GlassButton(q.action, Modifier.fillMaxWidth(), danger = q.danger) { done(); scope.launch { q.go() } }
            GlassButton(if (q.action == null) tr("OK") else q.dismiss ?: tr("common.cancel"), Modifier.fillMaxWidth()) { done() }
        }
    }
}
