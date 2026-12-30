package app.harbor.phone.pages.player

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shadow
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import app.harbor.core.subtitles.SubtitleDesk
import app.harbor.core.subtitles.withoutNotes
import app.harbor.phone.player.FilmSettings
import kotlin.math.roundToInt

/**
 * The other language, over the top of the film. The player shows one track only, so this one is drawn from the
 * fetched file's lines. [at] is the film's place in seconds.
 */
@Composable
fun BoxScope.SecondLine(desk: SubtitleDesk, at: Double, how: FilmSettings = FilmSettings()) {
    val second by desk.second.collectAsState()
    val lang = second?.lang
    var said = second?.cues?.filter { at >= it.start && at < it.end }?.joinToString("\n") { it.text }.orEmpty()
    if (how.look.hidesNotes(lang, forced = false)) said = withoutNotes(said)
    if (said.isEmpty()) return
    // At the foot it stands above the main line, over a sixth of a phone held sideways.
    val place = if (how.secondOnTop) Modifier.align(Alignment.TopCenter).padding(horizontal = 24.dp, vertical = 16.dp)
    else Modifier.align(Alignment.BottomCenter).padding(start = 24.dp, end = 24.dp, bottom = 80.dp)
    Box(place.background(Color.Black.copy(alpha = 0.35f), Pill)) {
        Text(
            said, Modifier.padding(horizontal = 12.dp, vertical = 4.dp),
            style = words((15 * how.secondScale / 0.85f).roundToInt(), FontWeight.SemiBold).copy(shadow = Shadow(Color.Black, blurRadius = 6f), textAlign = TextAlign.Center),
        )
    }
}
