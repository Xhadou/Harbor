package app.harbor.phone.look

import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import app.harbor.core.base.tr
import app.harbor.phone.base.LocalApp
import app.harbor.phone.base.LocalWay
import app.harbor.phone.base.Reach
import app.harbor.phone.base.SettingsOpening

/** A page or a row with nothing in it, and the one way on from there. */
@Composable
fun Nothing(symbol: String, title: String, modifier: Modifier = Modifier, text: String? = null, action: String? = null, go: () -> Unit = {}) {
    Column(modifier.fillMaxWidth().padding(horizontal = 36.dp, vertical = 24.dp), Arrangement.spacedBy(8.dp, Alignment.CenterVertically), Alignment.CenterHorizontally) {
        Symbol(symbol, Modifier.padding(bottom = 6.dp), 48.dp, Theme.inkMuted)
        Text(title, Modifier.semantics { heading() }, style = Type.title2.bold, textAlign = TextAlign.Center)
        if (text != null) Text(text, color = Theme.inkMuted, style = Type.subheadline, textAlign = TextAlign.Center)
        if (action != null) GlassButton(action, Modifier.padding(top = 12.dp), go = go)
    }
}

/** Why a page couldn't be had. */
sealed interface Failure {
    data object NoKey : Failure
    data class Refused(val status: Int) : Failure
    data object Unreachable : Failure
}

/** A child's profile has no Settings to be led to. */
@Composable
fun hasSettings(): Boolean = LocalApp.current?.app?.active?.kid != true

/** Why a page has nothing on it, and the way on from there. */
@Composable
fun Failed(why: Failure, modifier: Modifier = Modifier, retry: () -> Unit) {
    val way = LocalWay.current
    val settings = hasSettings()
    when {
        why == Failure.NoKey -> Nothing("key", tr("This page needs a TMDB key"), modifier, tr("It is free. Add one in Settings."), if (settings) tr("Open Settings") else null) { way.settings = SettingsOpening("advanced") }
        why == Failure.Refused(401) && settings -> Nothing("key.slash", tr("TMDB didn't accept the key"), modifier, tr("Check it in Settings."), tr("Open Settings")) { way.settings = SettingsOpening("advanced") }
        !Reach.on -> Nothing("wifi.slash", tr("You're offline"), modifier, tr("Check your connection and try again."), tr("Try again"), retry)
        else -> Nothing("wifi.exclamationmark", tr("Couldn't load this page"), modifier, tr("Check your connection and try again."), tr("Try again"), retry)
    }
}

/** Part of a page or a list didn't come: said on one line, with the way on. */
@Composable
fun Missing(words: String, modifier: Modifier = Modifier, retry: () -> Unit) {
    Row(modifier.fillMaxWidth().padding(horizontal = Theme.inset), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
        Text(words, Modifier.weight(1f), Theme.inkMuted, style = Type.subheadline)
        GlassButton(tr("Try again"), go = retry)
    }
}

/** What is on its way breathes, slowly. */
@Composable
fun Modifier.waits(): Modifier {
    if (LocalReduced.current) return this
    val dim by rememberInfiniteTransition("waits").animateFloat(1f, 0.5f, infiniteRepeatable(tween(900), RepeatMode.Reverse), "dim")
    return graphicsLayer { alpha = dim }
}

/** The shape of a row of posters while it is on its way; `width` and `height` a card's, a poster's unless said. */
@Composable
fun ShelfWaiting(title: String?, modifier: Modifier = Modifier, width: Dp = CardSize.poster(LocalPageWidth.current), height: Dp = width * 1.5f) {
    Column(modifier.fillMaxWidth().clearAndSetSemantics { }.waits(), Arrangement.spacedBy(12.dp)) {
        if (title != null) ShelfHead(title) else Box(Modifier.padding(horizontal = Theme.inset).size(150.dp, 18.dp).background(Theme.surface, RoundedCornerShape(6.dp)))
        Row(Modifier.horizontalScroll(rememberScrollState(), enabled = false).padding(start = Theme.inset), Arrangement.spacedBy(Theme.gap)) {
            repeat(5) { Box(Modifier.size(width, height).background(Theme.surface, Theme.posterShape)) }
        }
    }
}

/** A page of rows before anything of it is known. */
@Composable
fun WaitingPage(modifier: Modifier = Modifier) = Column(modifier.padding(top = 8.dp), Arrangement.spacedBy(Theme.rows)) { repeat(4) { ShelfWaiting(null) } }

/** One quiet line over what is there: it is what was kept, or not all of it. */
@Composable
fun QuietLine(symbol: String, words: String, modifier: Modifier = Modifier) {
    Row(modifier.fillMaxWidth().padding(horizontal = Theme.inset), Arrangement.spacedBy(8.dp)) {
        Symbol(symbol, Modifier.padding(top = 1.dp), 15.dp, Theme.inkMuted)
        Text(words, color = Theme.inkMuted, style = Type.footnote)
    }
}
