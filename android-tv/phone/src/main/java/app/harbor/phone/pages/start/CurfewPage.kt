package app.harbor.phone.pages.start

import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import app.harbor.core.base.tr
import app.harbor.phone.look.MainButton
import app.harbor.phone.look.Motion
import app.harbor.phone.look.Theme
import app.harbor.phone.look.Type
import app.harbor.phone.look.here
import app.harbor.tv.AppModel
import app.harbor.tv.Screen

/** A child's time for the day is used up: this stands in place of the tabs until a parent's PIN or the next day. */
@Composable
fun CurfewPage(app: AppModel) {
    val spec = Motion.quick.here<Float>()
    AnimatedContent(app.screen as? Screen.Pin, Modifier.fillMaxSize().background(Theme.canvas), { fadeIn(spec) togetherWith fadeOut(spec) }, label = "time") { asked ->
        if (asked != null) {
            BackHandler(app.screen == asked) { app.back() }
            PinPad(app, asked) { app.back() }
        } else GatePage {
            val held = app.heldBy()
            GateHead(tr("Time's up!"), tr("The ship is sailing away. Thanks for watching with Harbor, it's time to listen to your grown-ups."))
            if (held == null) Text(tr("Ask a grown-up to switch profiles."), color = Theme.inkMuted, style = Type.subheadline, textAlign = TextAlign.Center)
            Column(verticalArrangement = Arrangement.spacedBy(12.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                if (held != null) MainButton(tr("Keep watching")) { app.askToKeepWatching(held) }
                // Whoever leaves a held profile is asked for the parent PIN there.
                QuietWords(tr("Switch profile")) { app.switchProfile() }
            }
        }
    }
}
