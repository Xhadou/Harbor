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

/**
 * The other language, over the top of the film. The player shows one track only, so this one is drawn from the
 * fetched file's lines. [at] is the film's place in seconds.
 */
@Composable
fun BoxScope.SecondLine(desk: SubtitleDesk, at: Double) {
    val second by desk.second.collectAsState()
    val said = second?.cues?.filter { at >= it.start && at < it.end }?.joinToString("\n") { it.text }.orEmpty()
    if (said.isEmpty()) return
    Box(Modifier.align(Alignment.TopCenter).padding(horizontal = 24.dp, vertical = 16.dp).background(Color.Black.copy(alpha = 0.35f), Pill)) {
        Text(
            said, Modifier.padding(horizontal = 12.dp, vertical = 4.dp),
            style = words(15, FontWeight.SemiBold).copy(shadow = Shadow(Color.Black, blurRadius = 6f), textAlign = TextAlign.Center),
        )
    }
}
